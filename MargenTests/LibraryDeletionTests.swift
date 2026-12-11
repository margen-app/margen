import CoreData
import XCTest
@testable import Margen

/// The library deletion sequence must commit the Core Data removal before any
/// irreversible cleanup of the retained source or its reminder, so a failed
/// save can never leave a document row pointing at a deleted file.
final class LibraryDeletionTests: XCTestCase {
    @MainActor
    func testDeletionCommitsRemovalBeforeDeletingTheRetainedSource() async throws {
        let context = try await makeContext()
        XCTAssertFalse(context.automaticallyMergesChangesFromParent)
        for format in [ReadingFormat.txt, .epub, .pdf] {
            let document = makeDocument(format: format, in: context)
            let id = document.id
            let sourceURL = try storeSource(for: document)
            let imagePath = try DocumentStorage.storeImage(Data([1]), documentID: id, fileExtension: "png")
            addTeardownBlock { DocumentStorage.deleteImages(documentID: id) }
            let imageURL = try XCTUnwrap(DocumentStorage.imageURL(relativePath: imagePath))
            let note = ReaderAnnotation(context: context)
            note.id = UUID()
            note.createdAt = .now
            note.updatedAt = .now
            note.paragraphID = UUID()
            note.quotedText = "Texto"
            note.noteText = "Mi nota"
            note.document = document
            try context.save()

            var deliveredCommit = false
            let outcome = await DocumentRemoval.perform(document.objectID, in: context) {
                deliveredCommit = true
                XCTAssertTrue(document.isDeleted || document.managedObjectContext == nil)
                XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURL.path))
                XCTAssertTrue(FileManager.default.fileExists(atPath: imageURL.path))
            }

            XCTAssertEqual(outcome, .deleted)
            XCTAssertTrue(deliveredCommit, "The UI must see the committed removal before disk cleanup starts.")
            XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: imageURL.path))
            XCTAssertTrue(try context.fetch(NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")).isEmpty)
            XCTAssertTrue(try context.fetch(NSFetchRequest<ReaderAnnotation>(entityName: "ReaderAnnotation")).isEmpty)
        }
    }

    @MainActor
    func testDeletionOfADocumentWithoutARetainedSourceStillSucceeds() async throws {
        let context = try await makeContext()
        let document = makeDocument(format: .txt, in: context)
        try context.save()

        let outcome = await DocumentRemoval.perform(document.objectID, in: context)

        XCTAssertEqual(outcome, .deleted)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        XCTAssertTrue(try context.fetch(request).isEmpty)
    }

    @MainActor
    func testFailedStoreSaveLeavesDocumentSourceAndUnsavedViewChangesIntact() async throws {
        let writable = try await makeContext()
        let document = makeDocument(format: .pdf, in: writable)
        let sourceURL = try storeSource(for: document)
        try writable.save()
        let coordinator = try XCTUnwrap(writable.persistentStoreCoordinator)
        let store = try XCTUnwrap(coordinator.persistentStores.first)
        let storeURL = try XCTUnwrap(store.url)
        try coordinator.remove(store)

        let readOnly = try await makeContext(storeURL: storeURL, readOnly: true)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let persisted = try XCTUnwrap(readOnly.fetch(request).first)
        let pending = makeDocument(format: .txt, in: readOnly)
        var deliveredCommit = false
        let outcome = await DocumentRemoval.perform(persisted.objectID, in: readOnly) {
            deliveredCommit = true
        }

        guard case .failed = outcome else { return XCTFail("Expected the read-only store to reject deletion.") }
        XCTAssertFalse(deliveredCommit)
        XCTAssertFalse(persisted.isDeleted)
        XCTAssertTrue(pending.isInserted)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURL.path))
    }

    @MainActor
    func testDeletionWaitsForItsImportAndBlocksRestartUntilCommit() async throws {
        let context = try await makeContext()
        let importer = ImportCoordinator()
        let document = makeDocument(format: .txt, in: context)
        document.importStateRaw = ImportState.partial.rawValue
        document.importTotal = 1
        let documentID = document.id
        let sourceURL = try storeSource(for: document)
        try context.save()
        importer.resume(documentID: documentID, context: context, title: document.title, completed: 0, total: 1)
        XCTAssertTrue(importer.hasActiveJob)

        XCTAssertTrue(importer.beginDocumentRemoval(documentID))
        XCTAssertFalse(importer.beginDocumentRemoval(documentID))
        await importer.cancelImportForDocumentRemoval(documentID)
        XCTAssertFalse(importer.hasActiveJob)
        XCTAssertFalse(importer.start(url: sourceURL, context: context, preferredDocumentID: documentID))
        importer.resume(documentID: documentID, context: context, title: document.title, completed: 0, total: 1)
        XCTAssertFalse(importer.hasActiveJob)

        let outcome = await DocumentRemoval.perform(document.objectID, in: context)
        XCTAssertEqual(outcome, .deleted)
        importer.endDocumentRemoval(documentID, deleted: outcome == .deleted)
        XCTAssertFalse(importer.isRemovingDocument(documentID))
        XCTAssertNil(importer.job)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
    }

    @MainActor
    private func makeDocument(format: ReadingFormat, in context: NSManagedObjectContext) -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Manual de lectura"
        document.importedAt = .now
        document.originalText = "Texto original."
        document.formatRaw = format.rawValue
        return document
    }

    @MainActor
    private func storeSource(for document: ReadingDocument) throws -> URL {
        try DocumentStorage.prepare()
        let relativePath = "\(document.id.uuidString).\(document.format.rawValue)"
        document.sourceRelativePath = relativePath
        let sourceURL = DocumentStorage.sourceURL(relativePath: relativePath)
        try Data("fuente".utf8).write(to: sourceURL)
        addTeardownBlock { try? FileManager.default.removeItem(at: sourceURL) }
        return sourceURL
    }

    @MainActor
    private func makeContext(storeURL: URL? = nil, readOnly: Bool = false) async throws -> NSManagedObjectContext {
        let storeURL = storeURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).sqlite")
        if !readOnly {
            addTeardownBlock {
                for suffix in ["", "-wal", "-shm"] {
                    try? FileManager.default.removeItem(atPath: storeURL.path + suffix)
                }
            }
        }
        let container = Persistence.makeContainer(storeURL: storeURL)
        container.persistentStoreDescriptions.first?.isReadOnly = readOnly
        try await Persistence.load(container)
        return container.viewContext
    }
}
