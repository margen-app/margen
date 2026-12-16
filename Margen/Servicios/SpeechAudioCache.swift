import CryptoKit
import Foundation

/// App-private local cache for successfully received Deepgram audio chunks.
/// Files are keyed by a SHA-256 digest of the exact chunk text together with
/// the language, output encoding, and cache schema version, so replay and
/// prepared-book playback reuse audio without paying for synthesis again.
/// No raw source text is ever written to the cache: a file name is a digest
/// and nothing else.
///
/// Two separate stores live under one cache root:
///
/// - **Ephemeral** (`.ephemeral`): passage-replay audio received during
///   per-passage playback. It is bounded by `byteLimit` and evicts its
///   least-recently-used files first.
/// - **Prepared** (`.prepared`): whole-book audio the reader explicitly
///   opted into. It is never evicted to make room — not by the ephemeral
///   bound and not by its own traffic — so preparing a book larger than the
///   ephemeral bound still makes finite progress and never re-requests its
///   own ready chunks. Prepared audio stays available until the reader
///   deletes the prepared audio or its document, clears the audio cache in
///   settings, or a storage write fails.
///
/// Reads (`audio`, `hasAudio`) serve either store, so a prepared passage
/// plays from the cache even after its ephemeral copy was evicted. Writes
/// choose their store explicitly; document deletion and clear-all remove
/// both.
///
/// The server chooses the Deepgram voice/model from the requested language
/// (the response body is audio only), so the language is part of the key and
/// any voice/model or encoding change is handled by bumping
/// `schemaVersion`, which invalidates every cached file at once.
enum SpeechAudioCache {
    /// Bump when the server voice/model mapping, the output encoding, or the
    /// digest composition changes, so stale audio is never replayed.
    static let schemaVersion = "speech-cache-v1"
    /// Upper bound for the **ephemeral** passage-replay store only.
    /// Exceeding it evicts that store's least-recently-used files first.
    /// Prepared-book audio is never evicted by this bound. Tests lower this
    /// to exercise eviction with tiny files.
    static var byteLimit = 128 * 1_024 * 1_024
    static let fileExtension = "mp3"

    /// Which store a chunk belongs to. The retention is an explicit choice
    /// at every write: passage playback always stores ephemeral, and only
    /// the consented whole-book queue stores prepared.
    enum Retention {
        /// Passage-replay audio from per-passage playback, bounded by
        /// `byteLimit` with least-recently-used eviction.
        case ephemeral
        /// Whole-book audio from the explicit preparation opt-in. Kept on
        /// the device until deleted, cleared, or a storage write fails;
        /// never evicted.
        case prepared
    }

    /// Tests point this at a temporary directory; production code leaves it
    /// nil and uses the app-private Application Support folder.
    nonisolated(unsafe) static var directoryOverride: URL?

    private static let queue = DispatchQueue(label: "app.margen.SpeechAudioCache")

    /// The cache root holding both stores.
    static var directory: URL {
        if let directoryOverride { return directoryOverride }
        return DocumentStorage.rootDirectory
            .appendingPathComponent("AudioCache", isDirectory: true)
    }

    /// The bounded, evictable passage-replay store.
    static var ephemeralDirectory: URL {
        directory.appendingPathComponent("Ephemeral", isDirectory: true)
    }

    /// The prepared whole-book store; never evicted.
    static var preparedDirectory: URL {
        directory.appendingPathComponent("Prepared", isDirectory: true)
    }

    private static func storeDirectory(for retention: Retention) -> URL {
        switch retention {
        case .ephemeral: return ephemeralDirectory
        case .prepared: return preparedDirectory
        }
    }

    // MARK: - Keys

    /// Digest key for one chunk: schema version, encoding, language, and the
    /// exact chunk text. The text itself is never stored.
    static func digest(of text: String, language: String) -> String {
        let composed = "\(schemaVersion)|mp3|\(language)|\(text)"
        let digest = SHA256.hash(data: Data(composed.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func fileURL(forDigest digest: String, in retention: Retention) -> URL {
        storeDirectory(for: retention).appendingPathComponent("\(digest).\(fileExtension)")
    }

    // MARK: - Read and write

    /// Cached audio for a digest, from either store, or nil. A hit in the
    /// ephemeral store touches the file date so eviction keeps recently
    /// used chunks; the prepared store has no eviction, so its date is not
    /// bookkeeping.
    static func audio(forDigest digest: String) -> Data? {
        queue.sync {
            if let prepared = readLocked(
                fileURL(forDigest: digest, in: .prepared),
                touchRecency: false
            ) {
                return prepared
            }
            return readLocked(fileURL(forDigest: digest, in: .ephemeral), touchRecency: true)
        }
    }

    /// True when either store holds the digest, so playback needs no
    /// request. A manifest/cache probe touches metadata only; it must not
    /// read audio bytes into memory or update LRU recency as if every
    /// chunk had been played.
    static func hasAudio(forDigest digest: String) -> Bool {
        queue.sync {
            hasFileLocked(fileURL(forDigest: digest, in: .prepared))
                || hasFileLocked(fileURL(forDigest: digest, in: .ephemeral))
        }
    }

    /// True only when the **prepared** store holds the digest. The
    /// prepared-audio manifest's ready state describes exactly this: its
    /// prepared file on this device. An ephemeral replay copy never keeps a
    /// manifest record ready.
    static func hasPreparedAudio(forDigest digest: String) -> Bool {
        queue.sync {
            hasFileLocked(fileURL(forDigest: digest, in: .prepared))
        }
    }

    private static func readLocked(_ url: URL, touchRecency: Bool) -> Data? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        if touchRecency {
            try? FileManager.default.setAttributes(
                [.modificationDate: Date()],
                ofItemAtPath: url.path
            )
        }
        return data
    }

    private static func hasFileLocked(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? Int,
              size > 0
        else { return false }
        return true
    }

    /// Stores one successful chunk in the store its retention names.
    /// Atomic write: an interrupted store can never corrupt a completed
    /// chunk file. Ephemeral stores evict within `byteLimit`; prepared
    /// stores never evict, so a full disk surfaces as a thrown error the
    /// caller reports, instead of silently discarding earlier chunks.
    static func store(_ data: Data, digest: String, retention: Retention = .ephemeral) throws {
        guard !data.isEmpty else { return }
        try queue.sync {
            let fileManager = FileManager.default
            try fileManager.createDirectory(
                at: storeDirectory(for: retention),
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL(forDigest: digest, in: retention), options: .atomic)
            if retention == .ephemeral {
                evictEphemeralIfNeededLocked()
            }
        }
    }

    /// Removes the cached files for a list of digests from **both** stores —
    /// after a document was deleted, for example, whose prepared chunks and
    /// on-demand passage chunks must both go. Files are content-addressed,
    /// so a digest shared with another document's identical passage removes
    /// one shared entry: the other document simply misses the cache next
    /// time and re-requests through its own consent path. Nothing but these
    /// digest-named files is touched.
    static func remove(digests: [String]) {
        queue.sync {
            let fileManager = FileManager.default
            for digest in digests {
                try? fileManager.removeItem(at: fileURL(forDigest: digest, in: .prepared))
                try? fileManager.removeItem(at: fileURL(forDigest: digest, in: .ephemeral))
            }
        }
    }

    /// Removes every cached audio file in both stores. Called only from the
    /// reader's explicit clear-cache action in settings; the caller
    /// reconciles prepared-audio manifests afterwards so no manifest keeps
    /// claiming audio that is no longer on the device.
    static func clearAll() {
        queue.sync {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Bytes cached across both stores.
    static func totalByteCount() -> Int {
        queue.sync {
            entriesLocked(in: ephemeralDirectory).reduce(0) { $0 + $1.size }
                + entriesLocked(in: preparedDirectory).reduce(0) { $0 + $1.size }
        }
    }

    /// Bytes cached in the ephemeral passage-replay store alone.
    static func ephemeralByteCount() -> Int {
        queue.sync {
            entriesLocked(in: ephemeralDirectory).reduce(0) { $0 + $1.size }
        }
    }

    /// Bytes cached in the prepared whole-book store alone.
    static func preparedByteCount() -> Int {
        queue.sync {
            entriesLocked(in: preparedDirectory).reduce(0) { $0 + $1.size }
        }
    }

    // MARK: - Eviction

    private struct Entry {
        let url: URL
        let size: Int
        let modified: Date
    }

    private static func entriesLocked(in directory: URL) -> [Entry] {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else {
            return []
        }
        return names.compactMap { name in
            guard name.hasSuffix(".\(fileExtension)") else { return nil }
            let url = directory.appendingPathComponent(name)
            guard let values = try? fileManager.attributesOfItem(atPath: url.path),
                  let size = values[.size] as? Int,
                  let modified = values[.modificationDate] as? Date
            else { return nil }
            return Entry(url: url, size: size, modified: modified)
        }
    }

    /// Deletes the ephemeral store's oldest-touched files until it fits its
    /// bound. The prepared store is never touched: whole-book audio must
    /// stay complete so its queue never re-requests a chunk it already
    /// stored. The caller holds the queue.
    private static func evictEphemeralIfNeededLocked() {
        var entries = entriesLocked(in: ephemeralDirectory)
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > byteLimit else { return }
        entries.sort { $0.modified < $1.modified }
        for entry in entries {
            guard total > byteLimit else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}
