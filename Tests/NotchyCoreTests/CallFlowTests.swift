import Foundation
import Testing
@testable import NotchyCore

// MARK: - The order of a call

@Test func callListensSendsSpeaksTheReplyAndListensAgain() {
    var call = CallFlow()
    #expect(call.start() == [.listen])
    #expect(call.stage == .listening)
    #expect(call.handle(.heard) == [.submit])
    #expect(call.stage == .working)
    #expect(call.handle(.turnEnded("Done.")) == [.speak("Done.")])
    #expect(call.stage == .speaking)
    #expect(call.handle(.spoke) == [.listen])
    #expect(call.stage == .listening)
}

@Test func questionIsReadOutThenTheAnswerIsHeardAndSent() {
    var call = CallFlow()
    _ = call.start()
    _ = call.handle(.heard)
    #expect(call.handle(.question("Which database?")) == [.speak("Which database?")])
    #expect(call.handle(.spoke) == [.listen])
    #expect(call.handle(.heard) == [.submit])
    #expect(call.stage == .working)
}

@Test func callNeverListensWhileItSpeaks() {
    var call = CallFlow()
    _ = call.start()
    // Typed and sent while the microphone was on: the reply calls the listening off first.
    #expect(call.handle(.turnEnded("All set.")) == [.cancelListening, .speak("All set.")])
    #expect(call.handle(.heard) == []) // A late result from the microphone changes nothing.
    #expect(call.stage == .speaking)
}

@Test func silenceTwiceInARowPutsTheCallOnHoldAndTalkingResumesIt() {
    var call = CallFlow()
    _ = call.start()
    #expect(call.handle(.heardNothing) == [.listen])
    #expect(call.handle(.heardNothing) == [])
    #expect(call.stage == .onHold)
    // Still on: what the agent says next is spoken, and then it listens again.
    #expect(call.handle(.question("Ship it?")) == [.speak("Ship it?")])
    #expect(call.handle(.spoke) == [.listen])
    #expect(call.handle(.heardNothing) == [.listen]) // The count began again.
    _ = call.handle(.heardNothing)
    #expect(call.handle(.talk) == [.listen])
    #expect(call.stage == .listening)
}

@Test func talkingInterruptsSpeechAndSendsEarlyWhileListening() {
    var call = CallFlow()
    _ = call.start()
    _ = call.handle(.heard)
    _ = call.handle(.turnEnded("A long answer."))
    #expect(call.handle(.talk) == [.stopSpeaking, .listen])
    #expect(call.handle(.spoke) == []) // The cut-off speech reporting in late.
    #expect(call.handle(.talk) == [.finishListening])
    #expect(call.handle(.heard) == [.submit])
    #expect(call.handle(.talk) == []) // Nothing to interrupt while the agent works.
}

@Test func approvalIsAnnouncedWithoutGivingUpTheTurn() {
    var call = CallFlow()
    _ = call.start()
    _ = call.handle(.heard)
    #expect(call.handle(.notice("Approval needed.")) == [.speak("Approval needed.")])
    #expect(call.handle(.spoke) == [])
    #expect(call.stage == .working)
    // Interrupting it doesn't open the microphone either: the agent still has the turn.
    _ = call.handle(.notice("Approval needed."))
    #expect(call.handle(.talk) == [.stopSpeaking])
    #expect(call.stage == .working)
    // Said while a question is being read: the user still gets the floor after both.
    _ = call.handle(.question("Which one?"))
    _ = call.handle(.notice("Approval needed."))
    #expect(call.handle(.spoke) == [])
    #expect(call.handle(.spoke) == [.listen])
}

@Test func answeringOnScreenStopsTheMicrophoneOrTheReading() {
    var call = CallFlow()
    _ = call.start(question: "Which one?")
    #expect(call.stage == .speaking)
    #expect(call.handle(.answeredOnScreen) == [.stopSpeaking])
    #expect(call.stage == .working)
    _ = call.handle(.question("And then?"))
    _ = call.handle(.spoke)
    #expect(call.handle(.answeredOnScreen) == [.cancelListening])
    #expect(call.stage == .working)
}

@Test func callStartedBehindARunningTurnWaitsForIt() {
    var call = CallFlow()
    #expect(call.start(working: true) == [])
    #expect(call.stage == .working)
    #expect(call.handle(.turnEnded("")) == [.listen]) // Nothing to say: straight to listening.
}

// MARK: - What is said

@Test func spokenReplyLeavesOutWhatCannotBeRead() {
    let reply = """
    ## Fixed
    The crash came from **`VoiceInput`**: see [the docs](https://example.com/a) or https://example.com/b.

    ```swift
    let x = 1
    ```
    | a | b |
    - Tests pass
    """
    #expect(SpokenText.reply(reply)
        == "Fixed. The crash came from VoiceInput: see the docs or a link. Tests pass. The rest is in Perch.")
    #expect(SpokenText.reply("All 12 tests pass.") == "All 12 tests pass.")
    #expect(SpokenText.reply("```\ncode\n```") == "Done. The answer is in Perch.")
    #expect(SpokenText.reply("  ") == "Done.")
}

@Test func spokenReplyStopsAtASentenceWithinTheLimit() {
    let long = (1...30).map { "Sentence number \($0) is here." }.joined(separator: " ")
    let spoken = SpokenText.reply(long, limit: 80)
    #expect(spoken == "Sentence number 1 is here. Sentence number 2 is here. " + SpokenText.more)
    let endless = String(repeating: "word ", count: 200)
    #expect(SpokenText.reply(endless, limit: 50).count <= 50 + 1 + SpokenText.more.count)
}

@Test func spokenQuestionListsItsOptions() {
    func question(_ text: String, _ options: [String]) -> UserQuestion {
        UserQuestion(sessionKey: "s", providerRequestID: "1", provider: .codex, question: text, options: options, createdAt: .now)
    }
    #expect(SpokenText.question(question("Which `database`", ["SQLite", "Postgres", "Mongo"]))
        == "Which database? Your options are: SQLite, Postgres, or Mongo.")
    #expect(SpokenText.question(question("Ship it?", [])) == "Ship it?")
    #expect(SpokenText.question(question("Ship it?", ["Yes"])) == "Ship it? The suggested answer is Yes.")
}

@Test func spokenEndingFollowsHowTheTurnEnded() {
    var done = AgentTurn(id: "t", prompt: "p")
    done.apply(.textDelta("Renamed the file."))
    done.apply(.finished(result: nil))
    #expect(SpokenText.ending(of: done) == "Renamed the file.")
    var failed = AgentTurn(id: "t", prompt: "p")
    failed.apply(.failed(message: "Not logged in"))
    #expect(SpokenText.ending(of: failed) == "That failed. Not logged in.")
    var stopped = AgentTurn(id: "t", prompt: "p")
    stopped.stop()
    #expect(SpokenText.ending(of: stopped) == "Stopped.")
    let approval = ApprovalRequest(sessionKey: "s", providerRequestID: "1", provider: .codex, kind: .command,
                                   title: "Run “swift test”", detail: nil, reason: nil, allowsSessionApproval: false, createdAt: .now)
    #expect(SpokenText.approval(approval) == "Approval needed: Run swift test. It's waiting in Perch.")
}

// MARK: - Said as it arrives

@Test func streamSaysEachSentenceOnceItIsComplete() {
    var stream = SpokenStream()
    #expect(stream.feed("I'll check the te") == nil)
    #expect(stream.feed("sts first.") == nil) // It may still grow: "first.swift".
    #expect(stream.feed(" Then **the") == "I'll check the tests first.")
    #expect(stream.feed("** build. And") == "Then the build.")
    #expect(stream.flush() == "And.")
    #expect(stream.flush() == nil)
}

@Test func streamSaysWhatTheWholeReplyWouldHaveSaid() {
    let reply = """
    ## Fixed
    The crash came from **`VoiceInput`**: see [the docs](https://example.com/a) or https://example.com/b.

    ```swift
    let x = 1
    ```
    | a | b |
    - Tests pass
    """
    var stream = SpokenStream()
    var said: [String] = []
    for character in reply { said += [stream.feed(String(character))].compactMap { $0 } }
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.textDelta(reply))
    turn.apply(.finished(result: nil))
    said.append(stream.ending(of: turn))
    #expect(said.joined(separator: " ") == SpokenText.reply(reply))
    #expect(said.count > 2)
}

@Test func streamStopsAtTheLimitAndEachBlockHasItsOwn() {
    var stream = SpokenStream(limit: 40)
    #expect(stream.feed("Looking at the tests now.\n") == "Looking at the tests now.")
    #expect(stream.feed("This sentence does not fit any more.\n") == nil)
    #expect(stream.startBlock() == nil)
    #expect(stream.feed("All of them pass.\nA second line that is too long to say.\n") == "All of them pass.")
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.textDelta("x"))
    turn.apply(.finished(result: nil))
    #expect(stream.ending(of: turn) == SpokenText.more)
}

@Test func streamEndingCoversRepliesItNeverHeard() {
    var whole = AgentTurn(id: "t", prompt: "p")
    whole.apply(.finished(result: "Renamed the file."))
    var stream = SpokenStream()
    #expect(stream.ending(of: whole) == "Renamed the file.")

    // A call that began mid-reply waits for the next block.
    var late = SpokenStream(joiningMidTurn: true)
    #expect(late.feed("ished the first part. More") == nil)
    #expect(late.startBlock() == nil)
    #expect(late.feed("Now the tests. They") == "Now the tests.")

    var failed = AgentTurn(id: "t", prompt: "p")
    failed.apply(.textDelta("Trying. "))
    failed.apply(.failed(message: "Not logged in"))
    var failing = SpokenStream()
    _ = failing.feed("Trying. ")
    #expect(failing.ending(of: failed) == "Trying. That failed. Not logged in.")

    var code = AgentTurn(id: "t", prompt: "p")
    code.apply(.textDelta("```\ncode\n```"))
    code.apply(.finished(result: nil))
    var fenced = SpokenStream()
    #expect(fenced.feed("```\ncode\n```") == nil)
    #expect(fenced.ending(of: code) == "Done. The answer is in Perch.")
}

@Test func callSpeaksDuringTheTurnAndListensOnlyAfterIt() {
    var call = CallFlow()
    _ = call.start()
    _ = call.handle(.heard)
    #expect(call.handle(.notice("Checking the tests.")) == [.speak("Checking the tests.")])
    #expect(call.handle(.spoke) == [])
    #expect(call.stage == .working)
    #expect(call.handle(.notice("They pass.")) == [.speak("They pass.")])
    // The turn ends with nothing more to say while that is still being said.
    #expect(call.handle(.turnEnded("")) == [])
    #expect(call.stage == .speaking)
    #expect(call.handle(.spoke) == [.listen])
}

// MARK: - Talking over it

@Test func talkingOverTheReplyStopsItAndKeepsListening() {
    var call = CallFlow(hearsInterruptions: true)
    _ = call.start()
    _ = call.handle(.heard)
    // The microphone opens with the first thing said, and once for all that follows it.
    #expect(call.handle(.turnEnded("All 12 tests pass.")) == [.speak("All 12 tests pass."), .watch])
    #expect(call.handle(.notice("Approval needed.")) == [.speak("Approval needed.")])
    #expect(call.handle(.interrupted) == [.stopSpeaking, .listen])
    #expect(call.stage == .listening)
    // What was still being said when it stopped changes nothing.
    #expect(call.handle(.spoke) == [])
    #expect(call.handle(.heard) == [.submit])
}

@Test func microphoneThatWatchedClosesWhenNobodyHasTheFloor() {
    var call = CallFlow(hearsInterruptions: true)
    _ = call.start()
    _ = call.handle(.heard)
    #expect(call.handle(.saying("Checking the tests.")) == [.speak("Checking the tests."), .watch])
    #expect(call.handle(.spoke) == [.cancelListening])
    #expect(call.stage == .working)
    // Said to the end with the floor going to the user: the microphone goes on listening.
    #expect(call.handle(.turnEnded("Done.")) == [.speak("Done."), .watch])
    #expect(call.handle(.spoke) == [.listen])
}

@Test func talkingOverTheAgentAtWorkIsHeardAndNotTalkedOver() {
    var call = CallFlow(hearsInterruptions: true)
    _ = call.start()
    _ = call.handle(.heard)
    _ = call.handle(.saying("Checking the tests."))
    #expect(call.handle(.interrupted) == [.stopSpeaking, .listen])
    // The reply goes on arriving while the user talks: it stays on screen.
    #expect(call.handle(.saying("They pass.")) == [])
    #expect(call.stage == .listening)
    #expect(call.handle(.heard) == [.submit])
    #expect(call.stage == .working)
    #expect(call.handle(.saying("Now the build.")) == [.speak("Now the build."), .watch])
}

@Test func interruptionOnlyCountsWhileSpeaking() {
    var call = CallFlow(hearsInterruptions: true)
    _ = call.start()
    #expect(call.handle(.interrupted) == [])
    _ = call.handle(.heard)
    #expect(call.handle(.interrupted) == [])
    #expect(call.stage == .working)
}

@Test func ownVoiceComingBackIsNotAnInterruption() {
    let said = "All 12 tests pass. The rest is in Perch."
    #expect(SpokenText.isEcho("tests pass", of: said))
    #expect(SpokenText.isEcho("The rest is in perch", of: said))
    #expect(SpokenText.isEcho("", of: said))
    #expect(!SpokenText.isEcho("wait stop", of: said))
    #expect(!SpokenText.isEcho("tests pass but hold on", of: said))
}

@Test func failureAlreadySaidAsTheReplyIsNotSaidTwice() {
    let error = "API Error: the request was refused by the server."
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.textDelta(error))
    turn.apply(.failed(message: error))
    var stream = SpokenStream()
    #expect(stream.feed(error) == nil)
    #expect(stream.ending(of: turn) == "API Error: the request was refused by the server. That failed.")

    // A failure that wasn't said is still given its reason.
    var other = AgentTurn(id: "t", prompt: "p")
    other.apply(.textDelta("Trying. "))
    other.apply(.failed(message: "Not logged in"))
    var trying = SpokenStream()
    _ = trying.feed("Trying. Next")
    #expect(trying.ending(of: other) == "Next. That failed. Not logged in.")
}

// MARK: - The narrator

@Test func narrationSaysAStepOnlyAfterAQuietSpell() {
    var narration = CallNarration()
    let start = Date(timeIntervalSince1970: 1000)
    let read = AgentStep(id: "1", title: "Reading CallFlow.swift", kind: .read)
    // Before a turn, and right after it began, nothing.
    #expect(narration.stepBegan(read, at: start) == nil)
    narration.turnBegan(at: start)
    #expect(narration.stepBegan(read, at: start + 1) == nil)
    #expect(narration.stepBegan(read, at: start + 5) == "Reading CallFlow.swift.")
    // That counts as something said.
    #expect(narration.stepBegan(read, at: start + 6) == nil)
    // So does the agent's own remark.
    narration.said(at: start + 12)
    #expect(narration.stepBegan(read, at: start + 14) == nil)
    narration.turnEnded()
    #expect(narration.stepBegan(read, at: start + 60) == nil)
}

@Test func narrationNeverReadsOutACommandLineOrAPath() {
    func line(_ title: String, _ kind: AgentStep.Kind) -> String? { CallNarration.line(for: AgentStep(id: "1", title: title, kind: kind)) }
    #expect(line("Running swift test", .command) == "Running swift test.")
    #expect(line("Running cd /Users/me; if [ ! -d x ]; then ls; fi", .command) == "Running a command.")
    #expect(line("Reading Sources/NotchyCore/Chat/CallFlow.swift", .read) == "Reading files.")
    #expect(line("Editing a file with a very long name that goes on and on and on.swift", .edit) == "Making an edit.")
    #expect(line("mcp__thing__do", .other) == "mcp__thing__do.")
    #expect(line("Using a/b", .other) == nil)
}

@Test func narrationRemindsLessAndLessOften() {
    var narration = CallNarration()
    let start = Date(timeIntervalSince1970: 1000)
    #expect(narration.tick(at: start + 100) == nil) // No turn.
    narration.turnBegan(at: start)
    #expect(narration.tick(at: start + 11) == nil)
    #expect(narration.tick(at: start + 12) == "Still working on it.")
    #expect(narration.tick(at: start + 30) == nil)
    #expect(narration.tick(at: start + 37) == "Still going.")
    #expect(narration.tick(at: start + 80) == nil)
    #expect(narration.tick(at: start + 82) != nil)
    // Anything said starts it over.
    narration.said(at: start + 90)
    #expect(narration.tick(at: start + 101) == nil)
    #expect(narration.tick(at: start + 102) == "Still working on it.")
    #expect(narration.acknowledgement() != narration.acknowledgement())
}

@Test func statusIsToldFromTheStepsWhenNoModelAnswers() {
    var turn = AgentTurn(id: "t", prompt: "p")
    #expect(CallNarration.status(of: turn) == "Just started. Thinking.")
    turn.apply(.stepStarted(id: "1", title: "Reading a.swift", kind: .read))
    turn.apply(.stepFinished(id: "1", failed: false))
    turn.apply(.stepStarted(id: "2", title: "Running swift test", kind: .command))
    #expect(CallNarration.status(of: turn) == "One step done so far. Right now: Running swift test.")
}

@Test func interjectionIsReadFromTheModelAndGuessedWithoutIt() {
    #expect(NarratorPrompts.interjection(from: "STOP") == .stop)
    #expect(NarratorPrompts.interjection(from: "status\nI've read **three** files and I'm running the tests.")
        == .status("I've read three files and I'm running the tests."))
    #expect(NarratorPrompts.interjection(from: "STATUS") == .status(nil))
    #expect(NarratorPrompts.interjection(from: "HOLD\nignored") == .hold)
    #expect(NarratorPrompts.interjection(from: "I think they want to stop") == .hold)
    #expect(NarratorPrompts.interjection(from: "") == .hold)

    #expect(Interjection.guess("no, stop") == .stop)
    #expect(Interjection.guess("Where are you at?") == .status(nil))
    #expect(Interjection.guess("also update the README") == .hold)
    // A longer sentence with the word in it is for the agent.
    #expect(Interjection.guess("and make the stop button red when it is pressed") == .hold)
}

@Test func endingSaysWhetherMoreWasWrittenThanSaid() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.textDelta("Fixed it.\n```\ncode\n```\n"))
    turn.apply(.finished(result: nil))
    var stream = SpokenStream()
    #expect(stream.feed("Fixed it.\n```\ncode\n```\n") == "Fixed it.")
    let ending = stream.end(of: turn)
    #expect(ending == SpokenStream.Ending(last: nil, closing: SpokenText.more, leftUnsaid: true))
    #expect(stream.saidAloud == "Fixed it.")

    var plain = AgentTurn(id: "t", prompt: "p")
    plain.apply(.textDelta("All done. Tests pass."))
    plain.apply(.finished(result: nil))
    var other = SpokenStream()
    _ = other.feed("All done. Tests pass.")
    #expect(other.end(of: plain) == SpokenStream.Ending(last: "Tests pass.", closing: nil, leftUnsaid: false))

    // A reply that came whole and is too long to say in full.
    var whole = AgentTurn(id: "t", prompt: "p")
    whole.apply(.finished(result: (1...30).map { "Sentence number \($0) is here." }.joined(separator: " ")))
    var silent = SpokenStream()
    #expect(silent.end(of: whole).leftUnsaid)
    #expect(NarratorPrompts.spoken("**Two** tables are on screen.\n```\nx\n```") == "Two tables are on screen.")
}

@Test func callVoicesAreNamedAndOnlyEnglishOnesAreListed() throws {
    #expect(CallVoice(id: "af_heart").name == "Heart, American woman")
    #expect(CallVoice(id: "bm_george").name == "George, British man")
    #expect(CallVoice(id: "bm_george").sample == "Hi, I'm George. This is how I sound on a call.")
    #expect(!CallVoice(id: "zf_001").isEnglish)
    #expect(!CallVoice(id: "vocab").isEnglish)

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch-voices-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("voices"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for file in ["af_heart.bin", "am_adam.bin", "zf_001.bin", "vocab.json", "voices/bf_emma.json", "voices/am_adam.json"] {
        try Data().write(to: folder.appendingPathComponent(file))
    }
    let voices = CallVoice.installed(in: folder)
    #expect(voices.map(\.id) == ["af_heart", "am_adam", "bf_emma"])
    #expect(CallVoice.chosen("bf_emma", from: voices).id == "bf_emma")
    // One that was chosen and then removed, or never set.
    #expect(CallVoice.chosen("am_onyx", from: voices) == .standard)
    #expect(CallVoice.chosen(nil, from: []) == .standard)
}
