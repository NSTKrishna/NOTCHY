import Foundation

/// An agent asking the user something it can't decide alone, through Perch's own `ask_user`
/// tool. The tool is Perch's, not the agent's, so every agent that can call an MCP tool asks the
/// same way; the turn waits until the user answers or skips.
public struct UserQuestion: Identifiable, Hashable, Sendable {
    /// Unique within Perch: the session plus the tool call's id.
    public let id: String
    /// The Perch session the question belongs to.
    public let sessionKey: String
    /// The agent's id for the tool call.
    public let providerRequestID: String
    public let provider: AgentChatBackend
    public let question: String
    /// Answers the agent suggests. The user may always type something else.
    public let options: [String]
    public let createdAt: Date

    public static let maximumQuestionLength = 1_000
    public static let maximumOptions = 6
    public static let maximumOptionLength = 120

    /// What the agent sent is cut to a size that fits the card: it is another program's text.
    public init(sessionKey: String, providerRequestID: String, provider: AgentChatBackend,
                question: String, options: [String], createdAt: Date) {
        self.id = sessionKey + "#" + providerRequestID
        self.sessionKey = sessionKey
        self.providerRequestID = providerRequestID
        self.provider = provider
        self.question = Self.clip(question, Self.maximumQuestionLength)
        var seen = Set<String>()
        self.options = options
            .map { Self.clip($0, Self.maximumOptionLength) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .prefix(Self.maximumOptions).map { $0 }
        self.createdAt = createdAt
    }

    private static func clip(_ text: String, _ length: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > length ? String(trimmed.prefix(length - 1)) + "…" : trimmed
    }
}

/// What goes back to the agent for a question.
public enum QuestionReply: Hashable, Sendable {
    case answer(String)
    /// Nobody answered: the user skipped it, the session ended, or Perch quit. Says why.
    case unanswered(String)
}

/// How Perch's `ask_user` tool is described to agents, and what they are told about it.
public enum AskUserTool {
    public static let name = "ask_user"

    public static let description = """
        Ask the person you are working for a question and wait for their answer. Use it when you need a \
        decision, a preference or a missing fact that only they can give. Ask one short question at a time. \
        Offer up to \(UserQuestion.maximumOptions) short options when the choices are known; they can always answer in their own words.
        """

    public static var inputSchema: [String: Any] {
        ["type": "object",
         "properties": [
            "question": ["type": "string", "description": "The question, in one or two short sentences."],
            "options": ["type": "array", "items": ["type": "string"], "maxItems": UserQuestion.maximumOptions,
                        "description": "Suggested answers, a few words each. Leave out for an open question."],
         ],
         "required": ["question"]]
    }

    /// Added to the agent's instructions for a session where the tool is on offer.
    public static func instructions(toolName: String) -> String {
        """
        You are being used through Perch, a small chat window. When you need a decision, a preference or \
        missing information from the user before you can continue, call the \(toolName) tool and wait for \
        the answer; don't guess, and don't end your turn only to ask. Keep each question short. Don't ask \
        about what you can find out yourself.
        """
    }

    /// The options from a tool call: strings, or objects with a `label`.
    public static func options(from value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { option in
            (option as? String) ?? (option as? [String: Any])?["label"] as? String
        }
    }

    /// The text the agent reads as the tool's result.
    public static func resultText(_ reply: QuestionReply) -> String {
        switch reply {
        case let .answer(text):
            return text
        case let .unanswered(reason):
            return "No answer: \(reason) Carry on with your best judgement, and say what you assumed."
        }
    }
}
