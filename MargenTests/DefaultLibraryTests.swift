import CoreData
import CryptoKit
import XCTest
@testable import Margen

/// Focused coverage for the bundled default library. The parity checks run
/// the same bytes through the manual picker pipeline (ImportCoordinator with
/// a fresh identity) and the automatic first-launch pass, and compare the
/// resulting reading output. Stores and preference domains are isolated per
/// test, so nothing touches the simulator's real library.
final class DefaultLibraryTests: XCTestCase {
    // MARK: - Bundled resources

    /// The three resources in the app bundle are byte-for-byte the approved
    /// assets; the digests pin the exact bytes on the build machine.
    func testBundledSeedsResolveWithTheirExactBytes() throws {
        let bundle = Bundle(for: AppDelegate.self)
        for seed in DefaultLibrary.seeds {
            let url = try XCTUnwrap(
                DefaultLibrary.bundleURL(for: seed, in: bundle),
                "«\(seed.fileName)» debe estar en el paquete de la app."
            )
            XCTAssertEqual(url.lastPathComponent, seed.fileName)
            let data = try Data(contentsOf: url)
            let digest = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(digest, Self.expectedSHA256[seed.id], "«\(seed.fileName)» cambió respecto al recurso aprobado.")
        }
    }

    static let expectedSHA256: [UUID: String] = [
        UUID(uuidString: "B5D2A6E1-1A11-4E1F-9E2A-3C4D5E6F7A81")!:
            "5fa2d668df2ee2ea4f897a73580e977b841e96ea6922577a8b015e70c51e4968",
        UUID(uuidString: "C7E3B8F2-2B22-4F3A-8D5B-4D5E6F7A8B92")!:
            "a4f02763e455bb0403bf62b97d12a1c2783d47ce0987f485341d86c7fee3438f",
        UUID(uuidString: "D9F4C9A3-3C33-4A4B-9C6C-5E6F7A8B9CA3")!:
            "3f66ba2929cb6ad676e12e9e02e74b0b68beddd33a7926a7265ce1fff2154a62",
    ]

    // MARK: - Manual/automatic parity

    /// The automatic pass must produce the same reading output as importing
    /// the identical file through Biblioteca → +.
    @MainActor
    func testAutomaticImportMatchesTheManualPipelineForEverySeed() async throws {
        let bundle = Bundle(for: AppDelegate.self)
        for seed in DefaultLibrary.seeds {
            // Manual: a copy of the bundled bytes under the same file name,
            // exactly what the picker hands over with asCopy: true.
            let directory = try temporaryDirectory()
            let pickedURL = directory.appendingPathComponent(seed.fileName)
            let bundledURL = try XCTUnwrap(DefaultLibrary.bundleURL(for: seed, in: bundle))
            try FileManager.default.copyItem(at: bundledURL, to: pickedURL)

            let manualContainer = try await makeStore()
            let manualImporter = ImportCoordinator()
            XCTAssertTrue(manualImporter.start(url: pickedURL, context: manualContainer.viewContext))
            await manualImporter.waitForIdle()
            XCTAssertEqual(manualImporter.job?.state, .ready)
            let manualID = try XCTUnwrap(manualImporter.job?.documentID)
            removeImportedFilesAfterTest(documentID: manualID, extension: seed.pathExtension)

            let automaticSeed = isolatedSeed(seed)
            let automaticContainer = try await makeStore()
            let automaticImporter = DefaultLibraryImporter(
                importer: ImportCoordinator(),
                defaults: try makeIsolatedDefaults()
            )
            await automaticImporter.importPendingSeeds(context: automaticContainer.viewContext, seeds: [automaticSeed])

            let manual = try fetchDocument(id: manualID, in: manualContainer.viewContext)
            let automatic = try fetchDocument(id: automaticSeed.documentID, in: automaticContainer.viewContext)
            XCTAssertTrue(automaticImporter.isComplete(automaticSeed))
            assertSameReadingOutput(manual, automatic, seed: seed)
        }
    }

    private func assertSameReadingOutput(_ manual: ReadingDocument, _ automatic: ReadingDocument, seed: DefaultLibrarySeed) {
        XCTAssertEqual(manual.format, automatic.format)
        XCTAssertEqual(manual.title, automatic.title, seed.expectedTitle)
        XCTAssertEqual(manual.importState, .ready)
        XCTAssertEqual(automatic.importState, .ready)
        XCTAssertEqual(manual.originalText, automatic.originalText)
        XCTAssertEqual(manual.sections.map(\.title), automatic.sections.map(\.title), "Secciones o páginas distintas.")
        XCTAssertEqual(manual.missingPages, automatic.missingPages)

        let manualParagraphs = manual.orderedParagraphs
        let automaticParagraphs = automatic.orderedParagraphs
        XCTAssertEqual(manualParagraphs.count, automaticParagraphs.count)
        for (manualParagraph, automaticParagraph) in zip(manualParagraphs, automaticParagraphs) {
            XCTAssertEqual(manualParagraph.kind, automaticParagraph.kind)
            XCTAssertEqual(Int(manualParagraph.sectionIndex), Int(automaticParagraph.sectionIndex))
            XCTAssertEqual(Int(manualParagraph.orderInSection), Int(automaticParagraph.orderInSection))
            if automaticParagraph.kind == .image {
                let manualImage = DocumentStorage.imageURL(relativePath: manualParagraph.text)
                    .flatMap { try? Data(contentsOf: $0) }
                let automaticImage = DocumentStorage.imageURL(relativePath: automaticParagraph.text)
                    .flatMap { try? Data(contentsOf: $0) }
                XCTAssertNotNil(manualImage)
                XCTAssertEqual(manualImage, automaticImage)
            } else {
                XCTAssertEqual(manualParagraph.text, automaticParagraph.text)
            }
        }

        // The retained originals are byte-identical to the bundled file.
        for document in [manual, automatic] {
            let sourceURL = document.storedSourceURL
            let sourceDigest = sourceURL.flatMap { try? Data(contentsOf: $0) }
                .map { SHA256.hash(data: $0).compactMap { String(format: "%02x", $0) }.joined() }
            XCTAssertEqual(sourceDigest, Self.expectedSHA256[seed.id])
        }
    }

    /// The bundled Quijote opens by publication metadata and imports every
    /// spine resource in reading order. Inline figures are reported, not
    /// assumed: a manifest image alone does not guarantee an extracted one.
    @MainActor
    func testBundledQuijoteEpubImportsMetadataTitleAndEverySpineItem() async throws {
        let epub = isolatedSeed(DefaultLibrary.seeds[2])
        let container = try await makeStore()
        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: try makeIsolatedDefaults())

        await importer.importPendingSeeds(context: container.viewContext, seeds: [epub])

        let document = try fetchDocument(id: epub.documentID, in: container.viewContext)
        XCTAssertEqual(document.format, .epub)
        XCTAssertEqual(document.title, "Don Quijote")
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.sections.count, 36, "La lectura debe cubrir los 36 recursos del spine.")
        XCTAssertGreaterThan(document.paragraphCount, 0)
        let figures = document.orderedParagraphs.filter { $0.kind == .image }
        print("Don Quijote: \(document.paragraphCount) párrafos, \(figures.count) figuras en línea.")
    }

    // MARK: - Exactly once and reconciliation

    @MainActor
    func testPassImportsEachSeedOnceAndReconcilesAnInterruptedMarkerWrite() async throws {
        let txt = isolatedSeed(DefaultLibrary.seeds[0])
        let container = try await makeStore()
        let defaults = try makeIsolatedDefaults()
        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: defaults)

        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        XCTAssertEqual(try documentCount(in: container.viewContext), 1)
        XCTAssertTrue(importer.isComplete(txt))

        // A second pass adds nothing and keeps the completed marker.
        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        XCTAssertEqual(try documentCount(in: container.viewContext), 1)
        XCTAssertTrue(importer.isComplete(txt))

        // The row committed but the marker write was interrupted: the next
        // pass reconciles it as complete without importing again.
        defaults.removeObject(forKey: DefaultLibraryImporter.completionKey(for: txt))
        let importedAt = try fetchDocument(id: txt.documentID, in: container.viewContext).importedAt
        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        XCTAssertTrue(importer.isComplete(txt))
        XCTAssertEqual(try documentCount(in: container.viewContext), 1)
        XCTAssertEqual(try fetchDocument(id: txt.documentID, in: container.viewContext).importedAt, importedAt)
    }

    @MainActor
    func testDeletedCompletedExampleIsNotRecreatedOrReset() async throws {
        let txt = isolatedSeed(DefaultLibrary.seeds[0])
        let container = try await makeStore()
        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: try makeIsolatedDefaults())

        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        let document = try fetchDocument(id: txt.documentID, in: container.viewContext)
        let firstParagraph = try XCTUnwrap(document.orderedParagraphs.first)
        try document.savePosition(firstParagraph.id)

        XCTAssertEqual(DocumentRemoval.perform(document, in: container.viewContext), .deleted)
        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        XCTAssertEqual(try documentCount(in: container.viewContext), 0, "Un ejemplo eliminado no vuelve a importarse.")
        XCTAssertTrue(importer.isComplete(txt))
    }

    @MainActor
    func testAFailedRowWithoutSourceIsNeverOverwritten() async throws {
        let txt = isolatedSeed(DefaultLibrary.seeds[0])
        let container = try await makeStore()
        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: try makeIsolatedDefaults())

        let document = ReadingDocument(context: container.viewContext)
        document.id = txt.documentID
        document.title = txt.expectedTitle
        document.importedAt = .now
        document.originalText = ""
        document.importStateRaw = ImportState.failed.rawValue
        document.importError = "Falta el archivo original."
        try container.viewContext.save()

        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])

        XCTAssertEqual(try documentCount(in: container.viewContext), 1)
        XCTAssertFalse(importer.isComplete(txt), "Nunca se marca completada una importación fallida.")
        let unchanged = try fetchDocument(id: txt.documentID, in: container.viewContext)
        XCTAssertEqual(unchanged.importState, .failed)
    }

    // MARK: - Recovery and independence

    /// A partial row keeps its identity and resumes from its saved cursor
    /// through the normal coordinator resume path.
    @MainActor
    func testPartialSeedResumesFromItsCursorThroughTheCoordinator() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Mini.txt")
        try Data("Uno.\n\nDos.".utf8).write(to: url)
        let seed = DefaultLibrarySeed(
            documentID: UUID(),
            resourceName: "Mini",
            pathExtension: "txt",
            expectedTitle: "Mini"
        )

        let container = try await makeStore()
        _ = try await ImportEngine.importDocument(
            from: url,
            format: .txt,
            into: container.viewContext,
            preferredDocumentID: seed.documentID,
            progress: { _ in }
        )
        let document = try fetchDocument(id: seed.documentID, in: container.viewContext)
        for paragraph in document.orderedParagraphs {
            container.viewContext.delete(paragraph)
        }
        document.importCursor = 0
        document.paragraphCount = 0
        document.importStateRaw = ImportState.partial.rawValue
        document.importError = "La importación se interrumpió. Puedes continuarla."
        try container.viewContext.save()

        let importer = DefaultLibraryImporter(
            importer: ImportCoordinator(),
            defaults: try makeIsolatedDefaults(),
            locateResource: { _ in url }
        )
        await importer.importPendingSeeds(context: container.viewContext, seeds: [seed])

        let resumed = try fetchDocument(id: seed.documentID, in: container.viewContext)
        XCTAssertEqual(resumed.importState, .ready)
        XCTAssertEqual(resumed.orderedParagraphs.map(\.text), ["Uno.", "Dos."])
        XCTAssertTrue(importer.isComplete(seed))
    }

    /// One unavailable example only skips itself.
    @MainActor
    func testAMissingResourceDoesNotSuppressTheOtherSeeds() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Mini.txt")
        try Data("Solo esto.".utf8).write(to: url)
        let missing = DefaultLibrarySeed(
            documentID: UUID(),
            resourceName: "Recurso ausente",
            pathExtension: "txt",
            expectedTitle: "Recurso ausente"
        )
        let present = DefaultLibrarySeed(
            documentID: UUID(),
            resourceName: "Mini",
            pathExtension: "txt",
            expectedTitle: "Mini"
        )

        let container = try await makeStore()
        let importer = DefaultLibraryImporter(
            importer: ImportCoordinator(),
            defaults: try makeIsolatedDefaults(),
            locateResource: { seed in seed.id == missing.id ? nil : url }
        )

        await importer.importPendingSeeds(context: container.viewContext, seeds: [missing, present])

        XCTAssertNil(try fetchDocumentIfPresent(id: missing.documentID, in: container.viewContext))
        XCTAssertFalse(importer.isComplete(missing))
        let ready = try fetchDocument(id: present.documentID, in: container.viewContext)
        XCTAssertEqual(ready.importState, .ready)
        XCTAssertTrue(importer.isComplete(present))
    }

    // MARK: - Shared coordinator with a manual import

    /// The pass and a manual pick share one coordinator: both jobs finish and
    /// the seed keeps its fixed identity, so nobody overrode anybody.
    @MainActor
    func testPassWaitsForAManualJobWithoutDroppingItsRequest() async throws {
        let directory = try temporaryDirectory()
        let manualURL = directory.appendingPathComponent("Manual.txt")
        try Data("Manual uno.\n\nManual dos.".utf8).write(to: manualURL)

        let container = try await makeStore()
        let coordinator = ImportCoordinator()
        XCTAssertTrue(coordinator.start(url: manualURL, context: container.viewContext))

        let txt = isolatedSeed(DefaultLibrary.seeds[0])
        let importer = DefaultLibraryImporter(importer: coordinator, defaults: try makeIsolatedDefaults())
        await importer.importPendingSeeds(context: container.viewContext, seeds: [txt])
        await coordinator.waitForIdle()

        XCTAssertEqual(coordinator.job?.state, .ready)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "sourceFileName == %@", "Manual.txt")
        let manualDocument = try XCTUnwrap(container.viewContext.fetch(request).first)
        XCTAssertEqual(manualDocument.importState, .ready)
        XCTAssertEqual(try documentCount(in: container.viewContext), 2)
        let seedDocument = try fetchDocument(id: txt.documentID, in: container.viewContext)
        XCTAssertEqual(seedDocument.importState, .ready)
        XCTAssertTrue(importer.isComplete(txt))
        XCTAssertNotEqual(manualDocument.id, txt.documentID)
    }

    // MARK: - Manual presentation priority

    /// While the picker or its progress sheet holds the coordinator, the
    /// automatic pass waits; ending the presentation (picker cancelled, sheet
    /// dismissed, including interactively) is what releases it. If the hold
    /// never released, awaiting the slot would hang and fail this test.
    @MainActor
    func testManualPresentationHoldReleasesOnlyWhenThePresentationEnds() async throws {
        let coordinator = ImportCoordinator()
        XCTAssertFalse(coordinator.hasManualPresentationHold)

        coordinator.beginManualPresentation()
        XCTAssertTrue(coordinator.hasManualPresentationHold)
        XCTAssertFalse(coordinator.isIdleForAutomaticImport)

        let slot = Task { await coordinator.waitForAutomaticImportSlot() }
        await Task.yield()
        coordinator.endManualPresentation()
        await slot

        XCTAssertTrue(coordinator.isIdleForAutomaticImport)
    }

    /// Releasing the hold mid-import neither cancels nor restarts the manual
    /// job: it keeps the coordinator until its genuine terminal state.
    @MainActor
    func testEndingThePresentationDoesNotCancelAContinuingManualJob() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("En curso.txt")
        try Data("Primero.\n\nSegundo.".utf8).write(to: url)

        let container = try await makeStore()
        let coordinator = ImportCoordinator()
        coordinator.beginManualPresentation()
        XCTAssertTrue(coordinator.start(url: url, context: container.viewContext))

        coordinator.endManualPresentation()
        await coordinator.waitForIdle()

        XCTAssertEqual(coordinator.job?.state, .ready)
        let document = try XCTUnwrap(
            container.viewContext.fetch(requestForFileName("En curso.txt")).first
        )
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.orderedParagraphs.map(\.text), ["Primero.", "Segundo."])
    }

    /// Only a bundled seed's deletion records its marker. Ordinary documents
    /// leave no marker, and a seed removed before the normal completion
    /// reconciliation stays deleted for every later pass.
    @MainActor
    func testRecordBundledDocumentRemovalMarksOnlyBundledSeeds() async throws {
        let defaults = try makeIsolatedDefaults()
        let seed = DefaultLibrary.seeds[1]
        let ordinary = UUID()

        XCTAssertFalse(defaults.bool(forKey: DefaultLibraryImporter.completionKey(for: seed)))
        DefaultLibraryImporter.recordBundledDocumentRemoval(ordinary, defaults: defaults)
        XCTAssertFalse(defaults.bool(forKey: DefaultLibraryImporter.completionKey(for: seed)))

        DefaultLibraryImporter.recordBundledDocumentRemoval(seed.documentID, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: DefaultLibraryImporter.completionKey(for: seed)))
    }

    /// A partial example deleted before the pass could reconcile it stays
    /// deleted: the removal marker outranks the missing completion marker.
    @MainActor
    func testDeletingAPartialExampleBeforeReconciliationKeepsItDeleted() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Mini.txt")
        try Data("Parcial.\n\nIncompleto.".utf8).write(to: url)
        let seed = DefaultLibrarySeed(
            documentID: UUID(),
            resourceName: "Mini",
            pathExtension: "txt",
            expectedTitle: "Mini"
        )

        let container = try await makeStore()
        _ = try await ImportEngine.importDocument(
            from: url,
            format: .txt,
            into: container.viewContext,
            preferredDocumentID: seed.documentID,
            progress: { _ in }
        )
        let document = try fetchDocument(id: seed.documentID, in: container.viewContext)
        document.importStateRaw = ImportState.partial.rawValue
        try container.viewContext.save()

        // Mirror LibraryViewController.performDeletion on the committed
        // removal: DocumentRemoval first, then the removal marker.
        XCTAssertEqual(DocumentRemoval.perform(document, in: container.viewContext), .deleted)
        let defaults = try makeIsolatedDefaults()
        DefaultLibraryImporter.recordBundledDocumentRemoval(seed.documentID, defaults: defaults, seeds: [seed])

        let importer = DefaultLibraryImporter(
            importer: ImportCoordinator(),
            defaults: defaults,
            locateResource: { _ in url }
        )
        await importer.importPendingSeeds(context: container.viewContext, seeds: [seed])
        XCTAssertEqual(try documentCount(in: container.viewContext), 0)
        XCTAssertTrue(importer.isComplete(seed))
    }

    // MARK: - Coordinator completion API

    @MainActor
    func testCoordinatorHonorsPreferredIdentityAndReportsTerminalState() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Corto.txt")
        try Data("Primero.\n\nSegundo.".utf8).write(to: url)
        let fixed = UUID()

        let container = try await makeStore()
        let coordinator = ImportCoordinator()
        XCTAssertTrue(coordinator.start(url: url, context: container.viewContext, preferredDocumentID: fixed))
        await coordinator.waitForIdle()

        XCTAssertFalse(coordinator.hasActiveJob)
        XCTAssertEqual(coordinator.job?.state, .ready)
        let document = try fetchDocument(id: fixed, in: container.viewContext)
        XCTAssertEqual(document.id, fixed)
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.orderedParagraphs.map(\.text), ["Primero.", "Segundo."])
    }

    @MainActor
    func testWaitForIdleResolvesImmediatelyWithoutAJob() async throws {
        let coordinator = ImportCoordinator()
        await coordinator.waitForIdle()
        XCTAssertFalse(coordinator.hasActiveJob)
    }

    // MARK: - Helpers

    /// File storage is shared by the test host even when Core Data is in memory.
    private func isolatedSeed(_ bundledSeed: DefaultLibrarySeed) -> DefaultLibrarySeed {
        let id = UUID()
        removeImportedFilesAfterTest(documentID: id, extension: bundledSeed.pathExtension)
        return DefaultLibrarySeed(
            documentID: id,
            resourceName: bundledSeed.resourceName,
            pathExtension: bundledSeed.pathExtension,
            expectedTitle: bundledSeed.expectedTitle
        )
    }

    private func removeImportedFilesAfterTest(documentID: UUID, extension pathExtension: String) {
        addTeardownBlock {
            DocumentStorage.deleteSource(relativePath: "\(documentID.uuidString).\(pathExtension)")
            DocumentStorage.deleteImages(documentID: documentID)
        }
    }

    @MainActor
    private func makeStore() async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    private func makeIsolatedDefaults() throws -> UserDefaults {
        let name = "DefaultLibraryTests-\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)
        let defaults = try XCTUnwrap(suite)
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor
    private func fetchDocument(id: UUID, in context: NSManagedObjectContext) throws -> ReadingDocument {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try XCTUnwrap(context.fetch(request).first)
    }

    @MainActor
    private func fetchDocumentIfPresent(id: UUID, in context: NSManagedObjectContext) throws -> ReadingDocument? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    @MainActor
    private func documentCount(in context: NSManagedObjectContext) throws -> Int {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        return try context.count(for: request)
    }

    @MainActor
    private func requestForFileName(_ fileName: String) -> NSFetchRequest<ReadingDocument> {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "sourceFileName == %@", fileName)
        return request
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
