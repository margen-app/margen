import AVFoundation
import Combine
import Foundation
import NaturalLanguage
import QuartzCore

/// Splits a passage into consecutive Deepgram-sized requests. Chunking is
/// sentence-aware, the way Deepgram recommends: whole sentences accumulate
/// into chunks close to the request limit, which keeps prosody natural, and
/// no single sentence is ever split across two requests unless it alone
/// exceeds the limit. A sentence that is too long on its own falls back to
/// the word-level split. Joining the chunks reproduces the passage's words
/// in order.
enum SpeechChunker {
    static let deepgramLimit = 1_800

    static func chunks(_ text: String, limit: Int = deepgramLimit) -> [String] {
        let limit = max(2, limit)
        let sentences = sentences(in: text)
        guard !sentences.isEmpty else { return [] }

        var chunks: [String] = []
        var current = ""
        for sentence in sentences {
            if sentence.utf16.count > limit {
                // A sentence longer than one request: fall back to the
                // word-level split so no request ever exceeds the limit.
                if !current.isEmpty {
                    chunks.append(current)
                    current = ""
                }
                chunks.append(contentsOf: wordChunks(sentence, limit: limit))
                continue
            }
            let candidate = current.isEmpty ? sentence : current + " " + sentence
            if candidate.utf16.count <= limit {
                current = candidate
            } else {
                chunks.append(current)
                current = sentence
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Splits at sentence boundaries, keeping punctuation with its sentence.
    private static func sentences(in text: String) -> [String] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }

        var pieces: [String] = []
        var start = 0
        var index = 0
        while index < characters.count {
            guard terminators.contains(characters[index]) else {
                index += 1
                continue
            }
            var end = index + 1
            while end < characters.count, closers.contains(characters[end]) {
                end += 1
            }
            pieces.append(String(characters[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines))
            start = end
            // The whitespace between sentences is replaced by one space at
            // chunk-join time.
            while start < characters.count, characters[start].isWhitespace {
                start += 1
            }
            index = start
        }
        if start < characters.count {
            pieces.append(String(characters[start...]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return pieces.filter { !$0.isEmpty }
    }

    private static let terminators: Set<Character> = [
        ".", "!", "?", "…", "。", "！", "？", "؟",
    ]
    private static let closers: Set<Character> = [
        "”", "’", "\"", "'", ")", "]", "»", "」", "』", "】",
    ]

    /// The original word-level split, kept for sentences that exceed the
    /// request limit on their own. Never drops a word or a scalar.
    private static func wordChunks(_ text: String, limit: Int) -> [String] {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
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

/// The language code a TTS request carries ("en" or "es"), detected from the
/// passage before splitting it into transport chunks. Whole-book preparation
/// and passage playback use the same block text for full-block cache keys.
enum SpeechLanguage {
    static func code(for text: String) -> String {
        NLLanguageRecognizer.dominantLanguage(for: text) == .english ? "en" : "es"
    }
}

/// An utterance's UTF-16 coordinates are relative to the string sent to Apple.
/// Keep the exact slice and its position in the original block together so a
/// restart or a short selection can never shift a highlight to another word.
struct NativeSpeechSlice {
    let text: String
    let startOffset: Int
    private let blockOffset: Int

    init?(text: String, startOffset: Int, highlightOffset: Int) {
        let source = text as NSString
        guard startOffset >= 0, startOffset < source.length,
              highlightOffset >= 0, highlightOffset <= Int.max - source.length
        else { return nil }
        let boundary = source.rangeOfComposedCharacterSequence(at: startOffset).location
        self.text = source.substring(from: boundary)
        self.startOffset = boundary
        blockOffset = highlightOffset + boundary
    }

    func blockRange(for range: NSRange) -> NSRange? {
        let source = text as NSString
        guard range.location >= 0, range.location < source.length,
              range.length > 0, range.length <= source.length - range.location
        else { return nil }
        let composed = source.rangeOfComposedCharacterSequences(for: range)
        return NSRange(location: blockOffset + composed.location, length: composed.length)
    }
}

/// Run file I/O and language analysis away from the reader's main actor.
private actor PassageAudioCache {
    struct Chunk: Sendable {
        let text: String
        let language: String
        let digest: String
    }

    static let shared = PassageAudioCache()

    func chunks(for text: String) -> [Chunk] {
        let language = SpeechLanguage.code(for: text)
        return SpeechChunker.chunks(text).map { chunk in
            Chunk(text: chunk, language: language, digest: SpeechAudioCache.digest(of: chunk, language: language))
        }
    }

    func containsPassage(_ text: String) -> Bool {
        let planned = chunks(for: text)
        return !planned.isEmpty && planned.allSatisfy { SpeechAudioCache.hasAudio(forDigest: $0.digest) }
    }

    func audio(for digest: String) -> Data? {
        SpeechAudioCache.audio(forDigest: digest)
    }

    func store(_ data: Data, digest: String) {
        guard !Task.isCancelled else { return }
        try? SpeechAudioCache.store(data, digest: digest)
    }
}

/// Commands required from the iPhone speech engine. Delegate callbacks still
/// enter ParagraphSpeech through the same identity checks for each utterance.
@MainActor
protocol NativeSpeechSynthesizing: AnyObject {
    var delegate: AVSpeechSynthesizerDelegate? { get set }
    var isSpeaking: Bool { get }
    func speak(_ utterance: AVSpeechUtterance)
    func pauseSpeaking(at boundary: AVSpeechBoundary) -> Bool
    func continueSpeaking() -> Bool
    @discardableResult func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool
}

extension AVSpeechSynthesizer: NativeSpeechSynthesizing {}

@MainActor
final class ParagraphSpeech: NSObject, ObservableObject {
    @MainActor
    struct AudioSessionAccess {
        let activate: () throws -> Void
        let deactivate: () -> Void

        static let system = Self(
            activate: {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .spokenAudio)
                try session.setActive(true)
            },
            deactivate: {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        )
    }

    enum Mode: Equatable {
        case none
        case onDevice
        case cloud
    }

    @Published private(set) var activeBlockID: ReadingBlockID?
    /// Chosen passage in the original block's coordinates, also available to
    /// the cloud provider, whose returned audio has no word timestamps.
    @Published private(set) var passageRange: NSRange?
    /// Range from the system synthesizer mapped back into the original block.
    @Published private(set) var wordRange: NSRange?
    @Published private(set) var isLoading = false
    @Published private(set) var isPlaying = false
    @Published private(set) var mode: Mode = .none
    @Published private(set) var speed: Double = 1.0
    /// Position of the decoded cloud audio, or elapsed speaking time reported
    /// from native engine events. Native speech does not offer a seek timeline.
    @Published private(set) var elapsed: TimeInterval = 0
    /// Available only when the player knows its final chunk's duration.
    @Published private(set) var remaining: TimeInterval?
    @Published private(set) var finishedBlockID: ReadingBlockID?
    @Published var errorMessage: String?

    private struct Narration {
        let next: (ReadingBlockID) async throws -> ReadingBlock?
        let onBlockStarted: (ReadingBlockID) -> Void
    }

    private let synthesizer: any NativeSpeechSynthesizing
    private let audioSession: AudioSessionAccess
    private var utterance: AVSpeechUtterance?
    private var localText = ""
    private var localHighlightOffset = 0
    private var localSlice: NativeSpeechSlice?
    private var currentOffset = 0
    private var nativeStartedAt: TimeInterval?
    private var nativeRecordedSeconds: TimeInterval = 0
    private var narration: Narration?
    private var advanceTask: Task<Void, Never>?
    private var announcedBlockID: ReadingBlockID?

    private var player: AVAudioPlayer?
    private var cloudTask: Task<Void, Never>?
    private var chunkContinuation: CheckedContinuation<Bool, Never>?
    private var cloudTick: Timer?
    private var finishedCloudSeconds: TimeInterval = 0
    private var isLastCloudChunk = false
    private var generation = 0
    private var interrupted = false
    private var ownsAudioSession = false
    private var interruptionObserver: AnyCancellable?

    // A finished cloud passage replays this audio without synthesizing it again.
    private var finishedCloudChunks: [Data] = []
    private var finishedMode: Mode = .none

    static let skipSeconds: TimeInterval = 15

    init(synthesizer: (any NativeSpeechSynthesizing)? = nil, audioSession: AudioSessionAccess? = nil) {
        self.synthesizer = synthesizer ?? AVSpeechSynthesizer()
        self.audioSession = audioSession ?? .system
        super.init()
        self.synthesizer.delegate = self
        interruptionObserver = NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] notification in
                guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: rawType) == .began
                else { return }
                Task { @MainActor [weak self] in self?.suspendForInterruption() }
            }
    }

    var isPaused: Bool {
        activeBlockID != nil && !isPlaying && !isLoading && finishedBlockID == nil
    }

    var isFinished: Bool { finishedBlockID != nil }

    var canSkipBack: Bool { (player?.currentTime ?? 0) > 0.3 }

    var canSkipForward: Bool {
        guard let player else { return false }
        return player.currentTime < player.duration - 0.3
    }

    func playOnDevice(id: ReadingBlockID, text: String, highlightOffset: Int = 0) {
        beginNativePlayback(id: id, text: text, highlightOffset: highlightOffset, narration: nil)
    }

    /// Resolve at most the next block, only after the current one really ends.
    /// The resolver is independent of the onscreen reader's current window.
    func playContinuouslyOnDevice(
        from block: ReadingBlock,
        startOffset: Int = 0,
        next: @escaping (ReadingBlockID) async throws -> ReadingBlock?,
        onBlockStarted: @escaping (ReadingBlockID) -> Void
    ) {
        guard let first = NativeSpeechSlice(text: block.text, startOffset: startOffset, highlightOffset: 0) else {
            stop()
            errorMessage = "No queda texto para escuchar."
            return
        }
        beginNativePlayback(
            id: block.id, text: first.text, highlightOffset: first.startOffset,
            narration: Narration(next: next, onBlockStarted: onBlockStarted)
        )
    }

    private func beginNativePlayback(id: ReadingBlockID, text: String, highlightOffset: Int, narration: Narration?) {
        stop()
        guard let range = Self.range(of: text, highlightOffset: highlightOffset) else {
            errorMessage = "No hay texto para reproducir."
            return
        }
        do {
            try activateAudio()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        self.narration = narration
        mode = .onDevice
        startNativeBlock(id: id, text: text, range: range)
    }

    private func startNativeBlock(id: ReadingBlockID, text: String, range: NSRange) {
        localText = text
        localHighlightOffset = range.location
        passageRange = range
        activeBlockID = id
        currentOffset = 0
        nativeRecordedSeconds = 0
        elapsed = 0
        remaining = nil
        wordRange = nil
        if interrupted {
            isLoading = false
        } else {
            enqueueNativeUtterance()
        }
    }

    private func enqueueNativeUtterance() {
        guard let slice = NativeSpeechSlice(text: localText, startOffset: currentOffset, highlightOffset: localHighlightOffset)
        else { return }
        localSlice = slice
        currentOffset = slice.startOffset
        let utterance = AVSpeechUtterance(string: slice.text)
        utterance.voice = AVSpeechSynthesisVoice(language: SpeechLanguage.code(for: localText) == "en" ? "en-US" : "es-ES")
        utterance.rate = speechRate(for: speed)
        self.utterance = utterance
        isLoading = true
        synthesizer.speak(utterance)
    }

    func hasCachedDeepgramAudio(for text: String) async -> Bool {
        await PassageAudioCache.shared.containsPassage(text)
    }

    /// Cached playback must never send text if the cache probe became stale.
    /// Only the explicit consent action may set `permitNetwork` to true.
    func playDeepgram(id: ReadingBlockID, text: String, client: ReaderAPI, permitNetwork: Bool, highlightOffset: Int = 0) {
        guard let range = Self.range(of: text, highlightOffset: highlightOffset) else {
            stop()
            errorMessage = "No hay texto para reproducir."
            return
        }
        let requestGeneration = beginCloudPlayback(id: id, range: range)
        cloudTask = Task { [weak self] in
            guard let self else { return }
            do {
                let cache = PassageAudioCache.shared
                let chunks = await cache.chunks(for: text)
                guard !chunks.isEmpty else {
                    self.failCloudPlayback("No hay texto para reproducir.", generation: requestGeneration)
                    return
                }
                var replay: [Data] = []
                for (index, chunk) in chunks.enumerated() {
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration else { return }
                    self.isLoading = true
                    let data: Data
                    if let cached = await cache.audio(for: chunk.digest) {
                        data = cached
                    } else {
                        try Task.checkCancellation()
                        guard self.generation == requestGeneration else { return }
                        guard permitNetwork else {
                            self.failCloudPlayback("El audio guardado ya no está disponible. Vuelve a elegir cómo escuchar.", generation: requestGeneration)
                            return
                        }
                        let fetched = try await client.speech(chunk.text, language: chunk.language)
                        try Task.checkCancellation()
                        guard self.generation == requestGeneration else { return }
                        await cache.store(fetched, digest: chunk.digest)
                        data = fetched
                    }
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration else { return }
                    replay.append(data)
                    guard try await self.playCloudChunk(data, first: index == 0, last: index == chunks.count - 1) else {
                        self.failCloudPlayback("No se pudo reproducir el audio.", generation: requestGeneration)
                        return
                    }
                }
                guard self.generation == requestGeneration else { return }
                self.finishCloudPlayback(replayChunks: replay)
            } catch {
                self.failCloudPlayback(error.localizedDescription, generation: requestGeneration)
            }
        }
    }

    func replayFinished() {
        guard let id = finishedBlockID, let range = passageRange else { return }
        switch finishedMode {
        case .onDevice:
            playOnDevice(id: id, text: localText, highlightOffset: range.location)
        case .cloud:
            let replay = finishedCloudChunks
            guard !replay.isEmpty else { return }
            let requestGeneration = beginCloudPlayback(id: id, range: range)
            cloudTask = Task { [weak self] in
                guard let self else { return }
                do {
                    for (index, data) in replay.enumerated() {
                        try Task.checkCancellation()
                        guard self.generation == requestGeneration else { return }
                        guard try await self.playCloudChunk(data, first: index == 0, last: index == replay.count - 1) else {
                            self.failCloudPlayback("No se pudo reproducir el audio.", generation: requestGeneration)
                            return
                        }
                    }
                    guard self.generation == requestGeneration else { return }
                    self.finishCloudPlayback(replayChunks: replay)
                } catch {
                    self.failCloudPlayback(error.localizedDescription, generation: requestGeneration)
                }
            }
        case .none:
            break
        }
    }

    private func beginCloudPlayback(id: ReadingBlockID, range: NSRange) -> Int {
        stop()
        activeBlockID = id
        passageRange = range
        mode = .cloud
        isLoading = true
        return generation
    }

    private func playCloudChunk(_ data: Data, first: Bool, last: Bool) async throws -> Bool {
        let player = try AVAudioPlayer(data: data)
        if first, !interrupted { try activateAudio() }
        isLastCloudChunk = last
        player.enableRate = true
        player.rate = Float(speed)
        player.prepareToPlay()
        self.player = player
        player.delegate = self
        startCloudTick()
        return await withCheckedContinuation { continuation in
            chunkContinuation = continuation
            isLoading = false
            if !interrupted {
                guard player.play() else {
                    resumeChunk(false)
                    return
                }
                isPlaying = true
            }
            publishCloudProgress()
        }
    }

    private func failCloudPlayback(_ message: String, generation: Int) {
        guard self.generation == generation, !Task.isCancelled else { return }
        stop()
        errorMessage = message
    }

    private func finishCloudPlayback(replayChunks: [Data]) {
        generation += 1
        cloudTask = nil
        stopCloudTick()
        deactivateAudio()
        finishedCloudChunks = replayChunks
        finishedMode = .cloud
        finishedBlockID = activeBlockID
        isLoading = false
        remaining = 0
    }

    private func nativeSpeechDidStart() {
        guard !interrupted, let id = activeBlockID else { return }
        if nativeStartedAt == nil { nativeStartedAt = CACurrentMediaTime() }
        isPlaying = true
        isLoading = false
        if announcedBlockID != id {
            announcedBlockID = id
            narration?.onBlockStarted(id)
        }
    }

    private func nativeSpeechDidFinish() {
        guard let id = activeBlockID else { return }
        utterance = nil
        localSlice = nil
        recordNativePause()
        wordRange = nil
        if let narration {
            isLoading = true
            let requestGeneration = generation
            advanceTask = Task { [weak self] in
                do {
                    let next = try await narration.next(id)
                    try Task.checkCancellation()
                    guard let self, self.generation == requestGeneration else { return }
                    self.advanceTask = nil
                    if let next, next.id != id, let range = Self.range(of: next.text, highlightOffset: 0) {
                        self.startNativeBlock(id: next.id, text: next.text, range: range)
                    } else {
                        self.finishOnDevicePlayback()
                    }
                } catch {
                    guard let self, self.generation == requestGeneration, !Task.isCancelled else { return }
                    self.stop()
                    self.errorMessage = "No se pudo continuar la lectura."
                }
            }
        } else {
            finishOnDevicePlayback()
        }
    }

    private func finishOnDevicePlayback() {
        narration = nil
        deactivateAudio()
        finishedMode = .onDevice
        finishedBlockID = activeBlockID
        isLoading = false
    }

    func pause() {
        guard isPlaying else { return }
        switch mode {
        case .onDevice:
            if synthesizer.pauseSpeaking(at: .immediate) { recordNativePause() }
        case .cloud:
            player?.pause()
            isPlaying = false
            publishCloudProgress()
        case .none:
            break
        }
    }

    func resume() {
        guard isPaused else { return }
        do {
            try activateAudio()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        interrupted = false
        errorMessage = nil
        switch mode {
        case .onDevice:
            if utterance == nil {
                enqueueNativeUtterance()
            } else if synthesizer.continueSpeaking() {
                nativeSpeechDidStart()
            } else if !synthesizer.isSpeaking {
                cancelNativeUtterance()
                enqueueNativeUtterance()
            }
        case .cloud:
            if player?.play() == true {
                isPlaying = true
                publishCloudProgress()
            } else {
                errorMessage = "No se pudo reanudar el audio."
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
            player?.rate = Float(clamped)
        case .onDevice:
            guard utterance != nil, !isFinished else { return }
            let shouldContinue = (isPlaying || isLoading) && !interrupted
            cancelNativeUtterance()
            if shouldContinue { enqueueNativeUtterance() }
        case .none:
            break
        }
    }

    /// Only the decoded cloud audio can seek by time. Native synthesis
    /// reports text offsets, without a reliable mapping to seconds.
    func skip(bySeconds seconds: TimeInterval) {
        guard let player, player.duration > 0 else { return }
        player.currentTime = min(max(0, player.currentTime + seconds), max(0, player.duration - 0.05))
        publishCloudProgress()
    }

    func stop() {
        generation += 1
        cloudTask?.cancel()
        cloudTask = nil
        advanceTask?.cancel()
        advanceTask = nil
        cancelNativeUtterance()
        player?.stop()
        stopCloudTick()
        resumeChunk(false)
        if activeBlockID != nil { deactivateAudio() }
        activeBlockID = nil
        passageRange = nil
        wordRange = nil
        isLoading = false
        mode = .none
        elapsed = 0
        remaining = nil
        localText = ""
        localHighlightOffset = 0
        currentOffset = 0
        nativeRecordedSeconds = 0
        narration = nil
        announcedBlockID = nil
        interrupted = false
        finishedCloudSeconds = 0
        isLastCloudChunk = false
        finishedCloudChunks = []
        finishedMode = .none
        finishedBlockID = nil
        errorMessage = nil
    }

    private func cancelNativeUtterance() {
        utterance = nil
        localSlice = nil
        recordNativePause()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func suspendForInterruption() {
        guard activeBlockID != nil, !isFinished else { return }
        interrupted = true
        switch mode {
        case .onDevice:
            if utterance != nil {
                cancelNativeUtterance()
                isLoading = false
            }
        case .cloud:
            pause()
        case .none:
            break
        }
    }

    private func recordNativePause() {
        if let start = nativeStartedAt {
            nativeRecordedSeconds += CACurrentMediaTime() - start
            nativeStartedAt = nil
            elapsed = nativeRecordedSeconds
        }
        isPlaying = false
    }

    private static func range(of text: String, highlightOffset: Int) -> NSRange? {
        let length = text.utf16.count
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              highlightOffset >= 0, highlightOffset <= Int.max - length
        else { return nil }
        return NSRange(location: highlightOffset, length: length)
    }

    private func publishCloudProgress() {
        guard let player else { return }
        elapsed = finishedCloudSeconds + min(player.currentTime, player.duration)
        remaining = isLastCloudChunk ? max(0, player.duration - player.currentTime) : nil
    }

    private func startCloudTick() {
        stopCloudTick()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.mode == .cloud, self.isPlaying else { return }
                self.publishCloudProgress()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        cloudTick = timer
    }

    private func stopCloudTick() {
        cloudTick?.invalidate()
        cloudTick = nil
    }

    private func resumeChunk(_ success: Bool) {
        if success, !isLastCloudChunk { isLoading = true }
        isPlaying = false
        if let player, success {
            finishedCloudSeconds += player.duration
            elapsed = finishedCloudSeconds
        }
        player = nil
        let continuation = chunkContinuation
        chunkContinuation = nil
        continuation?.resume(returning: success)
    }

    private func activateAudio() throws {
        try audioSession.activate()
        ownsAudioSession = true
    }

    private func deactivateAudio() {
        guard ownsAudioSession else { return }
        ownsAudioSession = false
        audioSession.deactivate()
    }

    private func speechRate(for speed: Double) -> Float {
        let rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed)
        return min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
    }
}

extension ParagraphSpeech: AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.utterance === utterance else { return }
            self.nativeSpeechDidStart()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString range: NSRange,
        utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.utterance === utterance, !self.interrupted,
                  let absolute = self.localSlice?.blockRange(for: range)
            else { return }
            guard self.isPlaying else { return }
            self.currentOffset = absolute.location - self.localHighlightOffset
            self.wordRange = absolute
            if let start = self.nativeStartedAt {
                self.elapsed = self.nativeRecordedSeconds + CACurrentMediaTime() - start
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.utterance === utterance else { return }
            self.nativeSpeechDidFinish()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.utterance === utterance else { return }
            self.utterance = nil
            self.localSlice = nil
            self.recordNativePause()
            self.isLoading = false
        }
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
            self.stopCloudTick()
            self.resumeChunk(succeeded)
        }
    }
}
