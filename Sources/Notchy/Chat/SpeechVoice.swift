import AVFoundation
import NotchyCore

/// Something that turns text into the sound of a voice, on this Mac. `SpeechOutput` plays what it
/// makes, so another voice (a neural one, say) only has to make sound; playing it, queueing it
/// and taking it out of what the microphone hears stay the same.
@MainActor
protocol SpeechVoice: AnyObject {
    /// Makes `text` into sound, a piece at a time: `sound` for each piece as it is ready, then
    /// `end` once. Neither is called after `stopMaking()`. One text at a time.
    func make(_ text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void)
    func stopMaking()
    /// Gets ready ahead of the first thing to say, so that doesn't wait for the voice to load.
    func warmUp()
    /// Makes `text` in one particular voice, for the user to hear it before choosing it: never
    /// in another voice, so with nothing to hear it ends without a sound.
    func sample(_ voice: CallVoice, text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void)
}

extension SpeechVoice {
    /// A voice with only one way to sound.
    func sample(_ voice: CallVoice, text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void) {
        make(text, sound: sound, end: end)
    }
}

/// The system's speech (`AVSpeechSynthesizer`), made into sound without being played.
@MainActor
final class SystemVoice: SpeechVoice {
    private let synthesizer = AVSpeechSynthesizer()
    private let relay = Relay()
    /// The text being made, by a number that goes up with each one and with every stop.
    private var run = 0
    private var making: (run: Int, utterance: AVSpeechUtterance, sound: (AVAudioPCMBuffer) -> Void, end: () -> Void)?
    private var warmed = false

    init() {
        synthesizer.delegate = relay
        relay.onEnd = { [weak self] utterance in
            nonisolated(unsafe) let utterance = utterance
            DispatchQueue.main.async {
                // The one before may report only now: it mustn't end the one being made. The
                // utterances themselves are compared, and kept until then: one that has gone
                // can leave its address to the next, so an identifier would match the wrong one.
                MainActor.assumeIsolated { if self?.making?.utterance === utterance { self?.finishMaking() } }
            }
        }
    }

    func make(_ text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void) {
        run += 1
        warmed = true
        let run = run
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.best
        making = (run, utterance, sound, end)
        // Called on a thread of the synthesizer's own, hence `@Sendable`; the main queue keeps the order.
        synthesizer.write(utterance) { @Sendable [weak self] buffer in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.made(buffer, run: run) } }
        }
    }

    func stopMaking() {
        run += 1
        making = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    /// The first thing the system says waits about a second for the voice to load; saying nothing
    /// first takes that wait out of the call.
    func warmUp() {
        guard !warmed, making == nil else { return }
        warmed = true
        synthesizer.write(AVSpeechUtterance(string: " ")) { @Sendable _ in }
    }

    private func made(_ buffer: AVAudioBuffer, run: Int) {
        guard let making, making.run == run else { return }
        if let sound = buffer as? AVAudioPCMBuffer, sound.frameLength > 0 {
            making.sound(sound)
        } else {
            finishMaking() // An empty buffer ends the utterance.
        }
    }

    /// Reached from the empty buffer or from the synthesizer saying it has finished, whichever is first.
    private func finishMaking() {
        guard let making else { return }
        self.making = nil
        making.end()
    }

    /// The best voice that can be used, for the Mac's language: a premium or enhanced one if the
    /// user has downloaded it (System Settings → Accessibility → Spoken Content → System Voice →
    /// Manage Voices), in any accent of the language, else the standard one. The system also lists
    /// voices no app may speak with (Siri's); those can't be looked up by their own identifier.
    static let best: AVSpeechSynthesisVoice? = {
        let locale = AVSpeechSynthesisVoice.currentLanguageCode()
        let language = locale.split(separator: "-").first.map(String.init) ?? locale
        let usable = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix(language) && AVSpeechSynthesisVoice(identifier: $0.identifier) != nil
        }
        let ranked = usable.max {
            ($0.quality.rawValue, $0.language == locale ? 1 : 0) < ($1.quality.rawValue, $1.language == locale ? 1 : 0)
        }
        return ranked ?? AVSpeechSynthesisVoice(language: locale)
    }()

    /// The synthesizer reports on a thread of its own, so its delegate belongs to no actor.
    private final class Relay: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var onEnd: (@Sendable (AVSpeechUtterance) -> Void)?

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            nonisolated(unsafe) let utterance = utterance
            onEnd?(utterance)
        }
    }
}
