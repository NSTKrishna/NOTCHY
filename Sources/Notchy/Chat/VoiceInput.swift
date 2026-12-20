import AVFoundation
import Foundation
import Observation
import Speech

/// Talking to the agent: Perch's own voice input, not the system's dictation. Press the mic, speak,
/// and the words stream into the message as you go; a pause of a couple of seconds ends it.
///
/// Speech is recognised on this Mac (Apple's on-device recogniser) wherever the Mac supports it;
/// nothing is recorded or kept. Microphone and speech-recognition permission are asked for the
/// first time the mic is pressed.
@MainActor
@Observable
final class VoiceInput {
    enum State: Equatable {
        case idle
        case starting
        case listening
        /// Why it can't listen ("Perch needs microphone access…"), shown in place of the input.
        case unavailable(String)
    }

    private(set) var state: State = .idle
    /// The words heard so far in this go.
    private(set) var transcript = ""
    /// How loud it is right now, 0…1, for the level bars.
    private(set) var level: Float = 0

    var isListening: Bool { state == .listening || state == .starting }

    /// Receives the transcript as it grows, and once more when listening ends.
    @ObservationIgnored var onTranscript: ((String) -> Void)?
    /// Called once when listening ends: with what was heard, and whether it was cancelled.
    @ObservationIgnored var onFinish: ((_ transcript: String, _ cancelled: Bool) -> Void)?
    @ObservationIgnored private var cancelled = false

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var lastHeard = Date.distantPast

    /// After speech, this long without a new word ends listening.
    private static let pause: TimeInterval = 2.2

    func toggle() {
        isListening ? stop() : start()
    }

    func start() {
        guard !isListening else { return }
        transcript = ""
        cancelled = false
        state = .starting
        Task { @MainActor in
            let permitted = await Self.permitted()
            guard state == .starting else { return } // Cancelled while macOS was asking.
            guard permitted else {
                state = .unavailable("Perch needs microphone and speech recognition access. Turn them on in System Settings → Privacy & Security.")
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: .current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
                  recognizer.isAvailable else {
                state = .unavailable("Speech recognition isn't available right now.")
                return
            }
            do {
                try begin(with: recognizer)
                state = .listening
            } catch {
                finish()
                state = .unavailable("Couldn't start the microphone: \(error.localizedDescription)")
            }
        }
    }

    /// Stops listening and keeps what was heard.
    func stop() {
        guard isListening else { return }
        request?.endAudio()
        finish()
    }

    /// Stops listening without acting on it (what was heard stays in the message).
    func cancel() {
        guard isListening else { return }
        cancelled = true
        request?.endAudio()
        finish()
    }

    /// Clears a message about missing permission.
    func dismissProblem() {
        if case .unavailable = state { state = .idle }
    }

    // MARK: - Listening

    private func begin(with recognizer: SFSpeechRecognizer) throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // No microphone at all (a Mac mini, say): tapping it would raise an exception.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.noMicrophone }
        nonisolated(unsafe) let feed = request
        input.removeTap(onBus: 0)
        // Called on the audio thread, hence `@Sendable`: see `permitted()`.
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable [weak self] buffer, _ in
            feed.append(buffer)
            let level = Self.level(of: buffer)
            Task { @MainActor [weak self] in self?.level = level }
        }
        engine.prepare()
        try engine.start()

        lastHeard = .now
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                if let text, text != self.transcript {
                    self.transcript = text
                    self.lastHeard = .now
                    self.onTranscript?(text)
                }
                if isFinal || failed { self.finish() }
            }
        }

        // Ends on its own once you stop talking (or if nothing is said at all for a while).
        silence = Task { @MainActor [weak self] in
            while let self, self.isListening {
                try? await Task.sleep(for: .milliseconds(300))
                let quiet = Date.now.timeIntervalSince(self.lastHeard)
                if (!self.transcript.isEmpty && quiet > Self.pause) || quiet > 8 {
                    self.stop()
                }
            }
        }
    }

    private func finish() {
        silence?.cancel()
        silence = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task?.finish()
        task = nil
        request = nil
        level = 0
        let wasListening = isListening
        if !transcript.isEmpty { onTranscript?(transcript) }
        if isListening { state = .idle }
        if wasListening {
            let finished = onFinish
            onFinish = nil
            finished?(transcript, cancelled)
        }
    }

    // MARK: - Helpers

    /// The system answers on a queue of its own, so nothing here may belong to the main actor: a
    /// closure that did would stop the app the moment it was called.
    nonisolated private static func permitted() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Loudness of a buffer, 0…1, from its RMS on a decibel scale.
    nonisolated private static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += samples[index] * samples[index] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return max(0, min(1, (decibels + 50) / 40))
    }
}

private enum VoiceError: LocalizedError {
    case noMicrophone

    var errorDescription: String? { "no microphone was found." }
}
