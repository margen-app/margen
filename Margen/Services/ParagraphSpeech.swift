import AVFoundation
import Combine
import Foundation
import NaturalLanguage

/// Splits a consented paragraph into consecutive Deepgram-sized requests. The
/// chunks are fetched one at a time, after the previous one finishes playing,
/// so no later passage is prefetched or sent without the reader asking.
enum SpeechChunker {
    static let deepgramLimit = 1_800

    static func chunks(_ text: String, limit: Int = deepgramLimit) -> [String] {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        let limit = max(2, limit)
        var chunks: [String] = []
        var current = ""

        for word in words {
            let candidate = current.isEmpty ? word : current + " " + word
            if candidate.utf16.count <= limit {
                current = candidate
                continue
            }
            if !current.isEmpty {
                chunks.append(current)
                current = ""
            }
            if word.utf16.count <= limit {
                current = word
            } else {
                var size = 0
                for scalar in word.unicodeScalars {
                    let scalarSize = scalar.value > 0xFFFF ? 2 : 1
                    if size + scalarSize > limit {
                        chunks.append(current)
                        current = ""
                        size = 0
                    }
                    current.unicodeScalars.append(scalar)
                    size += scalarSize
                }
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }
}

@MainActor
final class ParagraphSpeech: NSObject, ObservableObject {
    enum Mode: Equatable {
        case none
        case onDevice
        case cloud
    }

    @Published private(set) var activeBlockID: ReadingBlockID?
    @Published private(set) var wordRange: NSRange?
    @Published private(set) var isLoading = false
    @Published private(set) var isPlaying = false
    @Published private(set) var mode: Mode = .none
    @Published private(set) var speed: Double = 1.0
    @Published var errorMessage: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var utteranceID: ObjectIdentifier?
    private var localText: String = ""
    private var player: AVAudioPlayer?
    private var cloudTask: Task<Void, Never>?
    private var chunkContinuation: CheckedContinuation<Bool, Never>?
    private var generation = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isPaused: Bool {
        activeBlockID != nil && !isPlaying && !isLoading
    }

    func playOnDevice(id: ReadingBlockID, text: String) {
        stop()
        errorMessage = nil
        do {
            try activateAudio()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language(for: text) == "en" ? "en-US" : "es-ES")
        utterance.rate = speechRate(for: speed)
        utteranceID = ObjectIdentifier(utterance)
        localText = text
        activeBlockID = id
        mode = .onDevice
        wordRange = nil
        isPlaying = true
        synthesizer.speak(utterance)
    }

    func playDeepgram(id: ReadingBlockID, text: String, client: ReaderAPI) {
        stop()
        errorMessage = nil
        generation += 1
        let requestGeneration = generation
        activeBlockID = id
        mode = .cloud
        isLoading = true
        let chunks = SpeechChunker.chunks(text)
        guard !chunks.isEmpty else {
            stop()
            errorMessage = "No hay texto para reproducir."
            return
        }

        cloudTask = Task { [weak self] in
            guard let self else { return }
            do {
                for (index, chunk) in chunks.enumerated() {
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration else { return }
                    self.isLoading = true
                    let data = try await client.speech(chunk, language: self.language(for: text))
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration else { return }

                    let player = try AVAudioPlayer(data: data)
                    if index == 0 { try self.activateAudio() }
                    player.enableRate = true
                    player.rate = Float(self.speed)
                    player.prepareToPlay()
                    self.player = player
                    player.delegate = self
                    self.isLoading = false
                    let finished = await self.playAndWait(player)
                    guard finished else {
                        if self.generation == requestGeneration { self.stop() }
                        return
                    }
                    guard self.generation == requestGeneration else { return }
                }
                guard self.generation == requestGeneration else { return }
                self.stop()
            } catch is CancellationError {
                return
            } catch {
                guard self.generation == requestGeneration, !Task.isCancelled else { return }
                self.stop()
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func pause() {
        guard activeBlockID != nil, !isLoading else { return }
        switch mode {
        case .onDevice:
            if synthesizer.pauseSpeaking(at: .immediate) {
                isPlaying = false
            }
        case .cloud:
            if let player {
                player.pause()
                isPlaying = false
            }
        case .none:
            break
        }
    }

    func resume() {
        guard activeBlockID != nil, !isLoading else { return }
        switch mode {
        case .onDevice:
            if synthesizer.continueSpeaking() {
                isPlaying = true
            }
        case .cloud:
            if player?.play() == true {
                isPlaying = true
            }
        case .none:
            break
        }
    }

    func setSpeed(_ value: Double) {
        let clamped = min(1.75, max(0.6, value))
        guard clamped != speed else { return }
        speed = clamped
        switch mode {
        case .cloud:
            player?.enableRate = true
            player?.rate = Float(clamped)
        case .onDevice:
            guard isPlaying, let id = activeBlockID, !localText.isEmpty else { return }
            playOnDevice(id: id, text: localText)
        case .none:
            break
        }
    }

    func stop() {
        generation += 1
        cloudTask?.cancel()
        cloudTask = nil
        utteranceID = nil
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        resumeChunk(false)
        if activeBlockID != nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        activeBlockID = nil
        wordRange = nil
        isLoading = false
        isPlaying = false
        mode = .none
        localText = ""
    }

    private func playAndWait(_ player: AVAudioPlayer) async -> Bool {
        await withCheckedContinuation { continuation in
            chunkContinuation = continuation
            guard player.play() else {
                errorMessage = "No se pudo reproducir el audio."
                resumeChunk(false)
                return
            }
            isPlaying = true
        }
    }

    private func resumeChunk(_ success: Bool) {
        isPlaying = false
        player = nil
        let continuation = chunkContinuation
        chunkContinuation = nil
        continuation?.resume(returning: success)
    }

    private func activateAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
    }

    private func language(for text: String) -> String {
        NLLanguageRecognizer.dominantLanguage(for: text) == .english ? "en" : "es"
    }

    private func speechRate(for speed: Double) -> Float {
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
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
            if !succeeded { self.errorMessage = "No se pudo reproducir el audio." }
            self.resumeChunk(succeeded)
        }
    }

    private nonisolated func finishUtterance(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, self.utteranceID == id else { return }
            self.stop()
        }
    }
}
