import Darwin
import Foundation

/// A permission request from Claude Code, as NOTCHY's helper forwards it.
public struct BridgeRequest: Sendable, Equatable {
    /// The per-session token the helper was started with; it identifies the session.
    public let token: String
    /// Unique per helper connection (the MCP request id).
    public let requestID: String
    public let toolName: String
    /// The tool input, as JSON text.
    public let inputJSON: String
    public let toolUseID: String?
}

/// The answer the helper hands back to Claude Code.
public struct BridgeDecision: Sendable, Equatable {
    public let allow: Bool
    public let message: String?

    public static let allow = BridgeDecision(allow: true, message: nil)
    public static func deny(_ message: String) -> BridgeDecision { BridgeDecision(allow: false, message: message) }
}

/// A question from an agent for the user, as NOTCHY's helper forwards it (the `ask_user` tool).
public struct BridgeQuestion: Sendable, Equatable {
    public let token: String
    public let requestID: String
    public let question: String
    public let options: [String]
}

// MARK: - Broker (in NOTCHY)

/// Receives permission requests from NOTCHY's helper processes over a Unix-domain socket and
/// sends back the user's decisions.
///
/// - The socket lives in the per-user temporary folder (only the user can enter it) and is
///   made owner-only.
/// - Every request carries the token of the session it belongs to; unknown tokens are denied.
/// - When a helper disconnects (Claude gave up or exited), its open requests are withdrawn.
public final class ApprovalBroker: @unchecked Sendable {
    public let socketPath: String
    /// A request arrived. Call the reply closure exactly once with the decision.
    public var onRequest: (@Sendable (BridgeRequest, @escaping @Sendable (BridgeDecision) -> Void) -> Void)?
    /// A question arrived. Call the reply closure exactly once with the user's answer.
    public var onQuestion: (@Sendable (BridgeQuestion, @escaping @Sendable (QuestionReply) -> Void) -> Void)?
    /// The helper withdrew a request or a question (Claude cancelled the tool call).
    public var onWithdraw: (@Sendable (_ token: String, _ requestID: String) -> Void)?
    /// A helper went away; any of its open requests are void.
    public var onDisconnect: (@Sendable (_ token: String) -> Void)?

    private let queue = DispatchQueue(label: "dev.notchy.approval-broker")
    private var listener: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var connections: [Int32: Connection] = [:]

    private final class Connection {
        let fd: Int32
        var source: DispatchSourceRead?
        var buffer = Data()
        var token: String?
        init(fd: Int32) { self.fd = fd }
    }

    public init(socketPath: String) {
        self.socketPath = socketPath
    }

    /// A socket path in the user's private temporary folder.
    public static func defaultSocketPath() -> String {
        let folder = NSTemporaryDirectory()
        return (folder as NSString).appendingPathComponent("notchy-approvals-\(getpid()).sock")
    }

    public func start() throws {
        ManagedProcess.ignoreBrokenPipes()
        unlink(socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw BridgeError.socket(errno) }
        var address = try Self.address(socketPath)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { close(fd); throw BridgeError.socket(errno) }
        chmod(socketPath, 0o600)
        guard listen(fd, 16) == 0 else { close(fd); throw BridgeError.socket(errno) }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        listener = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.acceptClients() }
        source.resume()
        acceptSource = source
    }

    public func stop() {
        queue.sync {
            acceptSource?.cancel()
            acceptSource = nil
            if listener >= 0 { close(listener) }
            listener = -1
            for connection in connections.values { drop(connection) }
            connections.removeAll()
        }
        unlink(socketPath)
    }

    // MARK: Connections (on `queue`)

    private func acceptClients() {
        while true {
            let client = accept(listener, nil, nil)
            guard client >= 0 else { return }
            _ = fcntl(client, F_SETFL, O_NONBLOCK)
            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            let connection = Connection(fd: client)
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: queue)
            source.setEventHandler { [weak self] in self?.read(connection) }
            connection.source = source
            connections[client] = connection
            source.resume()
        }
    }

    private func read(_ connection: Connection) {
        var bytes = [UInt8](repeating: 0, count: 16_384)
        let count = Darwin.read(connection.fd, &bytes, bytes.count)
        if count <= 0 {
            if count == 0 || (errno != EAGAIN && errno != EINTR) { disconnect(connection) }
            return
        }
        connection.buffer.append(contentsOf: bytes.prefix(count))
        while let newline = connection.buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = connection.buffer[connection.buffer.startIndex..<newline]
            connection.buffer.removeSubrange(connection.buffer.startIndex...newline)
            handle(Data(line), from: connection)
        }
    }

    private func handle(_ line: Data, from connection: Connection) {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let token = message["token"] as? String, let requestID = message["requestID"] as? String
        else { return }
        connection.token = token
        switch message["type"] as? String {
        case "request":
            let request = BridgeRequest(token: token, requestID: requestID,
                                        toolName: message["toolName"] as? String ?? "a tool",
                                        inputJSON: message["input"] as? String ?? "{}",
                                        toolUseID: message["toolUseID"] as? String)
            let fd = connection.fd
            guard let onRequest else {
                send(["type": "decision", "requestID": requestID, "allow": false,
                      "message": "Perch isn't accepting approvals right now."], to: fd)
                return
            }
            // Exactly one reply per request, whatever the caller does.
            let once = OnceFlag()
            let queue = self.queue
            onRequest(request) { [weak self] decision in
                guard once.claim() else { return }
                queue.async { [weak self] in
                    var reply: [String: Any] = ["type": "decision", "requestID": requestID, "allow": decision.allow]
                    if let text = decision.message { reply["message"] = text }
                    self?.send(reply, to: fd)
                }
            }
        case "question":
            let question = BridgeQuestion(token: token, requestID: requestID,
                                          question: message["question"] as? String ?? "",
                                          options: message["options"] as? [String] ?? [])
            let fd = connection.fd
            guard let onQuestion else {
                send(Self.answerMessage(requestID, .unanswered("Perch isn't taking questions right now.")), to: fd)
                return
            }
            let once = OnceFlag()
            let queue = self.queue
            onQuestion(question) { [weak self] reply in
                guard once.claim() else { return }
                queue.async { [weak self] in self?.send(Self.answerMessage(requestID, reply), to: fd) }
            }
        case "withdraw":
            onWithdraw?(token, requestID)
        default:
            break
        }
    }

    private static func answerMessage(_ requestID: String, _ reply: QuestionReply) -> [String: Any] {
        switch reply {
        case let .answer(text): ["type": "answer", "requestID": requestID, "answer": text]
        case let .unanswered(reason): ["type": "answer", "requestID": requestID, "message": reason]
        }
    }

    private func send(_ message: [String: Any], to fd: Int32) {
        guard connections[fd] != nil, var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(UInt8(ascii: "\n"))
        _ = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
    }

    private func disconnect(_ connection: Connection) {
        let token = connection.token
        drop(connection)
        connections[connection.fd] = nil
        if let token { onDisconnect?(token) }
    }

    private func drop(_ connection: Connection) {
        connection.source?.cancel()
        connection.source = nil
        close(connection.fd)
    }

    static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw BridgeError.pathTooLong }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }
}

public enum BridgeError: Error, Equatable {
    case socket(Int32)
    case pathTooLong
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool { lock.withLock { defer { claimed = true }; return !claimed } }
}

// MARK: - Helper (the MCP server Claude Code starts)

/// The stdio MCP server Claude Code's `--permission-prompt-tool` talks to. It runs inside the
/// helper process (`Notchy --notchy-approval-bridge <socket>`), forwards each permission request
/// to the broker in the running NOTCHY, waits for the user, and answers Claude with
/// `{"behavior":"allow","updatedInput":…}` or `{"behavior":"deny","message":…}`.
///
/// It also offers `ask_user`, which any agent may call to put a question to the user; the
/// answer comes back as the tool's result.
///
/// It fails closed: if NOTCHY can't be reached, every request is denied and no question is asked.
public enum ApprovalBridgeHelper {
    public static let serverName = "notchy"
    public static let toolName = "approve"
    public static var qualifiedToolName: String { "mcp__\(serverName)__\(toolName)" }
    /// Claude Code's name for the `ask_user` tool.
    public static var qualifiedQuestionToolName: String { "mcp__\(serverName)__\(AskUserTool.name)" }
    public static let launchFlag = "--notchy-approval-bridge"
    public static let tokenVariable = "NOTCHY_APPROVAL_TOKEN"

    /// Writes the session's MCP config to an owner-only file in a private folder and returns its
    /// path, so the token never appears on a command line. Remove it when the session ends.
    public static func writeMCPConfig(helperExecutable: String, socketPath: String, token: String,
                                      folder: URL, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let url = folder.appendingPathComponent("\(name).json")
        let data = Data(mcpConfig(helperExecutable: helperExecutable, socketPath: socketPath, token: token).utf8)
        FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600])
        return url
    }

    /// The `--mcp-config` JSON that makes Claude Code start the helper for one session.
    public static func mcpConfig(helperExecutable: String, socketPath: String, token: String) -> String {
        let config: [String: Any] = [
            "mcpServers": [
                serverName: [
                    "type": "stdio",
                    "command": helperExecutable,
                    "args": [launchFlag, socketPath],
                    "env": [tokenVariable: token],
                ],
            ],
        ]
        let data = (try? JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The `-c` value that makes Codex start the helper for one session, as an MCP server of its own.
    ///
    /// - The session token isn't in it, so it stays off the command line: Codex hands it on from
    ///   its own environment (`env_vars`), where the session puts it.
    /// - Asking the user something needs no approval of its own (`default_tools_approval_mode`).
    /// - A question may wait a long time for its answer, so the tool's time limit is a day, not
    ///   Codex's usual minute.
    ///
    /// Checked against Codex 0.171: the server starts, lists its tools, and gets the token.
    public static func codexConfigOverride(helperExecutable: String, socketPath: String) -> String {
        let toml = { (text: String) -> String in
            // A JSON string is a valid TOML basic string, once slashes are left alone.
            let data = try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            return data.map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        }
        return "mcp_servers.\(serverName)={command=\(toml(helperExecutable)), args=[\(toml(launchFlag)), \(toml(socketPath))], "
            + "env_vars=[\(toml(tokenVariable))], default_tools_approval_mode=\"approve\", "
            + "startup_timeout_sec=20, tool_timeout_sec=\(codexToolTimeout)}"
    }

    /// How long Codex lets a question wait, in seconds.
    public static let codexToolTimeout = 86_400

    /// Runs the helper until Claude closes its input. Returns the exit status.
    @discardableResult
    public static func run(input: FileHandle, output: FileHandle, socketPath: String, token: String) -> Int32 {
        ManagedProcess.ignoreBrokenPipes()
        let writer = LineWriter(output)
        let link = BrokerLink(socketPath: socketPath)
        let connected = link.connect()
        link.onReply = { requestID, call, reply in
            switch call {
            case let .approval(input):
                let decision = reply.map {
                    BridgeDecisionWithInput(allow: $0["allow"] as? Bool ?? false, message: $0["message"] as? String, input: input)
                } ?? BridgeDecisionWithInput(allow: false, message: "Perch quit before you decided.", input: nil)
                writer.write(toolResult(id: requestID, decision: decision))
            case .question:
                let answer: QuestionReply = (reply?["answer"] as? String).map { .answer($0) }
                    ?? .unanswered(reply?["message"] as? String ?? "Perch quit before the question was answered.")
                writer.write(textResult(id: requestID, text: AskUserTool.resultText(answer)))
            }
        }

        var buffer = Data()
        while true {
            let chunk = input.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[buffer.startIndex..<newline])
                buffer.removeSubrange(buffer.startIndex...newline)
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
                for reply in handle(message, connected: connected, link: link, token: token) {
                    writer.write(reply)
                }
            }
        }
        link.close()
        return 0
    }

    /// The replies to one MCP message. Tool calls are forwarded; their replies come later.
    static func handle(_ message: [String: Any], connected: Bool, link: BrokerLink, token: String) -> [[String: Any]] {
        let id = message["id"]
        switch message["method"] as? String {
        case "initialize":
            let version = (message["params"] as? [String: Any])?["protocolVersion"] as? String ?? "2024-11-05"
            return [["jsonrpc": "2.0", "id": id ?? 0, "result": [
                "protocolVersion": version,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "notchy-approvals", "version": "1"],
            ]]]
        case "tools/list":
            return [["jsonrpc": "2.0", "id": id ?? 0, "result": ["tools": [[
                "name": toolName,
                "description": "Ask the Perch user to approve or deny a tool call.",
                "inputSchema": ["type": "object",
                                "properties": ["tool_name": ["type": "string"], "input": ["type": "object"],
                                               "tool_use_id": ["type": "string"]],
                                "required": ["tool_name", "input"]],
            ], [
                "name": AskUserTool.name,
                "description": AskUserTool.description,
                "inputSchema": AskUserTool.inputSchema,
                // It changes nothing and reaches nobody but the user, which agents may ask about.
                "annotations": ["readOnlyHint": true, "destructiveHint": false, "openWorldHint": false],
            ]]]]]
        case "tools/call":
            guard let id else { return [] }
            let requestID = "\(id)"
            let params = message["params"] as? [String: Any] ?? [:]
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            if params["name"] as? String == AskUserTool.name {
                let question = (arguments["question"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !question.isEmpty else {
                    return [textResult(id: requestID, text: "ask_user needs a question.", isError: true)]
                }
                guard connected else {
                    return [textResult(id: requestID, text: AskUserTool.resultText(.unanswered("Perch isn't running, so nobody could be asked.")))]
                }
                link.send(["type": "question", "token": token, "requestID": requestID, "question": question,
                           "options": AskUserTool.options(from: arguments["options"])],
                          requestID: requestID, call: .question)
                return []
            }
            guard connected else {
                return [toolResult(id: requestID, decision: .deny("Perch isn't running, so this was denied."))]
            }
            let input = arguments["input"] ?? [String: Any]()
            let inputJSON = (try? JSONSerialization.data(withJSONObject: input)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            link.send(["type": "request", "token": token, "requestID": requestID,
                       "toolName": arguments["tool_name"] as? String ?? "a tool",
                       "input": inputJSON, "toolUseID": arguments["tool_use_id"] as? String ?? ""],
                      requestID: requestID, call: .approval(input: input))
            return []
        case "notifications/cancelled":
            if let requestID = (message["params"] as? [String: Any])?["requestId"] {
                link.withdraw(requestID: "\(requestID)", token: token)
            }
            return []
        case "ping":
            return [["jsonrpc": "2.0", "id": id ?? 0, "result": [String: Any]()]]
        default:
            guard let id, message["method"] != nil else { return [] } // Notifications need no reply.
            return [["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found"]]]
        }
    }

    /// The MCP tool result carrying the permission decision, in the shape Claude Code expects.
    static func toolResult(id: String, decision: BridgeDecisionWithInput) -> [String: Any] {
        let payload: [String: Any] = decision.allow
            ? ["behavior": "allow", "updatedInput": decision.input ?? [String: Any]()]
            : ["behavior": "deny", "message": decision.message ?? "Denied in Perch."]
        let text = (try? JSONSerialization.data(withJSONObject: payload)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return textResult(id: id, text: text)
    }

    /// An MCP tool result holding plain text.
    static func textResult(id: String, text: String, isError: Bool = false) -> [String: Any] {
        var result: [String: Any] = ["content": [["type": "text", "text": text]]]
        if isError { result["isError"] = true }
        return ["jsonrpc": "2.0", "id": Int(id).map { $0 as Any } ?? id, "result": result]
    }

    static func toolResult(id: String, decision: BridgeDecision) -> [String: Any] {
        toolResult(id: id, decision: BridgeDecisionWithInput(allow: decision.allow, message: decision.message, input: nil))
    }
}

/// A decision plus the original input, which an approval hands back unchanged.
struct BridgeDecisionWithInput {
    let allow: Bool
    let message: String?
    let input: Any?
}

/// The helper's connection to the broker.
final class BrokerLink: @unchecked Sendable {
    private let socketPath: String
    private var fd: Int32 = -1
    private let lock = NSLock()
    /// A tool call waiting for the user.
    enum Call {
        /// A permission request, with the input an approval hands back unchanged.
        case approval(input: Any)
        case question
    }

    private var calls: [String: Call] = [:]
    /// The broker's reply to a waiting call, or `nil` when NOTCHY went away before replying.
    var onReply: ((_ requestID: String, Call, _ reply: [String: Any]?) -> Void)?

    init(socketPath: String) { self.socketPath = socketPath }

    func connect() -> Bool {
        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0, var address = try? ApprovalBroker.address(socketPath) else { return false }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { Darwin.close(socketFD); return false }
        var noSigPipe: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        fd = socketFD
        Thread.detachNewThread { [weak self] in self?.readDecisions() }
        return true
    }

    func send(_ message: [String: Any], requestID: String, call: Call) {
        lock.withLock { calls[requestID] = call }
        write(message)
    }

    func withdraw(requestID: String, token: String) {
        lock.withLock { calls[requestID] = nil }
        write(["type": "withdraw", "token": token, "requestID": requestID])
    }

    func close() {
        if fd >= 0 { Darwin.close(fd) }
        fd = -1
    }

    private func write(_ message: [String: Any]) {
        guard fd >= 0, var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(UInt8(ascii: "\n"))
        _ = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, data.count) }
    }

    private func readDecisions() {
        var buffer = Data()
        var bytes = [UInt8](repeating: 0, count: 16_384)
        while fd >= 0 {
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count <= 0 { break }
            buffer.append(contentsOf: bytes.prefix(count))
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = Data(buffer[buffer.startIndex..<newline])
                buffer.removeSubrange(buffer.startIndex...newline)
                guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      let requestID = message["requestID"] as? String else { continue }
                let call = lock.withLock { calls.removeValue(forKey: requestID) }
                guard let call else { continue } // Withdrawn, or answered already.
                onReply?(requestID, call, message)
            }
        }
        // NOTCHY went away: deny whatever is still waiting, so Claude never hangs.
        let open = lock.withLock { () -> [String: Call] in defer { calls.removeAll() }; return calls }
        for (requestID, call) in open { onReply?(requestID, call, nil) }
    }
}

/// Writes JSON lines to a file handle from any thread, one at a time.
final class LineWriter: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()
    init(_ handle: FileHandle) { self.handle = handle }

    func write(_ message: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(UInt8(ascii: "\n"))
        lock.withLock { try? handle.write(contentsOf: data) }
    }
}
