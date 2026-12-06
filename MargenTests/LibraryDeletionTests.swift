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
        let document = ReadingDocument(context: context)
        let id = UUID()
        document.id = id
        document.title = "Manual de lectura"
        document.importedAt = .now
        document.originalText = "Texto original."
        let relativePath = "\(id.uuidString).txt"
        document.sourceRelativePath = relativePath

        try DocumentStorage.prepare()
        let sourceURL = DocumentStorage.sourceURL(relativePath: relativePath)
        try Data("fuente".utf8).write(to: sourceURL)
        addTeardownBlock { try? FileManager.default.removeItem(at: sourceURL) }
        try context.save()

        let outcome = DocumentRemoval.perform(document, in: context)

        XCTAssertEqual(outcome, .deleted)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        XCTAssertTrue(try context.fetch(request).isEmpty, "The removal must be committed to the store.")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: sourceURL.path),
            "The retained source is only removed after the save succeeds."
        )
    }

    @MainActor
    func testDeletionOfADocumentWithoutARetainedSourceStillSucceeds() async throws {
        let context = try await makeContext()
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Apuntes"
        document.importedAt = .now
        document.originalText = "Apuntes sueltos."
        try context.save()

        let outcome = DocumentRemoval.perform(document, in: context)

        XCTAssertEqual(outcome, .deleted)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        XCTAssertTrue(try context.fetch(request).isEmpty)
    }

    @MainActor
    private func makeContext() async throws -> NSManagedObjectContext {
        let storeURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("\(UUID().uuidString).sqlite")
        addTeardownBlock { try? FileManager.default.removeItem(at: storeURL) }
        let container = Persistence.makeContainer(storeURL: storeURL)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container.viewContext
    }
}
