import Foundation

/// What an installed agent CLI supports, detected from its own `--help` output so NOTCHY never
/// offers something the installed version can't do.
public struct ProviderCapabilities: Equatable, Sendable {
    /// Approvals can be answered from NOTCHY (Claude: `--permission-prompt-tool`; Codex: app-server).
    public var approvals: Bool
    /// Earlier conversations can be continued.
    public var resume: Bool
    public var modelSelection: Bool
    public var effortSelection: Bool
    /// A running turn can be cancelled. Always true: NOTCHY can at least end the process.
    public var cancel: Bool
    /// Reply text arrives as it is written rather than all at once.
    public var streamingText: Bool
    /// Codex only: the long-lived app-server protocol is available (otherwise `exec`).
    public var appServer: Bool
    /// Claude Code only: prompts can be sent one after another to a process that stays running
    /// (`--input-format stream-json`), so a turn doesn't wait for the CLI to start.
    public var keepsRunning: Bool
    /// No supported CLI can pause a turn and continue it later.
    public let pause = false

    public init(approvals: Bool, resume: Bool, modelSelection: Bool, effortSelection: Bool,
                cancel: Bool = true, streamingText: Bool, appServer: Bool, keepsRunning: Bool = false) {
        self.keepsRunning = keepsRunning
        self.approvals = approvals
        self.resume = resume
        self.modelSelection = modelSelection
        self.effortSelection = effortSelection
        self.cancel = cancel
        self.streamingText = streamingText
        self.appServer = appServer
    }

    /// What can be assumed before detection has run: only the basics every version has.
    public static func baseline(for provider: AgentChatBackend) -> ProviderCapabilities {
        if provider.speaksACP {
            return ProviderCapabilities(approvals: true, resume: true, modelSelection: false, effortSelection: false,
                                        streamingText: true, appServer: false)
        }
        return ProviderCapabilities(approvals: false, resume: true, modelSelection: true, effortSelection: false,
                             streamingText: provider == .claudeCode, appServer: false)
    }

    /// Detects capabilities from the CLI's help text.
    /// - Parameters:
    ///   - help: `claude --help` or `codex --help`.
    ///   - subcommandHelp: for Codex, `codex exec --help`, whose options include `--model`.
    public static func detect(_ provider: AgentChatBackend, help: String, subcommandHelp: String = "") -> ProviderCapabilities {
        switch provider {
        case .claudeCode:
            // `--permission-prompts` names the prompt tool in its help even where the tool flag is not listed on its own.
            let approvals = help.contains("--permission-prompt-tool") || help.contains("--permission-prompts")
            return ProviderCapabilities(
                approvals: approvals && help.contains("--mcp-config"),
                resume: help.contains("--resume"),
                modelSelection: help.contains("--model"),
                effortSelection: help.contains("--effort"),
                streamingText: help.contains("--include-partial-messages"),
                appServer: false,
                keepsRunning: help.contains("--input-format"))
        case .gemini, .cursor:
            // Everything comes with the protocol; what matters is whether this version speaks it.
            let speaksIt = provider == .gemini ? help.contains("--acp")
                : help.range(of: #"(?m)^\s+acp\b"#, options: .regularExpression) != nil
            return ProviderCapabilities(approvals: speaksIt, resume: speaksIt, modelSelection: false, effortSelection: false,
                                        streamingText: speaksIt, appServer: false)
        case .codex:
            let appServer = help.range(of: #"(?m)^\s+app-server\b"#, options: .regularExpression) != nil
            let options = help + "\n" + subcommandHelp
            return ProviderCapabilities(
                approvals: appServer,
                resume: help.range(of: #"(?m)^\s+resume\b"#, options: .regularExpression) != nil || subcommandHelp.contains("resume"),
                modelSelection: options.contains("--model"),
                effortSelection: options.contains("-c, --config"),
                streamingText: appServer, // app-server streams agent-message deltas; exec does not
                appServer: appServer)
        }
    }
}

/// Why a turn failed, so the UI can say something useful and the state machine can tell a usage
/// limit (wait, or switch agent) from a real error.
public enum AgentFailure: Equatable, Sendable {
    case usageLimit(String)
    case unauthorized(String)
    case other(String)

    public var message: String {
        switch self {
        case let .usageLimit(text), let .unauthorized(text), let .other(text): text
        }
    }

    /// Classifies an error from its text and, for Codex, its `codexErrorInfo`.
    public static func classify(_ message: String, codexErrorInfo: String? = nil) -> AgentFailure {
        if let info = codexErrorInfo {
            if info == "usageLimitExceeded" || info == "rateLimitExceeded" || info == "sessionBudgetExceeded" {
                return .usageLimit(message)
            }
            if info == "unauthorized" { return .unauthorized(message) }
        }
        let lower = message.lowercased()
        if ["usage limit", "rate limit", "limit reached", "hit your limit", "credit balance is too low", "quota"]
            .contains(where: lower.contains) {
            return .usageLimit(message)
        }
        if ["not logged in", "unauthorized", "please run /login", "invalid api key", "authentication"]
            .contains(where: lower.contains) {
            return .unauthorized(message)
        }
        return .other(message)
    }
}
