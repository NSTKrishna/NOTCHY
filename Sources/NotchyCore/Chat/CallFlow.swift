import Foundation

/// A call with the agent: you talk, it works, it says what it needs or what it did, and it
/// listens again. This is the order of things and nothing else, so it can be tested; the app does
/// the listening and the speaking it asks for.
///
///     listening → working → speaking → listening
///
/// Unless it `hearsInterruptions`, it never listens while it speaks (the microphone would hear
/// the speaker). Where the app can take its own voice out of what the microphone hears, it keeps
/// the microphone open while it speaks, and talking over it gives the user the floor. It stops
/// listening by itself when nobody talks: the call goes on hold, still speaking when the agent
/// has something to say.
public struct CallFlow: Equatable, Sendable {
    public enum Stage: Equatable, Sendable {
        /// The microphone is on.
        case listening
        /// The agent has the turn.
        case working
        case speaking
        /// Nobody is talking and nothing is running. The call is still on.
        case onHold
    }

    public enum Event: Equatable, Sendable {
        /// Listening ended with something said.
        case heard
        /// Listening ended with nothing said.
        case heardNothing
        /// Listening was called off.
        case stoppedListening
        /// The agent asked a question, to be read out.
        case question(String)
        /// Something to say that needs no spoken answer: an approval waiting on screen, or a
        /// sentence of the reply while the agent is still at work.
        case notice(String)
        /// A sentence of the reply, while the agent is still at work. Never said over the user.
        case saying(String)
        /// The user started talking while something was being said.
        case interrupted
        /// The turn ended, with what to say about it.
        case turnEnded(String)
        /// One thing has been said to the end.
        case spoke
        /// The user wants the floor: stop talking and listen, or send what was said so far.
        case talk
        /// A question was answered on screen, not aloud.
        case answeredOnScreen
    }

    public enum Effect: Equatable, Sendable {
        case listen
        /// Open the microphone while speaking, only to notice the user talking (it arrives as
        /// `interrupted`). A `listen` that follows goes on with what it has heard.
        case watch
        /// End listening and keep what was heard (it arrives as `heard`).
        case finishListening
        /// End listening and drop what was heard.
        case cancelListening
        case speak(String)
        case stopSpeaking
        /// Send what was heard: a new prompt, or the answer to the question on screen.
        case submit
    }

    public private(set) var stage: Stage = .onHold
    /// Whether the user gets the floor once everything has been said.
    private var listensNext = false
    /// Things still being said.
    private var utterances = 0
    /// Times in a row that listening heard nothing.
    private var silences = 0
    private var turnActive = false

    /// Hearing nothing this many times in a row puts the call on hold.
    public static let silencesBeforeHold = 2

    /// Whether the microphone stays open while something is said, so talking interrupts it.
    public let hearsInterruptions: Bool

    public init(hearsInterruptions: Bool = false) {
        self.hearsInterruptions = hearsInterruptions
    }

    /// Begins the call: with the question that is already waiting, behind a turn that is
    /// already running, or by listening.
    public mutating func start(question: String? = nil, working: Bool = false) -> [Effect] {
        turnActive = working || question != nil
        if let question { return handle(.question(question)) }
        if working {
            stage = .working
            return []
        }
        stage = .listening
        return [.listen]
    }

    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .heard:
            guard stage == .listening else { return [] }
            silences = 0
            stage = .working
            turnActive = true
            return [.submit]

        case .heardNothing:
            guard stage == .listening else { return [] }
            silences += 1
            guard silences < Self.silencesBeforeHold else {
                stage = .onHold
                return []
            }
            return [.listen]

        case .stoppedListening:
            guard stage == .listening else { return [] }
            stage = turnActive ? .working : .onHold
            return []

        case let .question(text):
            turnActive = true
            return say(text, thenListen: true)

        case let .turnEnded(text):
            turnActive = false
            return say(text, thenListen: true)

        case let .notice(text):
            // Whoever had the floor after this keeps it.
            return say(text, thenListen: stage == .listening || (stage == .speaking && listensNext))

        case let .saying(text):
            // While the user talks, the reply is left on screen.
            guard stage != .listening else { return [] }
            return say(text, thenListen: stage == .speaking && listensNext)

        case .interrupted:
            // Even with the agent still at work: what is said then waits in the message.
            guard stage == .speaking else { return [] }
            utterances = 0
            silences = 0
            stage = .listening
            return [.stopSpeaking, .listen]

        case .spoke:
            guard stage == .speaking else { return [] }
            utterances -= 1
            guard utterances <= 0 else { return [] }
            return afterSpeaking()

        case .talk:
            switch stage {
            case .speaking:
                return [.stopSpeaking] + afterSpeaking(listen: listensNext || !turnActive)
            case .listening:
                return [.finishListening]
            case .onHold:
                silences = 0
                stage = .listening
                return [.listen]
            case .working:
                return []
            }

        case .answeredOnScreen:
            turnActive = true
            switch stage {
            case .listening:
                stage = .working
                return [.cancelListening]
            case .speaking:
                utterances = 0
                stage = .working
                return [.stopSpeaking] + (hearsInterruptions ? [.cancelListening] : [])
            case .onHold, .working:
                stage = .working
                return []
            }
        }
    }

    private mutating func say(_ text: String, thenListen: Bool) -> [Effect] {
        let wasListening = stage == .listening, wasSpeaking = stage == .speaking
        let spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        silences = 0
        listensNext = thenListen
        guard !spoken.isEmpty else {
            // Nothing to say: go straight to what follows, unless something else is being said.
            if stage == .speaking || (wasListening && thenListen) { return [] }
            return (wasListening ? [.cancelListening] : []) + afterSpeaking()
        }
        stage = .speaking
        utterances += 1
        return (wasListening ? [.cancelListening] : []) + [.speak(spoken)]
            + (hearsInterruptions && !wasSpeaking ? [.watch] : [])
    }

    private mutating func afterSpeaking(listen: Bool? = nil) -> [Effect] {
        utterances = 0
        if listen ?? listensNext {
            stage = .listening
            return [.listen]
        }
        stage = turnActive ? .working : .onHold
        // Nobody has the floor: the microphone that watched for an interruption closes.
        return hearsInterruptions ? [.cancelListening] : []
    }
}

/// What is said aloud in a call. A reply is written to be read, with code, tables and links;
/// read out in full it is unusable, so only its opening is spoken and the rest is left on screen.
public enum SpokenText {
    /// Said after a reply that was cut short or had parts that can't be spoken.
    public static let more = "The rest is in Perch."
    /// Said for a reply with nothing in it that can be spoken.
    public static let nothingSpeakable = "Done. The answer is in Perch."

    /// The opening of a reply, in plain words.
    public static func reply(_ markdown: String, limit: Int = 300) -> String {
        var omitted = false, inCode = false
        var lines: [String] = []
        for raw in markdown.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                inCode.toggle()
                omitted = true
                continue
            }
            if inCode || line.hasPrefix("|") {
                omitted = true
                continue
            }
            line = line.replacingOccurrences(of: #"^(#{1,6}|>|[-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
            line = plain(line)
            guard !line.isEmpty else { continue }
            if let last = line.last, !".!?:;,".contains(last) { line += "." }
            lines.append(line)
        }
        let text = lines.joined(separator: " ")
        var spoken = ""
        var cut = false
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
            guard let sentence else { return }
            if !spoken.isEmpty, spoken.count + sentence.count > limit {
                cut = true
                stop = true
                return
            }
            spoken += sentence
        }
        spoken = spoken.trimmingCharacters(in: .whitespaces)
        if spoken.count > limit {
            // One very long sentence: stop at a word.
            let head = spoken.prefix(limit)
            spoken = String(head[..<(head.lastIndex(of: " ") ?? head.endIndex)]) + "."
            cut = true
        }
        if spoken.isEmpty { return omitted ? nothingSpeakable : "Done." }
        return cut || omitted ? spoken + " " + more : spoken
    }

    /// A question and the answers on offer.
    public static func question(_ question: UserQuestion) -> String {
        var text = plain(question.question)
        if let last = text.last, !".!?".contains(last) { text += "?" }
        let options = question.options.map(plain)
        switch options.count {
        case 0: return text
        case 1: return text + " The suggested answer is \(options[0])."
        default: return text + " Your options are: " + options.dropLast().joined(separator: ", ") + ", or " + options[options.count - 1] + "."
        }
    }

    /// What to say when a turn is over, however it ended.
    public static func ending(of turn: AgentTurn) -> String {
        switch turn.phase {
        case .done: reply(turn.answer)
        case let .failed(message): "That failed. " + reply(message, limit: 160)
        case .usageLimited: "The usage limit was reached."
        case .stopped: "Stopped."
        case .thinking, .streaming, .waitingForApproval: ""
        }
    }

    /// An approval waiting on screen. It is never answered aloud: a misheard word mustn't run a command.
    public static func approval(_ request: ApprovalRequest) -> String {
        "Approval needed: " + plain(request.title) + ". It's waiting in Perch."
    }

    /// Whether what the microphone heard is only Perch's own voice coming back: every word of it
    /// is in what is being said. Echo cancellation takes most of it out; this catches the rest, so
    /// Perch doesn't interrupt itself.
    public static func isEcho(_ heard: String, of spoken: String) -> Bool {
        func words(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let said = Set(words(spoken))
        return words(heard).allSatisfy(said.contains)
    }

    /// Without the marks that are for the eye.
    fileprivate static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"https?://\S+"#, with: "a link", options: .regularExpression)
            .replacingOccurrences(of: #"[*`“”]|__"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

/// What is said while a reply is still arriving: each sentence as soon as it is complete, so a
/// call isn't silent until the turn is over. Like `SpokenText.reply`, it leaves out code and
/// tables and says only the opening of each block of text; unlike it, it also says the short
/// remarks the agent makes between steps, since they tell the listener what is going on.
public struct SpokenStream: Equatable, Sendable {
    private let limit: Int
    /// The line still arriving, less what has been said of it.
    private var line = ""
    /// Whether part of `line` has been said already, so it no longer starts with its marker.
    private var midLine = false
    private var inCode = false
    /// Characters said of the block of text under way.
    private var said = 0
    /// Whether the block under way ran past the limit, or had parts that can't be spoken.
    private var cut = false, omitted = false
    private var heardText = false, saidAnything = false
    /// Everything said so far, to not say it again as the reason a turn failed.
    private var saidSoFar = ""
    /// Joined in the middle of a block: stay quiet until the next one, not to start mid-sentence.
    private var waitsForBlock: Bool

    /// `joiningMidTurn` is for a call that begins while the agent is already replying.
    public init(limit: Int = 300, joiningMidTurn: Bool = false) {
        self.limit = limit
        waitsForBlock = joiningMidTurn
    }

    /// More reply text. Returns the sentences it completed, if any.
    public mutating func feed(_ delta: String) -> String? {
        guard !waitsForBlock else { return nil }
        heardText = true
        line += delta
        var sentences: [String] = []
        while let newline = line.firstIndex(where: \.isNewline) {
            let whole = String(line[..<newline])
            line = String(line[line.index(after: newline)...])
            sentences += take(whole, complete: true)
        }
        sentences += take(line, complete: false)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// The text paused (a step began, a question was asked): what was held back as a sentence
    /// possibly still growing is said now.
    public mutating func flush() -> String? {
        let sentences = take(line, complete: true)
        line = ""
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }

    /// A new block of reply text begins, with its own allowance.
    public mutating func startBlock() -> String? {
        let last = flush()
        (inCode, said, cut, omitted, waitsForBlock) = (false, 0, false, false, false)
        return last
    }

    /// How a turn's speech ends.
    public struct Ending: Equatable, Sendable {
        /// What was still to say of the reply itself.
        public var last: String?
        /// Words about the turn: that it failed, that it is done, that there is more on screen.
        public var closing: String?
        /// The reply had more than was said: it was cut short, or held code or a table.
        public var leftUnsaid = false

        public var text: String { [last, closing].compactMap { $0 }.joined(separator: " ") }
    }

    /// Everything said of the reply so far.
    public var saidAloud: String { saidSoFar.trimmingCharacters(in: .whitespaces) }

    /// What is left to say now the turn is over, however it ended.
    public mutating func ending(of turn: AgentTurn) -> String { end(of: turn).text }

    /// The same in its parts, for a caller that has something better than `closing` to say.
    public mutating func end(of turn: AgentTurn) -> Ending {
        // An agent can write its error as the reply and then fail with it: once is enough.
        if case let .failed(message) = turn.phase {
            let reason = SpokenText.reply(message, limit: 40).replacingOccurrences(of: " " + SpokenText.more, with: "")
            let last = flush()
            let saidIt = saidSoFar.contains(reason.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))
            return Ending(last: last, closing: saidIt ? "That failed." : SpokenText.ending(of: turn))
        }
        // Nothing streamed (the reply came whole, or the call joined too late): say its opening.
        guard turn.phase == .done, heardText else {
            let whole = SpokenText.ending(of: turn)
            let unsaid = turn.phase == .done && (whole.hasSuffix(SpokenText.more) || whole == SpokenText.nothingSpeakable)
            return Ending(last: nil, closing: whole, leftUnsaid: unsaid)
        }
        let last = flush()
        if cut || omitted {
            return Ending(last: last, closing: said > 0 ? SpokenText.more : SpokenText.nothingSpeakable, leftUnsaid: true)
        }
        return Ending(last: last, closing: saidAnything ? nil : "Done.")
    }

    /// The sentences of one line that can be said now: all of them if the line is `complete`,
    /// else all but the last, which may still be growing and is kept in `line`.
    private mutating func take(_ raw: String, complete: Bool) -> [String] {
        defer { if complete { midLine = false } }
        // An unfinished line keeps the space at its end: the next word follows it.
        var text = complete ? raw.trimmingCharacters(in: .whitespaces) : String(raw.drop { $0 == " " || $0 == "\t" })
        if !midLine {
            if text.hasPrefix("```") || text.hasPrefix("~~~") {
                if complete {
                    inCode.toggle()
                    omitted = true
                }
                return []
            }
            if inCode || text.hasPrefix("|") {
                omitted = true
                return []
            }
            // "``" may yet become a fence.
            if !complete, !text.isEmpty, text.allSatisfy({ $0 == "`" || $0 == "~" }) { return [] }
            text = text.replacingOccurrences(of: #"^(#{1,6}|>|[-*•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        }
        var parts: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence { parts.append(sentence) }
        }
        if !complete {
            guard parts.count > 1 else { return [] }
            line = parts.removeLast()
            midLine = true
        }
        var sentences: [String] = []
        for (index, part) in parts.enumerated() {
            var sentence = SpokenText.plain(part)
            guard !sentence.isEmpty, !cut else { continue }
            if complete, index == parts.count - 1, let last = sentence.last, !".!?:;,".contains(last) { sentence += "." }
            if said > 0, said + sentence.count > limit {
                cut = true
                continue
            }
            if sentence.count > limit {
                // One very long sentence: stop at a word.
                let head = sentence.prefix(limit)
                sentence = String(head[..<(head.lastIndex(of: " ") ?? head.endIndex)]) + "."
                cut = true
            }
            said += sentence.count + 1
            saidAnything = true
            saidSoFar += sentence + " "
            sentences.append(sentence)
        }
        return sentences
    }
}
