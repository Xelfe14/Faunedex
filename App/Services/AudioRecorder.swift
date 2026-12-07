import AVFoundation
import Observation

/// Records the cook's voice for a dictated recipe: AAC in an .m4a file, mono,
/// 16 kHz. Gemini takes speech at that rate without loss, and five minutes of
/// it stays near 1 MB, far under the request limit.
@MainActor
@Observable
final class AudioRecorder {
    private(set) var isRecording = false
    /// The voice's loudness, 0 to 1, for the ring around the button.
    private(set) var level: Double = 0
    private(set) var elapsed: TimeInterval = 0
    /// The recording stopped on its own at `maxDuration`.
    private(set) var reachedLimit = false

    private var recorder: AVAudioRecorder?
    private var meterTask: Task<Void, Never>?

    /// Long enough for any recipe told in one go.
    static let maxDuration: TimeInterval = 300
    static let mimeType = "audio/m4a"

    enum RecorderError: LocalizedError {
        case denied
        case failed

        var errorDescription: String? {
            switch self {
            case .denied: return "Micro refusé : Réglages › Flaunedex › Micro."
            case .failed: return "Le micro n'a pas pu démarrer."
            }
        }
    }

    func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dictee-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record(forDuration: Self.maxDuration) else { throw RecorderError.failed }
        self.recorder = recorder
        isRecording = true
        reachedLimit = false
        elapsed = 0
        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    private func sample() {
        guard let recorder, isRecording else { return }
        guard recorder.isRecording else {
            // `record(forDuration:)` ran out.
            isRecording = false
            level = 0
            reachedLimit = true
            return
        }
        recorder.updateMeters()
        let decibels = Double(recorder.averagePower(forChannel: 0))
        level = min(1, max(0, (decibels + 50) / 50))
        elapsed = recorder.currentTime
    }

    /// Stop, and hand back the recording, or nil when it is too short to hold
    /// a word. The file is deleted either way.
    func stop() -> Data? {
        meterTask?.cancel()
        meterTask = nil
        guard let recorder else { return nil }
        recorder.stop()
        self.recorder = nil
        isRecording = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        defer { try? FileManager.default.removeItem(at: recorder.url) }
        guard elapsed >= 0.7 || reachedLimit else { return nil }
        return try? Data(contentsOf: recorder.url)
    }
}

/// Reads the model's questions aloud, in French, so the cook can answer
/// without looking at the screen.
@MainActor
final class QuestionSpeaker {
    private let synthesizer = AVSpeechSynthesizer()

    func say(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
