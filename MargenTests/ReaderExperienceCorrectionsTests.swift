import CoreData
import UIKit
import XCTest
@testable import Margen

/// Regressions for the attempt-03 review corrections: paragraph-space
/// selection ranges on later blocks, exact-block bookmark navigation,
/// prepared-audio chunk identity with playback, the Continue offer for
/// stopped preparation, truthful ready state after cache-write failures and
/// eviction, document-scoped cache cleanup, stale annotation hiding, and
/// Line Guide hit-testing against hidden reader-mode surfaces.
@MainActor
final class ReaderExperienceCorrectionsTests: XCTestCase {
    private var originalCacheDirectory: URL?
    private var cacheDirectory: URL!

    override func setUpWithError() throws {
        originalCacheDirectory = SpeechAudioCache.directoryOverride
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ReaderExperienceCorrections-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        SpeechAudioCache.directoryOverride = cacheDirectory
    }

    override func tearDownWithError() throws {
        SpeechAudioCache.directoryOverride = originalCacheDirectory
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    func testMargiUsesDecorativeArtworkForActualReviewOutcomes() throws {
        let artwork = MargiView(context: .reviewPreparation)
        XCTAssertEqual(artwork.context.assetName, "MargiStudying")
        XCTAssertNotNil(try XCTUnwrap(artwork.image).cgImage)
        let studyAsset = try XCTUnwrap(UIImage(named: "MargiStudying"))
        XCTAssertEqual(artwork.image, studyAsset)
        XCTAssertFalse(artwork.isAccessibilityElement)
        XCTAssertTrue(artwork.accessibilityElementsHidden)
        XCTAssertFalse(artwork.isUserInteractionEnabled)
        XCTAssertEqual(artwork.contentMode, .scaleAspectFit)

        artwork.setContext(.reviewResult(hasMistakes: false), animated: false)
        XCTAssertEqual(artwork.context.assetName, "MargiCelebrating")
        XCTAssertNotNil(artwork.image)
        XCTAssertEqual(artwork.image, try XCTUnwrap(UIImage(named: "MargiCelebrating")))

        artwork.setContext(.reviewResult(hasMistakes: true), animated: false)
        XCTAssertEqual(artwork.context.assetName, "MargiEncouraging")
        XCTAssertNotNil(artwork.image)
        XCTAssertEqual(artwork.image, try XCTUnwrap(UIImage(named: "MargiEncouraging")))
    }

    // MARK: - Store helpers

    private func makeStore() async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(storeURL: nil, inMemory: true)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    private func makeDocument(in context: NSManagedObjectContext) throws -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Correcciones"
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        let sentence = "El examen del terreno costero revela capas sedimentarias y fósiles marinos de eras remotas. "
        // Well over two 320-character display blocks, so later blocks and
        // block indexes are meaningful.
        let long = Array(repeating: sentence, count: 20).joined()
        let texts = ["Párrafo corto de apertura.", long]
        for (index, text) in texts.enumerated() {
            let paragraph = ReadingParagraph(context: context)
            paragraph.id = StableIdentifier.make(documentID: document.id, key: "p-\(index)")
            paragraph.position = Int64(index)
            paragraph.text = text
            paragraph.sectionIndex = 0
            paragraph.sectionTitle = "Correcciones"
            paragraph.orderInSection = Int64(index)
            paragraph.document = document
        }
        try context.save()
        return document
    }

    private func removeStores(from container: NSPersistentContainer) throws {
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
    }

    // MARK: - 2. Selection ranges use paragraph space

    func testLaterBlockSelectionMapsToParagraphOffsets() throws {
        let paragraphID = UUID()
        let sentence = "El examen del terreno costero revela capas sedimentarias antiguas. "
        let text = Array(repeating: sentence, count: 30).joined()
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: paragraphID)
        XCTAssertGreaterThanOrEqual(blocks.count, 2, "The fixture must span several display blocks.")

        let later = blocks[1]
        XCTAssertGreaterThan(later.startUTF16, 0)
        let local = NSRange(location: 10, length: 7)
        let mapped = try XCTUnwrap(later.paragraphRange(forBlockRange: local))
        XCTAssertEqual(mapped.location, later.startUTF16 + local.location)
        XCTAssertEqual(mapped.length, local.length)
        // The mapped range reads exactly the characters the reader selected.
        XCTAssertEqual(
            (text as NSString).substring(with: mapped),
            (later.text as NSString).substring(with: local)
        )

        // Degenerate or out-of-block ranges are rejected instead of silently
        // pointing at other characters.
        XCTAssertNil(later.paragraphRange(forBlockRange: NSRange(location: NSNotFound, length: 3)))
        XCTAssertNil(later.paragraphRange(forBlockRange: NSRange(location: -1, length: 3)))
        XCTAssertNil(later.paragraphRange(forBlockRange: NSRange(location: 0, length: 0)))
        XCTAssertNil(later.paragraphRange(
            forBlockRange: NSRange(location: later.text.utf16.count - 1, length: 5)
        ))
    }

    // MARK: - 3. Bookmarks reopen the saved block

    func testBookmarkJumpRestoresExactBlock() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        let longParagraph = try XCTUnwrap(
            document.orderedParagraphs.first { $0.text.utf16.count > 640 }
        )
        let blocks = model.displayBlocks(for: longParagraph)
        XCTAssertGreaterThanOrEqual(blocks.count, 3, "The fixture must span several blocks.")

        // The paragraph-level route keeps its behavior: the first block.
        model.jump(to: longParagraph.id)
        XCTAssertEqual(model.currentParagraphID, longParagraph.id)
        XCTAssertEqual(model.currentBlockID?.index, 0)

        // The bookmark route reopens the exact saved fragment.
        model.jump(to: longParagraph.id, blockIndex: 2)
        XCTAssertEqual(model.currentParagraphID, longParagraph.id)
        XCTAssertEqual(model.currentBlockID?.index, 2)
        XCTAssertEqual(model.currentBlockID?.paragraphID, longParagraph.id)

        // A stale index (the source changed) falls back to the paragraph's
        // first block instead of failing the jump.
        model.jump(to: longParagraph.id, blockIndex: 99)
        XCTAssertEqual(model.currentBlockID?.index, 0)
        try removeStores(from: container)
    }

    // MARK: - 4. Prepared chunks match the playback identity

    func testPreparationPlanMatchesPlaybackChunkIdentity() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)

        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(plan.allSatisfy { $0.text.utf16.count <= SpeechChunker.deepgramLimit })
        let planDigests = Set(plan.map {
            SpeechAudioCache.digest(of: $0.text, language: $0.language)
        })

        // The playback path, derived independently: the reader's display
        // blocks through SpeechChunker.chunks, language detected from the
        // block text. Every chunk a passage would request must already be
        // in the prepared plan, otherwise preparation misses the cache.
        for paragraph in document.orderedParagraphs where paragraph.kind != .image {
            for block in ReadingBlockSegmenter.blocks(for: paragraph.text, paragraphID: paragraph.id) {
                let language = SpeechLanguage.code(for: block.text)
                for chunk in SpeechChunker.chunks(block.text) {
                    let digest = SpeechAudioCache.digest(of: chunk, language: language)
                    XCTAssertTrue(
                        planDigests.contains(digest),
                        "A selected block would miss the prepared cache: \(chunk.prefix(32))…"
                    )
                }
            }
        }

        // With preparation complete, a selected passage in a later block is
        // a full cache hit: playback needs zero network requests.
        let audio = Data([0x49, 0x44, 0x33, 0x04])
        for planned in plan {
            try SpeechAudioCache.store(
                audio,
                digest: SpeechAudioCache.digest(of: planned.text, language: planned.language),
                retention: .prepared
            )
        }
        let longParagraph = try XCTUnwrap(
            document.orderedParagraphs.first { $0.text.utf16.count > 640 }
        )
        let laterBlock = try XCTUnwrap(
            ReadingBlockSegmenter.blocks(for: longParagraph.text, paragraphID: longParagraph.id)
                .last
        )
        for chunk in SpeechChunker.chunks(laterBlock.text) {
            let digest = SpeechAudioCache.digest(
                of: chunk,
                language: SpeechLanguage.code(for: laterBlock.text)
            )
            XCTAssertTrue(
                SpeechAudioCache.hasAudio(forDigest: digest),
                "The prepared passage must play from the cache without a request."
            )
        }
        try removeStores(from: container)
    }

    // MARK: - 5. Continue for paused and relaunch-restored preparation

    func testContinueIsOfferedForPausedAndRelaunchedPreparation() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        document.audioOptInAt = .now

        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        XCTAssertGreaterThan(plan.count, 1)
        // A manifest as a relaunch restores it: one chunk finished, the rest
        // pending, no queue running.
        for (index, chunk) in plan.enumerated() {
            let record = PreparedAudioChunk(context: context)
            record.id = UUID()
            record.chunkIndex = Int64(index)
            record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.stateRaw = index == 0
                ? PreparedAudioChunk.State.ready.rawValue
                : PreparedAudioChunk.State.pending.rawValue
            record.document = document
        }
        try context.save()

        let preparation = BookAudioPreparation()
        let restored = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
        XCTAssertFalse(restored.isRunning, "No queue runs after a relaunch.")
        XCTAssertGreaterThan(restored.pending, 0)
        XCTAssertTrue(
            BookAudioPreparation.offersContinue(restored),
            "A relaunch-restored pending manifest must offer Continue."
        )

        // An explicitly paused queue keeps the offer.
        preparation.pause(documentID: document.id)
        let paused = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
        XCTAssertFalse(paused.isRunning)
        XCTAssertTrue(BookAudioPreparation.offersContinue(paused))

        // Nothing pending, or a queue already running: no Continue.
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        for record in try context.fetch(request) {
            try SpeechAudioCache.store(
                Data([0x49, 0x44, 0x33]),
                digest: record.digestHex,
                retention: .prepared
            )
            record.stateRaw = PreparedAudioChunk.State.ready.rawValue
        }
        try context.save()
        let finished = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
        XCTAssertFalse(BookAudioPreparation.offersContinue(finished))
        let running = BookAudioPreparation.PreparationProgress(
            documentID: document.id,
            total: plan.count,
            ready: 1,
            failed: 0,
            isRunning: true,
            lastError: nil
        )
        XCTAssertFalse(BookAudioPreparation.offersContinue(running))
        XCTAssertFalse(BookAudioPreparation.offersContinue(nil))
        try removeStores(from: container)
    }

    // MARK: - 6. Ready only after a durable cache write

    func testReadyRequiresSuccessfulCacheWrite() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        let chunk = try XCTUnwrap(plan.first)

        let record = PreparedAudioChunk(context: context)
        record.id = UUID()
        record.chunkIndex = 0
        record.digestHex = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
        record.stateRaw = PreparedAudioChunk.State.pending.rawValue
        record.document = document
        try context.save()

        let preparation = BookAudioPreparation()
        let audio = Data([0x49, 0x44, 0x33, 0x04])

        // A cache directory that cannot be created (its parent is a regular
        // file): the write fails and the record must never claim ready.
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("CorrectionsBlocker-\(UUID().uuidString)")
        try Data([0x01]).write(to: blocker)
        SpeechAudioCache.directoryOverride = blocker.appendingPathComponent("AudioCache", isDirectory: true)
        defer {
            SpeechAudioCache.directoryOverride = cacheDirectory
            try? FileManager.default.removeItem(at: blocker)
        }

        let failedWrite = preparation.applyFetchedChunk(
            record,
            data: audio,
            digest: record.digestHex,
            context: context
        )
        XCTAssertFalse(failedWrite, "A failed cache write must not report success.")
        XCTAssertEqual(record.state, .failed, "The manifest must not claim unstored audio as ready.")
        XCTAssertNotNil(record.errorText)

        // With a usable cache directory the same fetch lands durably and the
        // chunk becomes ready.
        SpeechAudioCache.directoryOverride = cacheDirectory
        let durable = preparation.applyFetchedChunk(
            record,
            data: audio,
            digest: record.digestHex,
            context: context
        )
        XCTAssertTrue(durable)
        XCTAssertEqual(record.state, .ready)
        XCTAssertEqual(record.byteCount, Int64(audio.count))
        XCTAssertTrue(SpeechAudioCache.hasAudio(forDigest: record.digestHex))
        XCTAssertNil(record.errorText)
        try removeStores(from: container)
    }

    func testEvictedReadyChunkResetsToPendingOnResync() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        let plan = BookAudioPreparation.planChunks(for: document, in: context)
        XCTAssertGreaterThan(plan.count, 1)

        let audio = Data([0x49, 0x44, 0x33, 0x04])
        for (index, chunk) in plan.enumerated() {
            let record = PreparedAudioChunk(context: context)
            record.id = UUID()
            record.chunkIndex = Int64(index)
            let digest = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
            record.digestHex = digest
            record.stateRaw = PreparedAudioChunk.State.ready.rawValue
            record.byteCount = Int64(audio.count)
            record.document = document
            try SpeechAudioCache.store(audio, digest: digest, retention: .prepared)
        }
        try context.save()

        let preparation = BookAudioPreparation()
        preparation.syncManifest(planned: plan, document: document, context: context)
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        request.sortDescriptors = [NSSortDescriptor(key: "chunkIndex", ascending: true)]
        let ready = try XCTUnwrap(try context.fetch(request))
        XCTAssertTrue(ready.allSatisfy { $0.state == .ready }, "Present audio stays ready.")

        // LRU eviction (or deletion) removed the first chunk's prepared
        // file: the resync must demote exactly that record to pending,
        // ready to be re-requested through the consented queue.
        let evicted = try XCTUnwrap(ready.first)
        try FileManager.default.removeItem(
            at: SpeechAudioCache.fileURL(forDigest: evicted.digestHex, in: .prepared)
        )
        // The audio sheet's count path must detect eviction and expose a
        // Continue action, even before the queue's next manifest sync.
        let afterEviction = try XCTUnwrap(preparation.counts(documentID: document.id, context: context))
        XCTAssertEqual(afterEviction.pending, 1)
        XCTAssertTrue(BookAudioPreparation.offersContinue(afterEviction))
        let reconciled = try XCTUnwrap(try context.fetch(request))
        XCTAssertEqual(reconciled.first?.state, .pending, "A missing cache file must not stay ready.")
        XCTAssertEqual(reconciled.first?.byteCount, 0)
        XCTAssertTrue(reconciled.dropFirst().allSatisfy { $0.state == .ready })
        try removeStores(from: container)
    }

    // MARK: - 7. Cleanup covers on-demand chunks and cache clearing

    func testDocumentDeletionDigestsIncludeOnDemandAndPreparedChunks() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        let longParagraph = try XCTUnwrap(
            document.orderedParagraphs.first { $0.text.utf16.count > 640 }
        )
        let shortParagraph = try XCTUnwrap(
            document.orderedParagraphs.first { $0.text.utf16.count <= 320 }
        )

        // One prepared manifest digest…
        let preparedChunk = try XCTUnwrap(
            BookAudioPreparation.playbackChunks(for: longParagraph.text).first
        )
        let preparedDigest = SpeechAudioCache.digest(
            of: preparedChunk.text,
            language: preparedChunk.language
        )
        let manifestRecord = PreparedAudioChunk(context: context)
        manifestRecord.id = UUID()
        manifestRecord.chunkIndex = 0
        manifestRecord.digestHex = preparedDigest
        manifestRecord.stateRaw = PreparedAudioChunk.State.ready.rawValue
        manifestRecord.document = document
        try context.save()

        // …and one on-demand digest cached during a passage playback of a
        // different paragraph (no manifest record exists for it).
        let onDemandChunk = try XCTUnwrap(SpeechChunker.chunks(shortParagraph.text).first)
        let onDemandDigest = SpeechAudioCache.digest(
            of: onDemandChunk,
            language: SpeechLanguage.code(for: shortParagraph.text)
        )

        let digests = LibraryViewController.audioDigests(document: document, in: context)
        XCTAssertTrue(digests.contains(preparedDigest), "The manifest digest must be removed.")
        XCTAssertTrue(digests.contains(onDemandDigest), "The on-demand digest must be removed too.")

        // Both files actually disappear: the prepared digest in the
        // prepared store, the on-demand digest in the ephemeral store.
        let audio = Data([0x49, 0x44, 0x33, 0x04])
        try SpeechAudioCache.store(audio, digest: preparedDigest, retention: .prepared)
        try SpeechAudioCache.store(audio, digest: onDemandDigest)
        SpeechAudioCache.remove(digests: digests)
        XCTAssertNil(SpeechAudioCache.audio(forDigest: preparedDigest))
        XCTAssertNil(SpeechAudioCache.audio(forDigest: onDemandDigest))
        // Only digest names: no raw passage text anywhere in the removed set.
        for digest in digests {
            XCTAssertEqual(digest.count, 64)
            XCTAssertFalse(digest.contains("capas sedimentarias"))
        }
        try removeStores(from: container)
    }

    func testCacheClearResetsManifestsWithoutAudioOnDisk() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        let chunk = try XCTUnwrap(
            BookAudioPreparation.playbackChunks(
                for: try XCTUnwrap(document.orderedParagraphs.last).text
            ).first
        )
        let digest = SpeechAudioCache.digest(of: chunk.text, language: chunk.language)
        let record = PreparedAudioChunk(context: context)
        record.id = UUID()
        record.chunkIndex = 0
        record.digestHex = digest
        record.stateRaw = PreparedAudioChunk.State.ready.rawValue
        record.document = document
        try context.save()

        // With audio on disk, clearing has nothing to reconcile.
        try SpeechAudioCache.store(Data([0x49, 0x44, 0x33]), digest: digest, retention: .prepared)
        BookAudioPreparation.reconcileMissingCachedAudio(context: context)
        let request = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        XCTAssertEqual(try XCTUnwrap(try context.fetch(request).first).state, .ready)

        // The reader clears the cache: the manifest must stop claiming the
        // audio is still on the device.
        SpeechAudioCache.clearAll()
        XCTAssertNil(SpeechAudioCache.audio(forDigest: digest))
        BookAudioPreparation.reconcileMissingCachedAudio(context: context)
        let cleared = try XCTUnwrap(try context.fetch(request).first)
        XCTAssertEqual(cleared.state, .pending, "A cleared cache must not leave ready records.")
        XCTAssertEqual(cleared.byteCount, 0)
        try removeStores(from: container)
    }

    // MARK: - 8. Stale annotations stop rendering

    func testStaleAnnotationQuoteStopsRenderingAfterSourceChange() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeDocument(in: context)
        let store = AnnotationsStore()
        store.start(context: context, documentID: document.id)

        let paragraph = try XCTUnwrap(document.orderedParagraphs.first)
        let original = paragraph.text
        let range = NSRange(location: 3, length: 12)
        let annotation = try XCTUnwrap(store.addAnnotation(
            document: document,
            paragraphID: paragraph.id,
            sectionIndex: 0,
            paragraphText: original,
            range: range,
            note: nil
        ))
        let block = try XCTUnwrap(
            ReadingBlockSegmenter.blocks(for: original, paragraphID: paragraph.id).first
        )
        XCTAssertEqual(
            store.localRanges(forParagraph: paragraph.id, block: block, paragraphText: original).count,
            1,
            "The mark renders while the quote still matches."
        )
        XCTAssertFalse(store.isStale(annotation, paragraphText: original))

        // An OCR batch replaces the paragraph text: the saved quote no
        // longer matches the characters at the saved range.
        let replaced = (original as NSString).replacingCharacters(
            in: range,
            with: "texto reconocido"
        )
        paragraph.text = replaced
        try context.save()
        store.refresh()

        XCTAssertTrue(store.isStale(annotation, paragraphText: replaced))
        XCTAssertTrue(
            store.localRanges(forParagraph: paragraph.id, block: block, paragraphText: replaced).isEmpty,
            "A stale mark must not render over the new characters."
        )
        try removeStores(from: container)
    }

    // MARK: - 9. Line Guide ignores hidden reader-mode surfaces

    func testLineGuideHitTestIgnoresHiddenSurfaces() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        let point = CGPoint(x: 160, y: 220)

        // The active scroll surface with its text view mid-page.
        let scrollSurface = UIView(frame: container.bounds)
        let scrollText = BlockTextView()
        scrollText.frame = CGRect(x: 0, y: 200, width: 320, height: 44)
        scrollText.render(text: "Texto visible", kind: .body, highlight: nil)
        scrollSurface.addSubview(scrollText)
        container.addSubview(scrollSurface)

        // The inactive paged surface: hidden ancestor, added last so it sits
        // topmost in the hierarchy — exactly how the reader keeps both
        // surfaces resident.
        let pagedSurface = UIView(frame: container.bounds)
        let pagedText = BlockTextView()
        pagedText.frame = CGRect(x: 0, y: 200, width: 320, height: 44)
        pagedText.render(text: "Texto oculto", kind: .body, highlight: nil)
        pagedSurface.addSubview(pagedText)
        container.addSubview(pagedSurface)
        pagedSurface.isHidden = true

        let found = LineGuideController.textView(under: point, in: container)
        XCTAssertTrue(
            found === scrollText,
            "The hidden paged surface must not win the hit test over the visible one."
        )

        // A transparent ancestor is equally disqualified.
        pagedSurface.isHidden = false
        pagedSurface.alpha = 0.0
        XCTAssertTrue(LineGuideController.textView(under: point, in: container) === scrollText)
        pagedSurface.alpha = 1.0

        // With every surface inactive, no text is a candidate at all.
        scrollSurface.isHidden = true
        pagedSurface.isHidden = true
        XCTAssertNil(LineGuideController.textView(under: point, in: container))
        scrollSurface.isHidden = false
        XCTAssertTrue(LineGuideController.textView(under: point, in: container) === scrollText)
    }

    func testLineGuideSnapsToRenderedRowsAcrossGapsScrollAndResize() throws {
        let root = UIViewController()
        let container = root.view!
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 600))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.clipsToBounds = true
        container.addSubview(scroll)
        let first = BlockTextView()
        let second = BlockTextView()
        let string = "Primera línea\nSegunda línea\nTercera línea"
        scroll.addSubview(first)
        scroll.addSubview(second)
        let content = scroll.contentLayoutGuide
        let contentHeight = content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, multiplier: 2)
        let secondTop = second.topAnchor.constraint(equalTo: content.topAnchor)
        let firstHeight = first.heightAnchor.constraint(equalToConstant: 1)
        let secondHeight = second.heightAnchor.constraint(equalToConstant: 1)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            contentHeight,
            first.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            secondTop, firstHeight, secondHeight,
            first.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            first.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            second.leadingAnchor.constraint(equalTo: first.leadingAnchor),
            second.trailingAnchor.constraint(equalTo: first.trailingAnchor),
        ])
        let guide = LineGuideController()
        guide.install(in: container)
        guide.setEnabled(true)
        let handle = try XCTUnwrap(container.subviews.compactMap { $0 as? LineGuideHandleView }.first)

        for (size, pointSize, spacing) in [
            (CGSize(width: 393, height: 600), CGFloat(18), CGFloat(6)),
            (CGSize(width: 700, height: 400), CGFloat(31), CGFloat(12)),
            (CGSize(width: 320, height: 580), CGFloat(31), CGFloat(12)),
        ] {
            window.frame.size = size
            window.layoutIfNeeded()
            secondTop.constant = scroll.bounds.height / 2 + 35
            scroll.setContentOffset(.zero, animated: false)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = spacing
            let text = NSAttributedString(string: string, attributes: [
                .font: UIFont.systemFont(ofSize: pointSize), .paragraphStyle: paragraph,
            ])
            for (block, heightConstraint) in [(first, firstHeight), (second, secondHeight)] {
                block.attributedText = text
                let target = CGSize(width: scroll.bounds.width - 48, height: CGFloat.greatestFiniteMagnitude)
                heightConstraint.constant = ceil(block.sizeThatFits(target).height)
            }
            window.layoutIfNeeded()
            let initialFrame = second.convert(second.bounds, to: container)
            XCTAssertEqual(initialFrame.minY, secondTop.constant, accuracy: 1)
            XCTAssertEqual(initialFrame.width, size.width - 48, accuracy: 1)
            let initialRows = try renderedRows(in: second, relativeTo: container)
            guard initialRows.count == 3 else {
                return XCTFail("Expected three independently measured TextKit rows, got \(initialRows)")
            }
            guide.refresh()
            window.layoutIfNeeded()
            XCTAssertEqual(second.convert(second.bounds, to: container), initialFrame,
                           "Sampling and installing the guide must leave the text frame in the same coordinate space.")
            let initialBand = try XCTUnwrap(guide.highlightedLine)
            XCTAssertGreaterThan(first.bounds.height, pointSize)
            XCTAssertLessThan(first.frame.maxY, container.bounds.midY, "The preferred point must land in the gap.")
            try assertBand(initialBand, highlights: initialRows[0], in: second, relativeTo: container)
            XCTAssertTrue(handle.accessibilityTraits.contains(.adjustable))
            XCTAssertGreaterThanOrEqual(handle.bounds.width, 44)
            XCTAssertGreaterThanOrEqual(handle.bounds.height, 44)
            let pointInText = handle.convert(CGPoint(x: second.frame.maxX - 1, y: initialBand.midY), from: container)
            XCTAssertFalse(handle.point(inside: pointInText, with: nil))

            let offset = initialRows[1].midY - container.bounds.midY
            scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            window.layoutIfNeeded()
            let scrolledRows = try renderedRows(in: second, relativeTo: container)
            guard scrolledRows.count == 3 else {
                return XCTFail("Expected three rows after scrolling, got \(scrolledRows)")
            }
            let scrolledFrame = second.convert(second.bounds, to: container)
            let geometry = "offset \(scroll.contentOffset), viewport \(container.bounds), block \(scrolledFrame), rows \(scrolledRows)"
            XCTAssertEqual(scrolledFrame.minY, initialFrame.minY - scroll.contentOffset.y, accuracy: 1, geometry)
            XCTAssertEqual(scrolledRows[1].midY, container.bounds.midY, accuracy: 1, geometry)
            guide.refresh()
            let scrolledBand = try XCTUnwrap(guide.highlightedLine, geometry)
            try assertBand(scrolledBand, highlights: scrolledRows[1], in: second, relativeTo: container)
            XCTAssertLessThan(scrolledBand.maxY, scrolledRows[2].midY)
            XCTAssertGreaterThan(scrolledBand.minY, scrolledRows[0].midY)
        }

        scroll.setContentOffset(CGPoint(x: 0, y: scroll.contentSize.height - scroll.bounds.height), animated: false)
        window.layoutIfNeeded()
        XCTAssertFalse(second.convert(second.bounds, to: container).intersects(container.bounds))
        guide.refresh()
        XCTAssertNil(guide.highlightedLine, "Offscreen text must not veil an empty viewport.")
        XCTAssertTrue(handle.isHidden)
    }

    private func renderedRows(in text: BlockTextView, relativeTo container: UIView) throws -> [CGRect] {
        let manager = try XCTUnwrap(text.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        var rows: [CGRect] = []
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            for line in fragment.textLineFragments where line.characterRange.length > 0 {
                let bounds = line.typographicBounds.offsetBy(
                    dx: fragment.layoutFragmentFrame.minX + text.textContainerInset.left,
                    dy: fragment.layoutFragmentFrame.minY + text.textContainerInset.top
                )
                rows.append(text.convert(bounds, to: container))
            }
            return true
        }
        return rows.sorted { $0.midY < $1.midY }
    }

    private func assertBand(
        _ band: CGRect, highlights row: CGRect, in text: BlockTextView, relativeTo container: UIView
    ) throws {
        let geometry = "band \(band), TextKit row \(row), text \(text.convert(text.bounds, to: container)), viewport \(container.bounds)"
        XCTAssertTrue(row.minY...row.maxY ~= band.midY, geometry)
        let point = text.convert(CGPoint(x: row.midX, y: row.midY), from: container)
        let position = try XCTUnwrap(text.closestPosition(to: point), geometry)
        let caret = text.convert(text.caretRect(for: position), to: container)
        XCTAssertEqual(band.midY, caret.midY, accuracy: 1, geometry)
        XCTAssertEqual(band.height, caret.height + 4, accuracy: 1, geometry)
    }

}
