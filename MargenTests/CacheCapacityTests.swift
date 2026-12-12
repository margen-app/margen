import CoreData
import XCTest
@testable import Margen

/// Attempt-04 cache-capacity regressions. The ephemeral passage-replay
/// store and the prepared whole-book store are separate: the ephemeral LRU
/// bound must never evict explicitly prepared audio, reads and cleanup must
/// cover both stores consistently, and a storage write failure must stop
/// cleanly without a request loop.
@MainActor
final class CacheCapacityTests: XCTestCase {
    private var originalDirectory: URL?
    private var originalByteLimit: Int!
    private var cacheDirectory: URL!

    override func setUpWithError() throws {
        originalDirectory = SpeechAudioCache.directoryOverride
        originalByteLimit = SpeechAudioCache.byteLimit
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CacheCapacityTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        SpeechAudioCache.directoryOverride = cacheDirectory
    }

    override func tearDownWithError() throws {
        SpeechAudioCache.directoryOverride = originalDirectory
        SpeechAudioCache.byteLimit = originalByteLimit
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    // MARK: - Store helpers

    private func makeStore() async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(storeURL: nil, inMemory: true)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    private func removeStores(from container: NSPersistentContainer) throws {
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
    }

    /// A document whose non-image paragraphs each produce exactly one
    /// playback chunk: short, distinct sentences.
    private func makeDocument(
        title: String,
        paragraphTexts: [String],
        in context: NSManagedObjectContext
    ) throws -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = title
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        for (index, text) in paragraphTexts.enumerated() {
            let paragraph = ReadingParagraph(context: context)
            paragraph.id = StableIdentifier.make(documentID: document.id, key: "p-\(index)")
            paragraph.position = Int64(index)
            paragraph.text = text
            paragraph.sectionIndex = 0
            paragraph.sectionTitle = title
            paragraph.orderInSection = Int64(index)
            paragraph.document = document
        }
        try context.save()
        return document
    }

    private func makeManifest(
        for document: ReadingDocument,
        plan: [BookAudioPreparation.PlannedChunk],
        state: PreparedAudioChunk.State,
        in context: NSManagedObjectContext
    ) throws -> [PreparedAudioChunk] {
        var records: [PreparedAudioChunk] = []
        for (index, chunk) in plan.enumerated() {
            let record = PreparedAudioChunk(context: context)
            record.id = UUID()
            record.chunkIndex = Int64(index)
            record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.stateRaw = state.rawValue
            if state == .ready { record.byteCount = 1 }
            record.document = document
            records.append(record)
        }
        return records
    }

    private func manifestRecords(
        for documentID: UUID,
        in context: NSManagedObjectContext
    ) throws -> [PreparedAudioChunk] {
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.predicate = NSPredicate(format: "document.id == %@", documentID as CVarArg)
        request.sortDescriptors = [NSSortDescriptor(key: "chunkIndex", ascending: true)]
        return try XCTUnwrap(try context.fetch(request))
    }

    // MARK: - Prepared book larger than the ephemeral bound

    func testPreparedBookExceedingEphemeralLimitKeepsEveryChunkReady() async throws {
        // The whole prepared book (8 × 6 = 48 bytes) exceeds the ephemeral
        // bound deliberately: this is the smallest reproduction of a book
        // whose audio outgrows the old single 128 MB store.
        SpeechAudioCache.byteLimit = 24
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(
            title: "Capacidad",
            paragraphTexts: (0..<8).map { "Fragmento distinto número \($0) del libro ensayado." },
            in: context
        )
        let preparation = BookAudioPreparation()
        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        XCTAssertEqual(plan.count, 8, "The fixture must yield one chunk per paragraph.")

        // The queue's durable-write step, chunk by chunk, with the per-chunk
        // counts publish the real queue performs. Under the old single-store
        // LRU, each store here evicted an earlier chunk, counts() demoted it
        // back to pending, and the queue re-requested it forever.
        let audio = Data([0x49, 0x44, 0x33, 0x04, 0x05, 0x06])
        var records: [PreparedAudioChunk] = []
        for (index, chunk) in plan.enumerated() {
            let record = PreparedAudioChunk(context: context)
            record.id = UUID()
            record.chunkIndex = Int64(index)
            record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.stateRaw = PreparedAudioChunk.State.pending.rawValue
            record.document = document
            records.append(record)

            XCTAssertTrue(
                preparation.applyFetchedChunk(record, data: audio, digest: record.digestHex, context: context),
                "The prepared store must accept the chunk without evicting anything."
            )
            let midRun = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
            XCTAssertEqual(midRun.pending, 0, "A stored chunk must stay ready while the rest prepare.")
            XCTAssertEqual(midRun.ready, index + 1)
            XCTAssertEqual(midRun.failed, 0)
        }
        try context.save()

        // Passage playbacks in parallel fill the ephemeral store: it evicts
        // within its bound while the prepared book stays complete.
        var ephemeralDigests: [String] = []
        for playIndex in 0..<12 {
            let digest = SpeechAudioCache.digest(of: "pasaje efímero \(playIndex)", language: "es")
            ephemeralDigests.append(digest)
            try SpeechAudioCache.store(Data(repeating: UInt8(playIndex + 1), count: 6), digest: digest)
        }
        XCTAssertLessThanOrEqual(
            SpeechAudioCache.ephemeralByteCount(),
            SpeechAudioCache.byteLimit,
            "The ephemeral store must still obey its LRU bound."
        )
        XCTAssertNil(
            SpeechAudioCache.audio(forDigest: ephemeralDigests.first!),
            "The fixture must actually evict an ephemeral entry, not just fit."
        )
        XCTAssertGreaterThan(
            SpeechAudioCache.preparedByteCount(),
            SpeechAudioCache.byteLimit,
            "The prepared book must exceed the ephemeral bound in this fixture."
        )

        // Everything prepared remains available without any re-request. The
        // manifest stays all-ready, so a resumed queue would find no pending
        // chunk and perform zero requests, and every passage plays from the
        // cache.
        preparation.syncManifest(planned: plan, document: document, context: context)
        let finished = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
        XCTAssertEqual(finished.ready, plan.count)
        XCTAssertEqual(finished.pending, 0)
        XCTAssertEqual(finished.failed, 0)
        XCTAssertFalse(BookAudioPreparation.offersContinue(finished))
        for record in records {
            XCTAssertTrue(SpeechAudioCache.hasPreparedAudio(forDigest: record.digestHex))
            XCTAssertTrue(SpeechAudioCache.hasAudio(forDigest: record.digestHex))
            XCTAssertEqual(SpeechAudioCache.audio(forDigest: record.digestHex), audio)
        }
        try removeStores(from: container)
    }

    // MARK: - Ephemeral store keeps its LRU behavior

    func testEphemeralPassagesStillEvictLeastRecentlyUsed() throws {
        SpeechAudioCache.byteLimit = 24
        let old = SpeechAudioCache.digest(of: "pasaje antiguo", language: "es")
        let recent = SpeechAudioCache.digest(of: "pasaje reciente", language: "es")
        let fresh = SpeechAudioCache.digest(of: "pasaje nuevo", language: "es")

        try SpeechAudioCache.store(Data(repeating: 1, count: 12), digest: old)
        try SpeechAudioCache.store(Data(repeating: 2, count: 12), digest: recent)
        // Reading the old passage refreshes its recency: eviction follows
        // least-recently-used, not insertion order.
        XCTAssertEqual(SpeechAudioCache.audio(forDigest: old), Data(repeating: 1, count: 12))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -60)],
            ofItemAtPath: SpeechAudioCache.fileURL(forDigest: recent, in: .ephemeral).path
        )
        // A third passage exceeds the bound: the least recently used entry
        // goes first.
        try SpeechAudioCache.store(Data(repeating: 3, count: 12), digest: fresh)

        XCTAssertNil(SpeechAudioCache.audio(forDigest: recent), "The untouched middle entry is evicted first.")
        XCTAssertNotNil(SpeechAudioCache.audio(forDigest: old), "The read passage survives: LRU, not FIFO.")
        XCTAssertNotNil(SpeechAudioCache.audio(forDigest: fresh))
        XCTAssertEqual(SpeechAudioCache.ephemeralByteCount(), 24)
        XCTAssertEqual(SpeechAudioCache.preparedByteCount(), 0)
    }

    // MARK: - Reads, removal, and clearing cover both stores

    func testReadHasRemoveAndClearCoverBothStores() throws {
        let preparedDigest = SpeechAudioCache.digest(of: "pasaje preparado", language: "es")
        let ephemeralDigest = SpeechAudioCache.digest(of: "pasaje efímero", language: "es")
        try SpeechAudioCache.store(Data([1, 2, 3]), digest: preparedDigest, retention: .prepared)
        try SpeechAudioCache.store(Data([4, 5]), digest: ephemeralDigest)

        // Playback reads serve either store.
        XCTAssertTrue(SpeechAudioCache.hasAudio(forDigest: preparedDigest))
        XCTAssertEqual(SpeechAudioCache.audio(forDigest: preparedDigest), Data([1, 2, 3]))
        XCTAssertTrue(SpeechAudioCache.hasAudio(forDigest: ephemeralDigest))
        XCTAssertEqual(SpeechAudioCache.audio(forDigest: ephemeralDigest), Data([4, 5]))
        // Manifest truth is the prepared store alone: an ephemeral replay
        // copy never keeps a manifest record ready.
        XCTAssertTrue(SpeechAudioCache.hasPreparedAudio(forDigest: preparedDigest))
        XCTAssertFalse(SpeechAudioCache.hasPreparedAudio(forDigest: ephemeralDigest))
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 5)

        // Document cleanup removes both tiers in one call.
        SpeechAudioCache.remove(digests: [preparedDigest, ephemeralDigest])
        XCTAssertNil(SpeechAudioCache.audio(forDigest: preparedDigest))
        XCTAssertNil(SpeechAudioCache.audio(forDigest: ephemeralDigest))
        XCTAssertFalse(SpeechAudioCache.hasPreparedAudio(forDigest: preparedDigest))
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 0)

        // The settings clear-cache action empties both stores at once.
        try SpeechAudioCache.store(Data([1]), digest: preparedDigest, retention: .prepared)
        try SpeechAudioCache.store(Data([2]), digest: ephemeralDigest)
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 2)
        SpeechAudioCache.clearAll()
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 0)
        XCTAssertEqual(SpeechAudioCache.ephemeralByteCount(), 0)
        XCTAssertEqual(SpeechAudioCache.preparedByteCount(), 0)
        XCTAssertNil(SpeechAudioCache.audio(forDigest: preparedDigest))
        XCTAssertNil(SpeechAudioCache.audio(forDigest: ephemeralDigest))
    }

    // MARK: - Document deletion cleans both tiers and reconciles others

    func testDeleteDocumentCleansBothTiersAndReconcilesOtherManifests() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let sharedSentence = "El mapa compartido señala la misma costa en ambos libros."
        let documentA = try makeDocument(
            title: "Tomo uno",
            paragraphTexts: [sharedSentence, "El primer tomo añade una nota propia de su lector."],
            in: context
        )
        let documentB = try makeDocument(
            title: "Tomo dos",
            paragraphTexts: [sharedSentence, "El segundo volumen guarda una cita distinta para su lector."],
            in: context
        )
        let planA = BookAudioPreparation.planChunks(for: documentA, in: context)
        let planB = BookAudioPreparation.planChunks(for: documentB, in: context)
        XCTAssertEqual(planA.count, 2, "Each fixture paragraph must yield exactly one chunk.")
        XCTAssertEqual(planB.count, 2)
        let sharedDigest = SpeechAudioCache.digest(
            of: planA[0].text, language: planA[0].language
        )
        XCTAssertEqual(
            sharedDigest,
            SpeechAudioCache.digest(of: planB[0].text, language: planB[0].language),
            "The identical passage must be one content-addressed entry for both documents."
        )

        // Storage before deletion: the shared passage is prepared for both
        // books and was also played on demand; book A's own chunk exists in
        // both tiers; book B's own chunk is prepared only.
        try SpeechAudioCache.store(Data([1]), digest: sharedDigest, retention: .prepared)
        try SpeechAudioCache.store(Data([2]), digest: sharedDigest)
        let uniqueADigest = SpeechAudioCache.digest(of: planA[1].text, language: planA[1].language)
        let uniqueBDigest = SpeechAudioCache.digest(of: planB[1].text, language: planB[1].language)
        try SpeechAudioCache.store(Data([3]), digest: uniqueADigest, retention: .prepared)
        try SpeechAudioCache.store(Data([4]), digest: uniqueADigest)
        try SpeechAudioCache.store(Data([5]), digest: uniqueBDigest, retention: .prepared)
        _ = try makeManifest(for: documentA, plan: planA, state: .ready, in: context)
        _ = try makeManifest(for: documentB, plan: planB, state: .ready, in: context)
        let documentAID = documentA.id
        try context.save()

        // Deleting document A, mirroring performDeletion: the manifest
        // cascades away, the document's digests are removed from both
        // stores, and the other documents' manifests are reconciled.
        let digestsA = LibraryViewController.audioDigests(document: documentA, in: context)
        XCTAssertTrue(digestsA.contains(sharedDigest))
        XCTAssertTrue(digestsA.contains(uniqueADigest))
        XCTAssertFalse(digestsA.contains(uniqueBDigest), "Deletion must not touch the other book's own chunks.")
        let outcome = await DocumentRemoval.perform(documentA.objectID, in: context)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertTrue(try manifestRecords(for: documentAID, in: context).isEmpty)

        // Both tiers of A's digests are gone.
        XCTAssertNil(SpeechAudioCache.audio(forDigest: sharedDigest))
        XCTAssertFalse(SpeechAudioCache.hasPreparedAudio(forDigest: sharedDigest))
        XCTAssertNil(SpeechAudioCache.audio(forDigest: uniqueADigest))
        // B's own prepared chunk survives untouched.
        XCTAssertTrue(SpeechAudioCache.hasPreparedAudio(forDigest: uniqueBDigest))
        XCTAssertEqual(SpeechAudioCache.audio(forDigest: uniqueBDigest), Data([5]))

        // B's manifest tells the truth: the shared chunk lost its prepared
        // file and returns to pending (re-requested only through B's own
        // consented queue), while B's own chunk stays ready.
        let recordsB = try manifestRecords(for: documentB.id, in: context)
        XCTAssertEqual(recordsB[0].digestHex, sharedDigest)
        XCTAssertEqual(recordsB[0].state, .pending, "The shared entry's loss must demote B's shared record.")
        XCTAssertEqual(recordsB[0].byteCount, 0)
        XCTAssertEqual(recordsB[1].digestHex, uniqueBDigest)
        XCTAssertEqual(recordsB[1].state, .ready)
        let countsB = try XCTUnwrap(
            BookAudioPreparation().counts(documentID: documentB.id, context: context)
        )
        XCTAssertEqual(countsB.ready, 1)
        XCTAssertEqual(countsB.pending, 1)
        XCTAssertTrue(BookAudioPreparation.offersContinue(countsB))
        try removeStores(from: container)
    }

    // MARK: - Clear-all resets every manifest

    func testClearAllResetsEveryDocumentManifestAndEmptiesBothStores() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let documentC = try makeDocument(
            title: "Libro claro",
            paragraphTexts: ["Primer fragmento del libro claro entero.", "Segundo fragmento del libro claro entero."],
            in: context
        )
        let documentD = try makeDocument(
            title: "Otro libro",
            paragraphTexts: ["Primer fragmento del otro libro entero.", "Segundo fragmento del otro libro entero."],
            in: context
        )
        let planC = BookAudioPreparation.planChunks(for: documentC, in: context)
        let planD = BookAudioPreparation.planChunks(for: documentD, in: context)
        var recordsC = try makeManifest(for: documentC, plan: planC, state: .ready, in: context)
        var recordsD = try makeManifest(for: documentD, plan: planD, state: .ready, in: context)
        try context.save()
        for record in recordsC + recordsD {
            try SpeechAudioCache.store(Data([1, 2, 3]), digest: record.digestHex, retention: .prepared)
        }
        // One passage was also played on demand into the ephemeral store.
        try SpeechAudioCache.store(Data([9]), digest: recordsC[0].digestHex)
        XCTAssertGreaterThan(SpeechAudioCache.totalByteCount(), 0)

        SpeechAudioCache.clearAll()
        BookAudioPreparation.reconcileMissingCachedAudio(context: context)

        // Both stores are empty and no manifest anywhere claims ready audio.
        XCTAssertEqual(SpeechAudioCache.totalByteCount(), 0)
        XCTAssertEqual(SpeechAudioCache.ephemeralByteCount(), 0)
        XCTAssertEqual(SpeechAudioCache.preparedByteCount(), 0)
        recordsC = try manifestRecords(for: documentC.id, in: context)
        recordsD = try manifestRecords(for: documentD.id, in: context)
        for record in recordsC + recordsD {
            XCTAssertEqual(record.state, .pending, "A cleared cache must leave no ready record.")
            XCTAssertEqual(record.byteCount, 0)
            XCTAssertNil(record.errorText)
        }
        let countsC = try XCTUnwrap(
            BookAudioPreparation().counts(documentID: documentC.id, context: context)
        )
        XCTAssertTrue(BookAudioPreparation.offersContinue(countsC), "Continue regenerates through the consented queue.")
        try removeStores(from: container)
    }

    // MARK: - Storage failure stops cleanly

    func testStorageWriteFailureStopsCleanlyWithoutRequestLoop() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(
            title: "Disco lleno",
            paragraphTexts: ["Primer fragmento sobre el disco lleno.", "Segundo fragmento sobre el disco lleno."],
            in: context
        )
        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        let preparation = BookAudioPreparation()

        // A cache root that cannot be created: its parent is a regular
        // file, so every prepared-store write fails.
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("CapacityBlocker-\(UUID().uuidString)")
        try Data([0x01]).write(to: blocker)
        SpeechAudioCache.directoryOverride = blocker.appendingPathComponent("AudioCache", isDirectory: true)
        defer {
            SpeechAudioCache.directoryOverride = cacheDirectory
            try? FileManager.default.removeItem(at: blocker)
        }

        var records: [PreparedAudioChunk] = []
        let audio = Data([0x49, 0x44, 0x33])
        for (index, chunk) in plan.enumerated() {
            let record = PreparedAudioChunk(context: context)
            record.id = UUID()
            record.chunkIndex = Int64(index)
            record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.stateRaw = PreparedAudioChunk.State.pending.rawValue
            record.document = document
            records.append(record)

            // The durable write fails: the chunk is marked failed with its
            // cause and never claims ready.
            XCTAssertFalse(
                preparation.applyFetchedChunk(record, data: audio, digest: record.digestHex, context: context)
            )
            XCTAssertEqual(record.state, .failed)
            XCTAssertEqual(record.errorText, "No se pudo guardar el audio en este iPhone.")
            XCTAssertEqual(record.byteCount, 0)
        }
        try context.save()

        // No request loop: failed chunks are not pending, so a resumed
        // queue would find nothing to fetch and the failure breaker stops
        // the run. Repeated manifest syncs and counts keep the states
        // stable instead of demoting and re-requesting forever.
        for _ in 0..<2 {
            preparation.syncManifest(planned: plan, document: document, context: context)
            let progress = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
            XCTAssertEqual(progress.failed, plan.count)
            XCTAssertEqual(progress.pending, 0, "Failed chunks must not re-enter the fetch queue by themselves.")
            XCTAssertEqual(progress.ready, 0)
            XCTAssertFalse(BookAudioPreparation.offersContinue(progress))
            XCTAssertEqual(progress.lastError, "No se pudo guardar el audio en este iPhone.")
        }
        for record in try manifestRecords(for: document.id, in: context) {
            XCTAssertEqual(record.state, .failed)
        }
        try removeStores(from: container)
    }
}
