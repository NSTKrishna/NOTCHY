import AVFoundation
import Foundation
import NotchyCore
import Observation

/// Perch's voice: reads text aloud, on this Mac. Several things said in a row are spoken one
/// after another.
///
/// A `SpeechVoice` makes the speech into sound, and it is played here through the engine the
/// microphone uses (`CallAudio`), not by the system directly: only then can a call take it out of
/// what the microphone hears. If the engine won't play it, the system speaks it as before.
@MainActor
@Observable
final class SpeechOutput {
    private(set) var isSpeaking = false
    /// Whether what is being said goes through the engine, where its echo can be cancelled.
    var playsThroughEngine: Bool { throughEngine }

    /// A voice being tried out in the settings: still being made, or being heard.
    enum Sampling: Equatable { case making, playing }
    private(set) var sampling: Sampling?

    private struct Item {
        let id: Int
        let text: String
        /// Set for a sample: the voice to say it in, whichever one is chosen.
        var voice: CallVoice?
        let done: () -> Void
    }

    @ObservationIgnored private let audio: CallAudio
    @ObservationIgnored private let voice: SpeechVoice
    /// Speaks by itself, without the engine, when the engine can't be used.
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let relay = Relay()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var attached = false
    /// The format the player is connected with: that of the voice in use.
    @ObservationIgnored private var playing: AVAudioFormat?
    @ObservationIgnored private var converter: AVAudioConverter?
    @ObservationIgnored private var throughEngine = true

    /// Still to be made into sound, the one being made, and those whose sound hasn't all been heard.
    @ObservationIgnored private var waiting: [Item] = []
    @ObservationIgnored private var current: Item?
    @ObservationIgnored private var unheard: [Int: Item] = [:]
    @ObservationIgnored private var nextID = 0
    /// Goes up with every `stop()`, so sound and callbacks from before it are dropped.
    @ObservationIgnored private var generation = 0
    /// Utterances handed to the system to speak itself, when the engine can't be used.
    /// Each is kept with its utterance, so that address isn't given to another while it is listed.
    @ObservationIgnored private var direct: [ObjectIdentifier: (utterance: AVSpeechUtterance, item: Item)] = [:]

    /// Development aid: `NOTCHY_SPEECH_VOLUME=0` speaks without a sound, to test a call quietly.
    @ObservationIgnored private let volume = ProcessInfo.processInfo.environment["NOTCHY_SPEECH_VOLUME"].flatMap(Float.init)
        .map { max(0, min(1, $0)) }

    init(audio: CallAudio = .shared, voice: SpeechVoice? = nil) {
        self.audio = audio
        // Development aid: `NOTCHY_VOICE=system` keeps to the system's voice.
        let systemOnly = ProcessInfo.processInfo.environment["NOTCHY_VOICE"] == "system"
        self.voice = voice ?? (systemOnly ? SystemVoice() : KokoroVoice())
        synthesizer.delegate = relay
        relay.onEnd = { [weak self] id, finished in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.systemEnded(id, finished: finished) } }
        }
    }

    /// Says `text`. `done` is called once it has been said to the end, and not at all if it is cut off by `stop()`.
    func speak(_ text: String, then done: @escaping () -> Void) {
        nextID += 1
        let item = Item(id: nextID, text: text, done: done)
        isSpeaking = true
        guard throughEngine else { return speakDirectly(item) }
        waiting.append(item)
        if current == nil { makeNext() }
    }

    /// Call before the first thing to say, when there is time: see `SpeechVoice.warmUp()`.
    /// Says a voice's sample in that voice, in place of whatever was being said. Not for use
    /// during a call, which owns what is spoken.
    func sample(_ voice: CallVoice) {
        stop()
        guard throughEngine else { return }
        nextID += 1
        let id = nextID
        isSpeaking = true
        sampling = .making
        waiting.append(Item(id: id, text: voice.sample, voice: voice, done: {}))
        makeNext()
    }

    func warmUp() {
        if throughEngine, !isSpeaking { voice.warmUp() }
    }

    /// Stops at once and forgets what was still to be said.
    func stop() {
        generation += 1
        waiting.removeAll()
        current = nil
        unheard.removeAll()
        direct.removeAll()
        isSpeaking = false
        sampling = nil
        if attached { player.stop() }
        voice.stopMaking()
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        audio.playing = false
    }

    // MARK: - Through the engine

    private func makeNext() {
        guard current == nil, !waiting.isEmpty else { return }
        let item = waiting.removeFirst()
        current = item
        unheard[item.id] = item
        let generation = generation, id = item.id
        let sound: (AVAudioPCMBuffer) -> Void = { [weak self] sound in self?.made(sound, for: id, generation: generation) }
        let end = { [weak self] in
            guard let self, generation == self.generation else { return }
            self.madeAll(of: id)
        }
        if let sampled = item.voice {
            voice.sample(sampled, text: item.text, sound: sound, end: end)
        } else {
            voice.make(item.text, sound: sound, end: end)
        }
    }

    private func made(_ sound: AVAudioPCMBuffer, for id: Int, generation: Int) {
        guard generation == self.generation, current?.id == id else { return }
        if sampling != nil { sampling = .playing }
        do {
            try schedule(sound)
        } catch {
            FileHandle.standardError.write(Data("speech: the engine wouldn't play (\(error)); the system speaks instead\n".utf8))
            speakTheRestDirectly()
        }
    }

    private func schedule(_ sound: AVAudioPCMBuffer) throws {
        // The engine mixes plain floating-point sound; some voices come as integers.
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sound.format.sampleRate,
                                         channels: sound.format.channelCount) else { throw SpeechError.format }
        if !attached {
            audio.engine.attach(player)
            attached = true
        }
        if playing != format {
            audio.engine.connect(player, to: audio.engine.mainMixerNode, format: format)
            playing = format
            converter = nil
        }
        var ready = sound
        if sound.format != format {
            if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: format) }
            guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: sound.frameLength) else {
                throw SpeechError.format
            }
            try converter.convert(to: converted, from: sound)
            ready = converted
        }
        audio.playing = true
        try audio.run()
        if let volume { player.volume = volume }
        player.scheduleBuffer(ready)
        player.play()
    }

    /// All of an utterance's sound has been made. It has been said once the player reaches this point.
    private func madeAll(of id: Int) {
        guard current?.id == id else { return }
        current = nil
        let generation = generation
        if attached, audio.engine.isRunning, let format = playing, let mark = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1) {
            mark.frameLength = 1 // One silent frame, to be told when everything before it has been heard.
            player.scheduleBuffer(mark, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.heard(id, generation: generation) } }
            }
        } else {
            heard(id, generation: generation) // Nothing was played (an utterance with no sound).
        }
        makeNext()
    }

    private func heard(_ id: Int, generation: Int) {
        guard generation == self.generation, let item = unheard.removeValue(forKey: id) else { return }
        settle()
        item.done()
    }

    private func settle() {
        guard unheard.isEmpty, direct.isEmpty, current == nil, waiting.isEmpty else { return }
        isSpeaking = false
        sampling = nil
        // Stopped before the engine may stop under it: a player left "playing" across that
        // doesn't play what is scheduled next, and nothing would be said again.
        if attached { player.stop() }
        audio.playing = false
    }

    // MARK: - By the system itself

    /// The engine wouldn't play: from here on the system speaks, starting with what is unsaid.
    private func speakTheRestDirectly() {
        throughEngine = false
        let rest = unheard.values.sorted { $0.id < $1.id } + waiting
        generation += 1
        waiting.removeAll()
        current = nil
        unheard.removeAll()
        if attached { player.stop() }
        voice.stopMaking()
        audio.playing = false
        rest.forEach(speakDirectly)
    }

    private func speakDirectly(_ item: Item) {
        let utterance = AVSpeechUtterance(string: item.text)
        utterance.voice = SystemVoice.best
        if let volume { utterance.volume = volume }
        direct[ObjectIdentifier(utterance)] = (utterance, item)
        synthesizer.speak(utterance)
    }

    private func systemEnded(_ utterance: ObjectIdentifier, finished: Bool) {
        guard let item = direct.removeValue(forKey: utterance)?.item else { return }
        settle()
        if finished { item.done() }
    }

    private enum SpeechError: Error { case format }

    /// The synthesizer reports on a thread of its own, so its delegate belongs to no actor.
    private final class Relay: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        var onEnd: (@Sendable (ObjectIdentifier, _ finished: Bool) -> Void)?

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            onEnd?(ObjectIdentifier(utterance), true)
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            onEnd?(ObjectIdentifier(utterance), false)
        }
    }
}
