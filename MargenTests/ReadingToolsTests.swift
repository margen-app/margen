import CoreData
import XCTest
@testable import Margen

/// Bookmarks, highlights and notes: stable anchors, persistence across
/// relaunch, block-local rendering ranges, the prepared-audio manifest, and
/// migration from a v2 store to the reading-tools model.
final class ReadingToolsTests: XCTestCase {
    // MARK: - Store helpers

    @MainActor
    private func makeStore(storeURL: URL? = nil, model: NSManagedObjectModel? = nil) async throws -> NSPersistentContainer {
        let container: NSPersistentContainer
        if let model {
            container = NSPersistentContainer(name: "Margen", managedObjectModel: model)
            let description = NSPersistentStoreDescription()
            description.url = storeURL
            container.persistentStoreDescriptions = [description]
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                container.loadPersistentStores { _, error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            }
        } else {
            container = Persistence.makeContainer(storeURL: storeURL)
            try await Persistence.load(container)
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    @MainActor
    private func makeDocumentWithParagraphs(in context: NSManagedObjectContext) throws -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Herramientas"
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        let texts = [
            "La fotosíntesis convierte la luz en energía química.",
            "El oxígeno se libera durante el proceso y la planta crece.",
            "Los bosques regulan el ciclo del agua de la región.",
        ]
        for (index, text) in texts.enumerated() {
            let paragraph = ReadingParagraph(context: context)
            paragraph.id = StableIdentifier.make(documentID: document.id, key: "p-\(index)")
            paragraph.position = Int64(index)
            paragraph.text = text
            paragraph.sectionIndex = 0
            paragraph.sectionTitle = "Herramientas"
            paragraph.orderInSection = Int64(index)
            paragraph.document = document
        }
        try context.save()
        return document
    }

    // MARK: - Bookmarks

    @MainActor
    func testBookmarkPersistsWithStableAnchorAndNavigatesBack() async throws {
        let fixture = try SQLiteTestFixture(label: "Bookmarks")
        defer { fixture.cleanUp() }

        var paragraphID = UUID()
        var documentID = UUID()
        do {
            let container = try await makeStore(storeURL: fixture.storeURL)
            fixture.track(container.viewContext)
            let document = try makeDocumentWithParagraphs(in: container.viewContext)
            documentID = document.id
            let store = AnnotationsStore()
            store.start(context: container.viewContext, documentID: document.id)
            let paragraph = document.orderedParagraphs[1]
            paragraphID = paragraph.id

            let bookmark = try XCTUnwrap(store.addBookmark(
                document: document,
                sectionIndex: 0,
                sectionTitle: "Herramientas",
                paragraphID: paragraph.id,
                blockIndex: 2,
                label: nil
            ))
            XCTAssertEqual(bookmark.paragraphID, paragraph.id)
            XCTAssertTrue(store.isBookmarked(paragraphID: paragraph.id, blockIndex: 2))
            // The same location is not bookmarked twice.
            XCTAssertNil(try store.addBookmark(
                document: document,
                sectionIndex: 0,
                sectionTitle: "Herramientas",
                paragraphID: paragraph.id,
                blockIndex: 2,
                label: nil
            ))
            try container.viewContext.save()
            try fixture.closeStore()
        }

        // Reopen: the bookmark routes back to the same paragraph and block.
        let reopened = try await makeStore(storeURL: fixture.storeURL)
        let context = reopened.viewContext
        fixture.track(context)
        let request = NSFetchRequest<ReaderBookmark>(entityName: "ReaderBookmark")
        let bookmark = try XCTUnwrap(try context.fetch(request).first)
        XCTAssertEqual(bookmark.paragraphID, paragraphID)
        XCTAssertEqual(bookmark.blockIndex, 2)
        XCTAssertEqual(bookmark.document?.id, documentID)

        let paragraphRequest = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        paragraphRequest.predicate = NSPredicate(format: "id == %@", paragraphID as CVarArg)
        let routed = try XCTUnwrap(try context.fetch(paragraphRequest).first)
        XCTAssertEqual(routed.text, "El oxígeno se libera durante el proceso y la planta crece.")

        let store = AnnotationsStore()
        store.start(context: context, documentID: documentID)
        XCTAssertTrue(store.isBookmarked(paragraphID: paragraphID, blockIndex: 2))
        store.removeBookmark(document: routed.document!, paragraphID: paragraphID, blockIndex: 2)
        XCTAssertFalse(store.isBookmarked(paragraphID: paragraphID, blockIndex: 2))
    }

    // MARK: - Highlights and notes

    @MainActor
    func testHighlightStoresQuotedSourceAndRendersBlockLocalRanges() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocumentWithParagraphs(in: context)
        let store = AnnotationsStore()
        store.start(context: context, documentID: document.id)
        let paragraph = document.orderedParagraphs[0]
        let text = paragraph.text

        let range = NSRange(location: 3, length: 12)
        let annotation = try XCTUnwrap(store.addAnnotation(
            document: document,
            paragraphID: paragraph.id,
            sectionIndex: 0,
            paragraphText: text,
            range: range,
            note: "La idea central."
        ))
        let quoted = try XCTUnwrap(Range(range, in: text).map { String(text[$0]) })
        XCTAssertEqual(annotation.quotedText, quoted, "The annotation must quote the exact source characters.")
        XCTAssertEqual(annotation.paragraphRange, range)
        XCTAssertEqual(annotation.noteText, "La idea central.")

        // The display blocks of this paragraph get block-local ranges.
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: paragraph.id)
        let covering = try XCTUnwrap(blocks.first { block in
            NSIntersectionRange(
                NSRange(location: block.startUTF16, length: block.endUTF16 - block.startUTF16),
                range
            ).length > 0
        })
        let local = store.localRanges(forParagraph: paragraph.id, block: covering, paragraphText: text)
        XCTAssertEqual(local.count, 1)
        XCTAssertEqual(
            local[0].location + covering.startUTF16,
            range.location,
            "The block-local range must map back to the same paragraph characters."
        )

        // An out-of-bounds range is clamped, never stored as garbage.
        let clamped = try store.addAnnotation(
            document: document,
            paragraphID: paragraph.id,
            sectionIndex: 0,
            paragraphText: text,
            range: NSRange(location: text.utf16.count - 2, length: 100),
            note: nil
        )
        XCTAssertNotNil(clamped)
        XCTAssertGreaterThan(clamped!.paragraphRange.length, 0)
        XCTAssertLessThanOrEqual(clamped!.paragraphRange.location + clamped!.paragraphRange.length, text.utf16.count)

        // Removing overlapping marks replaces them instead of stacking.
        store.removeAnnotations(
            document: document,
            paragraphID: paragraph.id,
            overlapping: NSRange(location: 0, length: 20)
        )
        XCTAssertFalse(
            store.hasAnnotation(inParagraph: paragraph.id, overlapping: range),
            "Removing the selected range should remove its highlight."
        )
        XCTAssertEqual(
            store.localRanges(forParagraph: paragraph.id, block: covering, paragraphText: text).count,
            1,
            "The unrelated clamped annotation at the paragraph end must remain."
        )
    }

    // MARK: - Prepared audio manifest

    @MainActor
    func testPreparedAudioManifestPersistsStateAndSurvivesReopen() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioManifest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let storeURL = directory.appendingPathComponent("Margen.sqlite")
        var activeContainer: NSPersistentContainer?
        defer { cleanUpFixture(at: directory, activeContainer: activeContainer) }

        do {
            let container = try await makeStore(storeURL: storeURL)
            activeContainer = container
            let document = try makeDocumentWithParagraphs(in: container.viewContext)
            let chunks = BookAudioPreparation.planChunks(for: document, in: container.viewContext)
            XCTAssertFalse(chunks.isEmpty)
            // Sentence-aware chunks stay under the request limit.
            XCTAssertTrue(chunks.allSatisfy { $0.text.utf16.count <= SpeechChunker.deepgramLimit })

            for (index, chunk) in chunks.enumerated() {
                let record = PreparedAudioChunk(context: container.viewContext)
                record.id = UUID()
                record.chunkIndex = Int64(index)
                record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
                record.stateRaw = index == 0
                    ? PreparedAudioChunk.State.ready.rawValue
                    : PreparedAudioChunk.State.pending.rawValue
                record.byteCount = index == 0 ? 128 : 0
                record.document = document
            }
            document.audioOptInAt = .now
            try container.viewContext.save()
            try removeStores(from: container)
            activeContainer = nil
        }

        let reopened = try await makeStore(storeURL: storeURL)
        activeContainer = reopened
        let context = reopened.viewContext
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let document = try XCTUnwrap(try context.fetch(request).first)
        XCTAssertNotNil(document.audioOptInAt, "The opt-in must survive the relaunch.")

        let chunkRequest = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        chunkRequest.sortDescriptors = [NSSortDescriptor(key: "chunkIndex", ascending: true)]
        let records = try XCTUnwrap(try context.fetch(chunkRequest))
        XCTAssertEqual(records.first?.state, .ready, "Completed chunks stay ready after a relaunch.")
        XCTAssertEqual(records.dropFirst().allSatisfy { $0.state == .pending }, true)

        // Recomputing the plan yields the same digests, so a resume never
        // re-requests a completed chunk.
        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        XCTAssertEqual(plan.count, records.count)
        for (index, chunk) in plan.enumerated() {
            XCTAssertEqual(
                SpeechAudioCache.digest(of: chunk.text, language: chunk.language),
                records[index].digestHex
            )
        }
    }

    // MARK: - v2 migration

    @MainActor
    func testV2StoreMigratesAndKeepsRecordsReadable() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("V2Migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let storeURL = directory.appendingPathComponent("Margen.sqlite")
        var activeContainer: NSPersistentContainer?
        defer { cleanUpFixture(at: directory, activeContainer: activeContainer) }
        let documentID = UUID()
        let paragraphID = UUID()

        // A store written with the exact v2 model (no reading tools).
        do {
            let v2 = try await makeStore(storeURL: storeURL, model: Persistence.makeModelVersion2())
            activeContainer = v2
            let document = ReadingDocument(context: v2.viewContext)
            document.id = documentID
            document.title = "Viejo"
            document.importedAt = .now
            document.originalText = ""
            document.formatRaw = ReadingFormat.txt.rawValue
            document.importStateRaw = ImportState.ready.rawValue
            let paragraph = ReadingParagraph(context: v2.viewContext)
            paragraph.id = paragraphID
            paragraph.position = 0
            paragraph.text = "Texto importado antes de la migración."
            paragraph.sectionIndex = 0
            paragraph.document = document
            let review = ReviewSession(context: v2.viewContext)
            review.id = UUID()
            review.createdAt = .now
            review.sectionIndex = 0
            review.sectionTitle = "Viejo"
            review.firstParagraphID = paragraphID
            review.lastParagraphID = paragraphID
            review.questionsData = try ReviewPayloadCodec.encodeQuestions([])
            review.document = document
            try v2.viewContext.save()
            try removeStores(from: v2)
            activeContainer = nil
        }

        // Opening with the current model migrates additively: old records
        // stay, and the new tools work on the migrated store.
        let migrated = try await makeStore(storeURL: storeURL)
        activeContainer = migrated
        let context = migrated.viewContext
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let document = try XCTUnwrap(try context.fetch(request).first)
        XCTAssertEqual(document.id, documentID)
        XCTAssertEqual(document.orderedParagraphs.map(\.text), ["Texto importado antes de la migración."])
        XCTAssertNil(document.audioOptInAt, "A migrated book has not opted in to whole-book audio.")

        let reviewRequest = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        XCTAssertEqual(try context.fetch(reviewRequest).count, 1, "Saved repasos survive the migration.")

        let store = AnnotationsStore()
        store.start(context: context, documentID: documentID)
        let bookmark = try store.addBookmark(
            document: document,
            sectionIndex: 0,
            sectionTitle: "Viejo",
            paragraphID: paragraphID,
            blockIndex: 0,
            label: nil
        )
        XCTAssertNotNil(bookmark, "The migrated store supports the new bookmark entity.")
    }

    // MARK: - Helpers

    @MainActor
    private func cleanUpFixture(at directory: URL, activeContainer: NSPersistentContainer?) {
        do {
            // Close SQLite before unlinking its files, even when an assertion throws.
            if let activeContainer {
                try removeStores(from: activeContainer)
            }
            try FileManager.default.removeItem(at: directory)
        } catch {
            XCTFail("Could not clean up SQLite fixture at \(directory.lastPathComponent): \(error)")
        }
    }

    @MainActor
    private func removeStores(from container: NSPersistentContainer) throws {
        container.viewContext.reset()
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
    }
}

/// Owns one temporary SQLite directory and the context currently using it.
/// Tests that reopen the file close the first store before tracking the second.
@MainActor
final class SQLiteTestFixture {
    let directory: URL
    var storeURL: URL { directory.appendingPathComponent("Margen.sqlite") }
    private var activeContext: NSManagedObjectContext?

    init(label: String) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func track(_ context: NSManagedObjectContext) {
        precondition(activeContext == nil, "Close the previous SQLite store before opening another.")
        activeContext = context
    }

    func closeStore() throws {
        guard let context = activeContext else { return }
        let coordinator = try XCTUnwrap(context.persistentStoreCoordinator)
        context.reset()
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
        activeContext = nil
    }

    func cleanUp() {
        do {
            try closeStore()
            try FileManager.default.removeItem(at: directory)
        } catch {
            // A store that could not close keeps its files for safe teardown.
            XCTFail("Could not clean up SQLite fixture at \(directory.lastPathComponent): \(error)")
        }
    }
}
