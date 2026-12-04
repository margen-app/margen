import AVFoundation
import Combine
import Foundation
import NaturalLanguage

@MainActor
final class ParagraphSpeech: NSObject, ObservableObject {
    @Published private(set) var paragraphID: UUID?
    @Published private(set) var wordRange: NSRange?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var utteranceID: ObjectIdentifier?
    private var player: AVAudioPlayer?
    private var cloudRequest: Task<Void, Never>?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func playOnDevice(id: UUID, text: String) {
        stop()
        do {
            try activateAudio()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language(for: text) == "en" ? "en-US" : "es-ES")
        utteranceID = ObjectIdentifier(utterance)
        paragraphID = id
        synthesizer.speak(utterance)
    }

    func playDeepgram(id: UUID, text: String, client: ReaderAPI) {
        stop()
        paragraphID = id
        isLoading = true
        cloudRequest = Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await client.speech(text, language: language(for: text))
                try Task.checkCancellation()
                try activateAudio()
                let player = try AVAudioPlayer(data: data)
                self.player = player
                player.delegate = self
                guard player.play() else { throw AudioError.playbackFailed }
                isLoading = false
                cloudRequest = nil
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                errorMessage = error.localizedDescription
            }
        }
    }

    func stop() {
        cloudRequest?.cancel()
        cloudRequest = nil
        utteranceID = nil
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        resetPlayback()
    }

    private func activateAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
    }

    private func resetPlayback() {
        if paragraphID != nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        paragraphID = nil
        wordRange = nil
        isLoading = false
    }

    private func language(for text: String) -> String {
        NLLanguageRecognizer.dominantLanguage(for: text) == .english ? "en" : "es"
    }

    private enum AudioError: LocalizedError {
        case playbackFailed

        var errorDescription: String? { "No se pudo reproducir el audio." }
    }
}

extension ParagraphSpeech: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString range: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, self.utteranceID == id else { return }
            self.wordRange = range
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishUtterance(ObjectIdentifier(utterance))
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finishUtterance(ObjectIdentifier(utterance))
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finishPlayer(ObjectIdentifier(player), succeeded: flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        finishPlayer(ObjectIdentifier(player), succeeded: false)
    }

    private nonisolated func finishPlayer(_ id: ObjectIdentifier, succeeded: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let player = self.player, ObjectIdentifier(player) == id else { return }
            stop()
            if !succeeded { errorMessage = AudioError.playbackFailed.localizedDescription }
        }
    }

    private nonisolated func finishUtterance(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, self.utteranceID == id else { return }
            stop()
        }
    }
}
