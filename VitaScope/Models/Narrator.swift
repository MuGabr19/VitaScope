import AVFoundation
import Foundation

/// Reads a sequence of passages aloud (offline iOS voices) and reports which one is playing,
/// so the 3D scene and the story card can follow along.
@MainActor
final class Narrator: NSObject, ObservableObject {
    @Published private(set) var isPlaying = false
    /// Index of the passage being spoken (−1 = idle).
    @Published private(set) var step = -1

    var onStep: ((Int) -> Void)?
    var onFinish: (() -> Void)?

    private let synth = AVSpeechSynthesizer()
    private var queue: [(step: Int, text: String)] = []
    private var language = AppLanguage.en

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Speaks `passages` starting at `start`.
    func play(_ passages: [String], from start: Int = 0, language: AppLanguage) {
        stop()
        self.language = language
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        queue = passages.enumerated().filter { $0.offset >= start }.map { ($0.offset, $0.element) }
        isPlaying = true
        speakNext()
    }

    func stop() {
        queue.removeAll()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        if isPlaying {
            isPlaying = false
            step = -1
            onFinish?()
        }
    }

    private func speakNext() {
        guard !queue.isEmpty else {
            isPlaying = false
            step = -1
            onFinish?()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        let item = queue.removeFirst()
        step = item.step
        onStep?(item.step)
        let utterance = AVSpeechUtterance(string: item.text)
        utterance.voice = Self.voice(for: language)
        utterance.rate = language == .ar ? 0.45 : 0.47
        utterance.postUtteranceDelay = 0.7
        synth.speak(utterance)
    }

    /// Best installed voice: Egyptian Arabic if present, then any Arabic; enhanced quality first.
    private static func voice(for language: AppLanguage) -> AVSpeechSynthesisVoice? {
        let prefixes = language == .ar ? ["ar-EG", "ar-SA", "ar"] : ["en-US", "en-GB", "en"]
        let voices = AVSpeechSynthesisVoice.speechVoices()
        for prefix in prefixes {
            let matches = voices.filter { $0.language.hasPrefix(prefix) }
            if let best = matches.max(by: { $0.quality.rawValue < $1.quality.rawValue }) { return best }
        }
        return AVSpeechSynthesisVoice(language: language.speechCode)
    }

    fileprivate func utteranceFinished() {
        guard isPlaying else { return }
        speakNext()
    }
}

extension Narrator: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceFinished() }
    }
}
