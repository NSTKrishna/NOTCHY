import AppKit
import Darwin
import NotchyCore

/// The real Mac, for `AgentDetector`: file checks and Launch Services, nothing more.
struct SystemDetectionEnvironment: AgentDetectionEnvironment {
    let homeDirectory = NSHomeDirectory()

    func environmentValue(_ key: String) -> String? {
        ProcessInfo.processInfo.environment[key]
    }

    func isExecutableFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
            && FileManager.default.isExecutableFile(atPath: path)
    }

    func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    func resolvingSymlinks(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    func applications(bundleIdentifier: String) -> [AppInstall] {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleIdentifier)
            // Skip copies in the Trash and inside other bundles (e.g. installer caches).
            .filter { !$0.path.contains("/.Trash/") }
            .compactMap { url in
                let bundle = Bundle(url: url)
                let name = FileManager.default.displayName(atPath: url.path)
                return AppInstall(
                    path: url.path,
                    bundleIdentifier: bundleIdentifier,
                    name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                    version: bundle?.infoDictionary?["CFBundleShortVersionString"] as? String
                )
            }
    }

    func nvmNodeVersions() -> [String] {
        let folder = homeDirectory + "/.nvm/versions/node"
        return (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    }
}

/// Runs a command with a time limit and returns its standard output.
enum CommandRunner {
    static func output(of executable: String, arguments: [String], environment: [String: String]? = nil,
                       timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return nil }

        // Read while it runs, so a chatty command cannot block on a full pipe.
        let collected = OutputBuffer()
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            collected.set(stdout.fileHandleForReading.readDataToEndOfFile())
            drained.signal()
        }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = finished.wait(timeout: .now() + 1)
            return nil
        }
        // A background child that inherited the pipe can keep it open; don't wait on it forever.
        guard drained.wait(timeout: .now() + 1) == .success else { return nil }
        return String(decoding: collected.get(), as: UTF8.self)
    }

    private final class OutputBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func set(_ value: Data) { lock.withLock { data = value } }
        func get() -> Data { lock.withLock { data } }
    }
}

/// The PATH the user's login shell sets up: what `claude` or `codex` in Terminal would see.
enum LoginShell {
    private static let marker = "__NOTCHY_PATH__"

    /// Runs the shell as an interactive login shell, since tools like nvm only add themselves
    /// to PATH in `.zshrc`. Gives up after a few seconds if a startup file waits for input.
    static func path() -> String? {
        let shell = userShell()
        let script = "printf '\(marker)%s\(marker)' \"$PATH\""
        guard let output = CommandRunner.output(of: shell, arguments: ["-ilc", script], timeout: 4),
              let start = output.range(of: marker),
              let end = output.range(of: marker, range: start.upperBound..<output.endIndex)
        else { return nil }
        let path = String(output[start.upperBound..<end.lowerBound])
        return path.isEmpty ? nil : path
    }

    private static func userShell() -> String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            let path = String(cString: shell)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return "/bin/zsh"
    }
}

/// Lists running processes from the kernel. Needs no permission for the user's own processes;
/// other users' processes come back without arguments and simply do not match any agent.
enum ProcessList {
    static func snapshot() -> [RunningProcess] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard count > 0 else { return [] }

        return pids.prefix(Int(count)).compactMap { pid -> RunningProcess? in
            guard pid > 0 else { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return RunningProcess(
                pid: pid,
                parentPID: Int32(info.pbi_ppid),
                executablePath: executablePath(pid),
                arguments: arguments(pid)
            )
        }
    }

    private static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// `argv` from `KERN_PROCARGS2`: argc, the exec path, padding, then the arguments.
    private static func arguments(_ pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }

        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 } // exec path
        while index < size, buffer[index] == 0 { index += 1 } // padding

        var arguments: [String] = []
        while arguments.count < argc, index < size {
            var end = index
            while end < size, buffer[end] != 0 { end += 1 }
            arguments.append(String(decoding: buffer[index..<end], as: UTF8.self))
            index = end + 1
        }
        return arguments
    }
}

/// Asks a CLI for its version. Only ever done for agents the user has turned on.
enum CommandVersion {
    static func of(_ command: CommandInstall, searchPath: [String]) -> String? {
        var environment = ProcessInfo.processInfo.environment
        // Script-based CLIs start with `#!/usr/bin/env node`; give them the PATH that finds node.
        environment["PATH"] = searchPath.joined(separator: ":")
        guard let output = CommandRunner.output(of: command.path, arguments: ["--version"],
                                                environment: environment, timeout: 5)
        else { return nil }
        let firstLine = output.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        guard let range = firstLine.range(of: #"\d+\.\d+(\.\d+)?([-.+][0-9A-Za-z.]+)?"#,
                                          options: .regularExpression)
        else { return nil }
        return String(firstLine[range])
    }
}

/// Runs a CLI's `--help` to see what the installed version supports.
enum CommandCapabilities {
    static func detect(_ backend: AgentChatBackend, command: CommandInstall, searchPath: [String]) -> ProviderCapabilities {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPath.joined(separator: ":")
        environment["NO_COLOR"] = "1"
        let help = CommandRunner.output(of: command.path, arguments: ["--help"], environment: environment, timeout: 8) ?? ""
        let subcommand = backend == .codex
            ? CommandRunner.output(of: command.path, arguments: ["exec", "--help"], environment: environment, timeout: 8) ?? ""
            : ""
        guard !help.isEmpty else { return .baseline(for: backend) }
        return ProviderCapabilities.detect(backend, help: help, subcommandHelp: subcommand)
    }
}
