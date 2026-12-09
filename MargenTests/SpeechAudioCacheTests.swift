import XCTest
@testable import Margen

/// The local Deepgram chunk cache: digest keys, hit/miss behavior, bounded
/// eviction, and removal. Runs against a temporary directory and never
/// touches the app's real cache.
final class SpeechAudioCacheTests: XCTestCase {
    private var originalDirectory: URL?
    private var originalByteLimit: Int!
    private var directory: URL!

    override func setUpWithError() throws {
        originalDirectory = SpeechAudioCache.directoryOverride
        originalByteLimit = SpeechAudioCache.byteLimit
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpeechAudioCacheTests-\(UUID().uuidString)")
        SpeechAudioCache.directoryOverride = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        SpeechAudioCache.directoryOverride = originalDirectory
        SpeechAudioCache.byteLimit = originalByteLimit
        try? FileManager.default.removeItem(at: directory)
    }

    func testDigestIsStableAndSensitiveToTextAndLanguage() {
        let first = SpeechAudioCache.digest(of: "Hola mundo.", language: "es")
        XCTAssertEqual(first, SpeechAudioCache.digest(of: "Hola mundo.", language: "es"), "The digest must be deterministic.")
        XCTAssertEqual(first.count, 64, "A SHA-256 hex digest has 64 characters.")
        XCTAssertNotEqual(first, SpeechAudioCache.digest(of: "Hola mundo?", language: "es"), "Different chunk text must not share a key.")
        XCTAssertNotEqual(first, SpeechAudioCache.digest(of: "Hola mundo.", language: "en"), "Language is part of the key.")
    }

    func testStoreAndReplayRoundTrip() throws {
        let digest = SpeechAudioCache.digest(of: "Fragmento para el audio.", language: "es")
        let audio = Data([0x49, 0x44, 0x33, 0x01, 0x02])
        try SpeechAudioCache.store(audio, digest: digest)

        XCTAssertTrue(SpeechAudioCache.hasAudio(forDigest: digest))
        XCTAssertEqual(SpeechAudioCache.audio(forDigest: digest), audio)
        XCTAssertFalse(SpeechAudioCache.hasAudio(forDigest: SpeechAudioCache.digest(of: "Otro.", language: "es")))

        // Only the digest names the file: no raw source text on disk.
        // Passage playback stores to the ephemeral store by default, and
        // the prepared store stays empty.
        let names = try FileManager.default.contentsOfDirectory(
            atPath: SpeechAudioCache.ephemeralDirectory.path
        )
        XCTAssertEqual(names, ["\(digest).mp3"])
        XCTAssertFalse(names.first!.contains("Fragmento"))
        XCTAssertEqual(
            (try? FileManager.default.contentsOfDirectory(atPath: SpeechAudioCache.preparedDirectory.path)) ?? [],
            [],
            "A plain store must not write into the prepared whole-book store."
        )
    }

    func testEvictionKeepsTheCacheBounded() throws {
        SpeechAudioCache.byteLimit = 16
        let old = SpeechAudioCache.digest(of: "viejo", language: "es")
        let keep = SpeechAudioCache.digest(of: "nuevo", language: "es")
        try SpeechAudioCache.store(Data(repeating: 1, count: 12), digest: old)
        // Age the first file so eviction removes it before the newer one.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -60)],
            ofItemAtPath: SpeechAudioCache.fileURL(forDigest: old, in: .ephemeral).path
        )
        try SpeechAudioCache.store(Data(repeating: 2, count: 12), digest: keep)

        XCTAssertNil(SpeechAudioCache.audio(forDigest: old), "The oldest chunk should have been evicted.")
        XCTAssertNotNil(SpeechAudioCache.audio(forDigest: keep), "The newest chunk survived eviction.")
    }

    func testRemoveDigestsAndClearAll() throws {
        let first = SpeechAudioCache.digest(of: "uno", language: "es")
        let second = SpeechAudioCache.digest(of: "dos", language: "es")
        try SpeechAudioCache.store(Data([1]), digest: first)
        try SpeechAudioCache.store(Data([2]), digest: second)

        SpeechAudioCache.remove(digests: [first])
        XCTAssertNil(SpeechAudioCache.audio(forDigest: first))
        XCTAssertNotNil(SpeechAudioCache.audio(forDigest: second))

        SpeechAudioCache.clearAll()
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 0)
        XCTAssertNil(SpeechAudioCache.audio(forDigest: second))
    }

    func testSentenceAwareChunkingKeepsSentencesWholeAndWithinTheLimit() {
        let sentence = "Esta oración es suficientemente larga para el ensayo."
        let text = Array(repeating: sentence, count: 80).joined(separator: " ")
        let chunks = SpeechChunker.chunks(text)

        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { $0.utf16.count <= SpeechChunker.deepgramLimit })
        // Every sentence ends with its punctuation: no sentence was split
        // across two requests.
        XCTAssertTrue(chunks.dropLast().allSatisfy { $0.hasSuffix(".") })
        XCTAssertEqual(
            chunks.flatMap { $0.split(whereSeparator: { $0.isWhitespace }) },
            text.split(whereSeparator: { $0.isWhitespace })
        )

        // A single sentence longer than the limit still falls back to a
        // word-level split that never exceeds the limit.
        let giant = Array(repeating: "palabra", count: 900).joined(separator: " ")
        let giantChunks = SpeechChunker.chunks(giant)
        XCTAssertGreaterThan(giantChunks.count, 1)
        XCTAssertTrue(giantChunks.allSatisfy { $0.utf16.count <= SpeechChunker.deepgramLimit })
        XCTAssertEqual(
            giantChunks.flatMap { $0.split(whereSeparator: { $0.isWhitespace }) },
            giant.split(whereSeparator: { $0.isWhitespace })
        )
    }
}
