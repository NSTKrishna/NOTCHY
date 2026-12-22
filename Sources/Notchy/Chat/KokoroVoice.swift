import AVFoundation
import FluidAudio
import NotchyCore

/// A neural voice: Kokoro, run on this Mac through Core ML (FluidAudio). It sounds like a person
/// talking where the system's compact voice sounds like a machine reading.
///
/// Its model files (about 140 MB) are not part of Perch and Perch never fetches them:
/// `scripts/get-voice.sh` does, when the user runs it. It comes with one voice; the script's
/// `--voices` fetches the others, and the user picks one in the settings. Until they are there and loaded, and
/// whenever Kokoro fails, the system voice speaks instead.
@MainActor
final class KokoroVoice: SpeechVoice {
    private enum State { case idle, loading, ready(KokoroAneManager), unavailable }

    private let system = SystemVoice()
    private var state = State.idle
    /// The load under way or done, for what has to wait for it.
    private var loading: Task<KokoroAneManager?, Never>?
    /// Goes up with each text and each stop, so sound made for an earlier one is dropped.
    private var run = 0
    private var work: Task<Void, Never>?
    /// Development aid: with `NOTCHY_CALL=dry`, how long loading and each sentence took goes to standard error.
    private static let timed = ProcessInfo.processInfo.environment["NOTCHY_CALL"] == "dry"

    private static func note(_ text: String) {
        if timed { FileHandle.standardError.write(Data("speech: \(text)\n".utf8)) }
    }

    /// Where `get-voice.sh` puts the model, which is where FluidAudio looks.
    nonisolated static let modelFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cache/fluidaudio/Models/kokoro-82m-coreml/ANE")
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: modelFolder.appendingPathComponent("KokoroVocoder.mlmodelc").path)
    }

    /// The voices there are to choose from: none without the model.
    static var voices: [CallVoice] { isInstalled ? CallVoice.installed(in: modelFolder) : [] }
    /// The one the user chose in the settings, read for each thing said so a change is heard at once.
    private static var chosen: CallVoice {
        CallVoice.chosen(UserDefaults.standard.string(forKey: "callVoice"), from: voices)
    }

    /// Makes a fetched voice usable: the script leaves `voices/<voice>.json`, the model reads
    /// `<voice>.bin`, and converting one into the other needs no network. The JSON is five
    /// times the size, so it goes once the voice is written. False if the voice can't be used.
    private nonisolated static func prepare(_ voice: CallVoice) -> Bool {
        let files = FileManager.default
        let ready = modelFolder.appendingPathComponent("\(voice.id).bin")
        if files.fileExists(atPath: ready.path) { return true }
        let fetched = modelFolder.appendingPathComponent("voices/\(voice.id).json")
        guard let json = try? Data(contentsOf: fetched), let pack = try? KokoroAneVoicePack.load(fromJSON: json),
              (try? pack.binaryData.write(to: ready, options: .atomic)) != nil else { return false }
        try? files.removeItem(at: fetched)
        return true
    }

    init() {
        // Perch makes no network requests: a missing model is an error, never a download.
        ModelHub.offlineMode = true
    }

    func warmUp() {
        system.warmUp()
        guard case .idle = state else { return }
        guard Self.isInstalled else {
            state = .unavailable
            return
        }
        state = .loading
        let started = Date()
        let voices = Self.voices
        Task.detached(priority: .utility) { voices.forEach { _ = Self.prepare($0) } }
        loading = Task { [weak self] in
            do {
                let manager = KokoroAneManager()
                try await manager.initialize()
                // The first thing said would otherwise wait for each stage to be set up.
                _ = try? await manager.synthesizeDetailed(text: "Ready.")
                self?.state = .ready(manager)
                Self.note(String(format: "Kokoro ready after %.1f s", Date().timeIntervalSince(started)))
                return manager
            } catch {
                FileHandle.standardError.write(Data("speech: Kokoro isn't available (\(error)); the system voice speaks\n".utf8))
                self?.state = .unavailable
                return nil
            }
        }
    }

    /// Unlike `make`, this waits for the model to load and keeps to the voice asked for: a
    /// sample in the system's voice, or in another, would tell the user nothing.
    func sample(_ voice: CallVoice, text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void) {
        run += 1
        warmUp()
        let run = run, loading = loading
        let started = Date()
        work = Task { [weak self] in
            var made: KokoroAneSynthesisResult?
            if let manager = await loading?.value, await Task.detached(operation: { Self.prepare(voice) }).value {
                made = try? await manager.synthesizeDetailed(text: text, voice: voice.id)
            }
            guard let self, self.run == run, !Task.isCancelled else { return }
            Self.note(String(format: "Kokoro (%@) sample %@ after %.2f s", voice.id, made == nil ? "failed" : "made",
                             Date().timeIntervalSince(started)))
            if let made, let buffer = Self.buffer(made.samples, rate: Double(made.sampleRate)) { sound(buffer) }
            end()
        }
    }

    func make(_ text: String, sound: @escaping (AVAudioPCMBuffer) -> Void, end: @escaping () -> Void) {
        run += 1
        guard case let .ready(manager) = state else {
            warmUp()
            return system.make(text, sound: sound, end: end)
        }
        let run = run
        let started = Date()
        let chosen = Self.chosen
        work = Task { [weak self] in
            // A voice fetched while Perch was running may still be waiting to be converted.
            let usable = await Task.detached { Self.prepare(chosen) }.value
            let made = try? await manager.synthesizeDetailed(text: text, voice: usable ? chosen.id : CallVoice.standard.id)
            if let made {
                Self.note(String(format: "Kokoro (%@) made %.1f s of sound in %.2f s", chosen.id,
                                 Double(made.samples.count) / Double(made.sampleRate), Date().timeIntervalSince(started)))
            }
            guard let self, self.run == run, !Task.isCancelled else { return }
            if let made, let buffer = Self.buffer(made.samples, rate: Double(made.sampleRate)) {
                sound(buffer)
                end()
            } else {
                self.system.make(text, sound: sound, end: end) // Not said at all would be worse.
            }
        }
    }

    func stopMaking() {
        run += 1
        work?.cancel()
        work = nil
        system.stopMaking()
    }

    private static func buffer(_ samples: [Float], rate: Double) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}
