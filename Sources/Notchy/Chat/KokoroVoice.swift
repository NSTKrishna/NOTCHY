import AVFoundation
import FluidAudio

/// A neural voice: Kokoro, run on this Mac through Core ML (FluidAudio). It sounds like a person
/// talking where the system's compact voice sounds like a machine reading.
///
/// Its model files (about 140 MB) are not part of Perch and Perch never fetches them:
/// `scripts/get-voice.sh` does, when the user runs it. Until they are there and loaded, and
/// whenever Kokoro fails, the system voice speaks instead.
@MainActor
final class KokoroVoice: SpeechVoice {
    private enum State { case idle, loading, ready(KokoroAneManager), unavailable }

    private let system = SystemVoice()
    private var state = State.idle
    /// Goes up with each text and each stop, so sound made for an earlier one is dropped.
    private var run = 0
    private var work: Task<Void, Never>?
    /// Development aid: with `NOTCHY_CALL=dry`, how long loading and each sentence took goes to standard error.
    private static let timed = ProcessInfo.processInfo.environment["NOTCHY_CALL"] == "dry"

    private static func note(_ text: String) {
        if timed { FileHandle.standardError.write(Data("speech: \(text)\n".utf8)) }
    }

    /// Where `get-voice.sh` puts the model, which is where FluidAudio looks.
    static let modelFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".cache/fluidaudio/Models/kokoro-82m-coreml/ANE")
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: modelFolder.appendingPathComponent("KokoroVocoder.mlmodelc").path)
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
        Task { [weak self] in
            do {
                let manager = KokoroAneManager()
                try await manager.initialize()
                // The first thing said would otherwise wait for each stage to be set up.
                _ = try? await manager.synthesizeDetailed(text: "Ready.")
                self?.state = .ready(manager)
                Self.note(String(format: "Kokoro ready after %.1f s", Date().timeIntervalSince(started)))
            } catch {
                FileHandle.standardError.write(Data("speech: Kokoro isn't available (\(error)); the system voice speaks\n".utf8))
                self?.state = .unavailable
            }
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
        work = Task { [weak self] in
            let made = try? await manager.synthesizeDetailed(text: text)
            if let made {
                Self.note(String(format: "Kokoro made %.1f s of sound in %.2f s", Double(made.samples.count) / Double(made.sampleRate),
                                 Date().timeIntervalSince(started)))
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
