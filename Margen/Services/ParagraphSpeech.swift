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
/// exact text being sent. Playback, whole-book preparation, and cache cleanup
/// all call this on the same chunk text, so the cache digest keys always
/// agree across the three paths.
enum SpeechLanguage {
    static func code(for text: String) -> String {
        NLLanguageRecognizer.dominantLanguage(for: text) == .english ? "en" : "es"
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
    /// Absolute range into the block text of the word being spoken. The
    /// on-device voice can resume mid-block after a skip, so the range always
    /// includes the utterance's start offset.
    @Published private(set) var wordRange: NSRange?
    @Published private(set) var isLoading = false
    @Published private(set) var isPlaying = false
    @Published private(set) var mode: Mode = .none
    @Published private(set) var speed: Double = 1.0
    /// Seconds of this block already played. The cloud player reports real
    /// times; the on-device voice is estimated from the spoken offset.
    @Published private(set) var elapsed: TimeInterval = 0
    /// Estimated seconds left in this block. Nil while there is no basis to
    /// estimate it yet.
    @Published private(set) var remaining: TimeInterval?
    /// The block whose playback finished naturally. Replay for the same
    /// passage stays available from cached or on-device audio until the
    /// reader starts another passage or stops explicitly.
    @Published private(set) var finishedBlockID: ReadingBlockID?
    @Published var errorMessage: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var utteranceID: ObjectIdentifier?
    private var localText: String = ""
    private var player: AVAudioPlayer?
    private var cloudTask: Task<Void, Never>?
    private var chunkContinuation: CheckedContinuation<Bool, Never>?
    private var generation = 0

    // On-device progress tracking. `utteranceStartOffset` is where the current
    // utterance begins inside the block, so a skip can restart mid-block while
    // word highlights stay absolute.
    private var utteranceStartOffset = 0
    private var currentOffset = 0
    /// Live characters-per-second calibration from `willSpeakRange` samples.
    private var cpsSamples: [(time: TimeInterval, offset: Int)] = []
    private var cloudTick: Timer?

    /// Audio of the finished cloud playback, kept in memory so replaying the
    /// same passage never requests synthesis again.
    private var finishedCloudChunks: [Data] = []
    private var finishedMode: Mode = .none
    private var finishedText = ""
    private var finishedLanguage = "es"

    static let skipSeconds: TimeInterval = 15
    /// Fallback speaking pace when no calibration exists yet: about 170 words
    /// per minute at an average of five characters per word.
    static let fallbackCPS = 14.0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isPaused: Bool {
        activeBlockID != nil && !isPlaying && !isLoading && finishedBlockID == nil
    }

    /// True after a natural completion, while replay stays available.
    var isFinished: Bool { finishedBlockID != nil }

    var canSkipBack: Bool {
        switch mode {
        case .onDevice:
            return activeBlockID != nil && currentOffset > 0
        case .cloud:
            return (player?.currentTime ?? 0) > 0.3
        case .none:
            return false
        }
    }

    var canSkipForward: Bool {
        switch mode {
        case .onDevice:
            guard activeBlockID != nil else { return false }
            return currentOffset < localText.utf16.count - 1
        case .cloud:
            guard let player else { return false }
            return player.currentTime < player.duration - 0.3
        case .none:
            return false
        }
    }

    func playOnDevice(id: ReadingBlockID, text: String) {
        playOnDevice(id: id, text: text, startOffset: 0)
    }

    private func playOnDevice(id: ReadingBlockID, text: String, startOffset: Int) {
        stop()
        errorMessage = nil
        do {
            try activateAudio()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        let range = Range(
            NSRange(location: startOffset, length: text.utf16.count - startOffset),
            in: text
        ) ?? text.startIndex..<text.endIndex
        let utterance = AVSpeechUtterance(string: String(text[range]))
        utterance.voice = AVSpeechSynthesisVoice(language: language(for: text) == "en" ? "en-US" : "es-ES")
        utterance.rate = speechRate(for: speed)
        utteranceID = ObjectIdentifier(utterance)
        localText = text
        utteranceStartOffset = startOffset
        currentOffset = startOffset
        cpsSamples = []
        activeBlockID = id
        mode = .onDevice
        wordRange = nil
        isPlaying = true
        publishOnDeviceProgress()
        synthesizer.speak(utterance)
    }

    /// Deepgram playback. Chunks already cached locally play from the cache;
    /// only a cache miss requests synthesis. Consent was obtained by the
    /// caller whenever a miss could exist, so a fully cached passage can play
    /// again without any request.
    func playDeepgram(id: ReadingBlockID, text: String, client: ReaderAPI) {
        stop()
        errorMessage = nil
        generation += 1
        let requestGeneration = generation
        let language = language(for: text)
        let chunks = SpeechChunker.chunks(text)
        guard !chunks.isEmpty else {
            stop()
            errorMessage = "No hay texto para reproducir."
            return
        }
        activeBlockID = id
        mode = .cloud
        isLoading = true
        finishedCloudChunks = []

        cloudTask = Task { [weak self] in
            guard let self else { return }
            do {
                var replay: [Data] = []
                for (index, chunk) in chunks.enumerated() {
                    try Task.checkCancellation()
                    guard self.generation == requestGeneration else { return }

                    let digest = SpeechAudioCache.digest(of: chunk, language: language)
                    let data: Data
                    if let cached = SpeechAudioCache.audio(forDigest: digest) {
                        data = cached
                    } else {
                        self.isLoading = true
                        let fetched = try await client.speech(chunk, language: language)
                        try Task.checkCancellation()
                        guard self.generation == requestGeneration else { return }
                        try? SpeechAudioCache.store(fetched, digest: digest)
                        data = fetched
                    }
                    replay.append(data)

                    let player = try AVAudioPlayer(data: data)
                    if index == 0 { try self.activateAudio() }
                    player.enableRate = true
                    player.rate = Float(self.speed)
                    player.prepareToPlay()
                    self.player = player
                    player.delegate = self
                    self.isLoading = false
                    self.startCloudTick()
                    let finished = await self.playAndWait(player)
                    guard finished else {
                        if self.generation == requestGeneration { self.stop() }
                        return
                    }
                    guard self.generation == requestGeneration else { return }
                }
                guard self.generation == requestGeneration else { return }
                self.finishCloudPlayback(replayChunks: replay)
            } catch is CancellationError {
                return
            } catch {
                guard self.generation == requestGeneration, !Task.isCancelled else { return }
                self.stop()
                self.errorMessage = error.localizedDescription
            }
        }
    }

    /// Replays the passage that finished naturally. Cloud replay plays the
    /// audio already received and cached; on-device replay speaks the same
    /// passage again offline. Neither path requests synthesis.
    func replayFinished() {
        guard let id = finishedBlockID else { return }
        switch finishedMode {
        case .onDevice:
            guard !finishedText.isEmpty else { return }
            playOnDevice(id: id, text: finishedText)
        case .cloud:
            let replay = finishedCloudChunks
            guard !replay.isEmpty else { return }
            stop()
            errorMessage = nil
            generation += 1
            let requestGeneration = generation
            activeBlockID = id
            mode = .cloud
            isLoading = true
            finishedCloudChunks = []
            cloudTask = Task { [weak self] in
                guard let self else { return }
                do {
                    for (index, data) in replay.enumerated() {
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
                        self.startCloudTick()
                        let finished = await self.playAndWait(player)
                        guard finished else {
                            if self.generation == requestGeneration { self.stop() }
                            return
                        }
                        guard self.generation == requestGeneration else { return }
                    }
                    guard self.generation == requestGeneration else { return }
                    self.finishCloudPlayback(replayChunks: replay)
                } catch is CancellationError {
                    return
                } catch {
                    guard self.generation == requestGeneration, !Task.isCancelled else { return }
                    self.stop()
                    self.errorMessage = error.localizedDescription
                }
            }
        case .none:
            break
        }
    }

    /// Natural completion of every cloud chunk: keep a truthful finished
    /// state and the audio for replay instead of dropping the reader into a
    /// silent, empty bar.
    private func finishCloudPlayback(replayChunks: [Data]) {
        generation += 1
        cloudTask = nil
        player = nil
        stopCloudTick()
        resumeChunk(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        finishedCloudChunks = replayChunks
        finishedMode = .cloud
        finishedBlockID = activeBlockID
        isLoading = false
        isPlaying = false
        wordRange = nil
        remaining = 0
    }

    /// Natural completion of the on-device utterance.
    private func finishOnDevicePlayback() {
        guard utteranceID != nil else { return }
        generation += 1
        utteranceID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        finishedMode = .onDevice
        finishedBlockID = activeBlockID
        finishedText = localText
        isPlaying = false
        isLoading = false
        wordRange = nil
        currentOffset = localText.utf16.count
        publishOnDeviceProgress()
        remaining = 0
    }

    func pause() {
        guard activeBlockID != nil, !isLoading, finishedBlockID == nil else { return }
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
            publishCloudProgress()
        case .none:
            break
        }
    }

    func resume() {
        guard activeBlockID != nil, !isLoading, finishedBlockID == nil else { return }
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
            guard activeBlockID != nil, !localText.isEmpty else { return }
            playOnDevice(id: activeBlockID!, text: localText, startOffset: currentOffset)
        case .none:
            break
        }
    }

    /// Moves playback by seconds inside the current block. Cloud seeks the
    /// audio player; the on-device voice re-speaks from the nearest sentence
    /// boundary to the target offset, keeping word highlights absolute.
    func skip(bySeconds seconds: TimeInterval) {
        guard activeBlockID != nil else { return }
        switch mode {
        case .cloud:
            guard let player, player.duration > 0 else { return }
            let target = min(
                max(0, player.currentTime + seconds),
                max(0, player.duration - 0.05)
            )
            player.currentTime = target
            publishCloudProgress()
        case .onDevice:
            guard !localText.isEmpty else { return }
            let length = localText.utf16.count
            let cps = charactersPerSecond()
            let delta = Int(cps * seconds)
            let target = min(max(0, currentOffset + delta), length)
            let snapped = sentenceStart(near: target, forward: seconds > 0)
            guard snapped != currentOffset else { return }
            if snapped >= length {
                // The skip lands past the block's last sentence: end playback.
                stop()
                return
            }
            let wasPaused = !isPlaying && !isLoading
            playOnDevice(id: activeBlockID!, text: localText, startOffset: snapped)
            if wasPaused { pause() }
        case .none:
            break
        }
    }

    /// Explicit stop or navigation: everything clears, including any replay
    /// offer for a finished passage, so no stale highlight or phantom playing
    /// state survives.
    func stop() {
        generation += 1
        cloudTask?.cancel()
        cloudTask = nil
        utteranceID = nil
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        stopCloudTick()
        resumeChunk(false)
        if activeBlockID != nil {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        activeBlockID = nil
        wordRange = nil
        isLoading = false
        isPlaying = false
        mode = .none
        elapsed = 0
        remaining = nil
        localText = ""
        utteranceStartOffset = 0
        currentOffset = 0
        cpsSamples = []
        finishedCloudSeconds = 0
        finishedCloudChunks = []
        finishedMode = .none
        finishedBlockID = nil
        finishedText = ""
    }

    // MARK: - Progress

    private func charactersPerSecond() -> Double {
        guard cpsSamples.count >= 2 else { return Self.fallbackCPS }
        let first = cpsSamples[0]
        let last = cpsSamples[cpsSamples.count - 1]
        let elapsed = last.time - first.time
        guard elapsed > 0.2 else { return Self.fallbackCPS }
        let cps = Double(last.offset - first.offset) / elapsed
        guard cps > 2 else { return Self.fallbackCPS }
        return cps
    }

    private func publishOnDeviceProgress() {
        let length = localText.utf16.count
        let cps = charactersPerSecond()
        elapsed = Double(currentOffset) / cps
        if remaining != 0 {
            remaining = max(0, Double(length - currentOffset) / cps)
        }
    }

    /// Cumulative seconds across already finished chunks plus the position in
    /// the current one, so the time readouts cover the whole block.
    private var cloudCumulativeSeconds: TimeInterval {
        guard let player, player.duration > 0 else { return 0 }
        return finishedCloudSeconds + min(player.currentTime, player.duration)
    }

    private var finishedCloudSeconds: TimeInterval = 0

    private func publishCloudProgress() {
        guard let player else { return }
        elapsed = cloudCumulativeSeconds
        remaining = max(0, finishedCloudSeconds + player.duration - player.currentTime)
    }

    /// The audio player does not broadcast position changes, so a small ticker
    /// refreshes the time readouts while a cloud chunk is playing.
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

    /// The sentence start closest to `offset` (a UTF-16 offset into the block
    /// text), searching forward for skips ahead and backward for skips behind.
    /// Falls back to the block ends when the text has no sentence punctuation.
    private func sentenceStart(near offset: Int, forward: Bool) -> Int {
        let characters = Array(localText)
        guard !characters.isEmpty else { return 0 }
        let offsets = Self.utf16Offsets(for: characters)
        // The character holding the UTF-16 offset.
        var index = 0
        while index + 1 < characters.count, offsets[index + 1] <= offset {
            index += 1
        }
        let terminators: Set<Character> = [".", "!", "?", "…", "。", "！", "？", "؟"]

        func start(after terminatorIndex: Int) -> Int {
            var next = terminatorIndex + 1
            while next < characters.count, terminators.contains(characters[next]) {
                next += 1
            }
            if next < characters.count, characters[next] == " " { next += 1 }
            return offsets[min(next, characters.count)]
        }

        if forward {
            while index < characters.count {
                if terminators.contains(characters[index]) {
                    return start(after: index)
                }
                index += 1
            }
            return localText.utf16.count
        } else {
            index = min(index, characters.count - 1)
            while index >= 0 {
                if terminators.contains(characters[index]) {
                    return start(after: index)
                }
                index -= 1
            }
            return 0
        }
    }

    private static func utf16Offsets(for characters: [Character]) -> [Int] {
        var offsets: [Int] = []
        offsets.reserveCapacity(characters.count + 1)
        var offset = 0
        for character in characters {
            offsets.append(offset)
            offset += character.unicodeScalars.reduce(0) { total, scalar in
                total + (scalar.value > 0xFFFF ? 2 : 1)
            }
        }
        offsets.append(offset)
        return offsets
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
            publishCloudProgress()
        }
    }

    private func resumeChunk(_ success: Bool) {
        isPlaying = false
        if let player {
            finishedCloudSeconds += player.currentTime
        }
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
        SpeechLanguage.code(for: text)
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
            let absolute = NSRange(
                location: self.utteranceStartOffset + range.location,
                length: range.length
            )
            self.currentOffset = absolute.location
            self.wordRange = absolute
            let now = CACurrentMediaTime()
            self.cpsSamples.append((now, absolute.location))
            if self.cpsSamples.count > 8 { self.cpsSamples.removeFirst(self.cpsSamples.count - 8) }
            self.publishOnDeviceProgress()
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
            self.stopCloudTick()
            self.resumeChunk(succeeded)
        }
    }

    private nonisolated func finishUtterance(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, self.utteranceID == id else { return }
            // `utteranceID` is already nil after an explicit stop, so a
            // cancellation caused by stop never lands here; only a natural
            // completion or a skip-triggered restart does.
            self.finishOnDevicePlayback()
        }
    }
}
