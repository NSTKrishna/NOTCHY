import AVFoundation

/// The one audio engine the microphone and Perch's voice share. They share it so that, in a call,
/// the system can take Perch's own voice out of what the microphone hears (echo cancellation needs
/// to know what is being played), which is what lets the user interrupt by talking.
@MainActor
final class CallAudio {
    static let shared = CallAudio()

    let engine = AVAudioEngine()
    /// Whether what is played through the engine is taken out of what the microphone hears.
    private(set) var cancelsEcho = false
    /// The engine runs while either is on, and stops with the last of them.
    var micOn = false { didSet { settle() } }
    var playing = false { didSet { settle() } }

    func run() throws {
        guard !engine.isRunning else { return }
        engine.prepare()
        try engine.start()
    }

    private func settle() {
        if !micOn, !playing, engine.isRunning { engine.stop() }
    }

    /// Turns echo cancellation on or off. It can only change while the engine is still, so this
    /// is refused while something is heard or played. Call it only once the microphone is allowed.
    @discardableResult
    func setEchoCancelling(_ on: Bool) -> Bool {
        guard on != cancelsEcho else { return true }
        guard !micOn, !playing else { return false }
        engine.stop()
        let input = engine.inputNode
        // No microphone at all: there is nothing to process.
        guard input.inputFormat(forBus: 0).sampleRate > 0 else { return false }
        do {
            try input.setVoiceProcessingEnabled(on)
        } catch {
            return false
        }
        if on {
            // Voice processing turns other apps' sound down; keep that as slight as it allows.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        cancelsEcho = on
        return true
    }
}
