import CoreData
import PDFKit
import UIKit
import XCTest
@testable import Margen

final class ImportAndMigrationTests: XCTestCase {
    @MainActor
    func testTextImportThroughEngineKeepsOriginalAndStableOrder() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Notas.txt")
        let original = "Primer párrafo.\r\n\r\nSegundo párrafo.\r\n\r\nTercer párrafo."
        try Data(original.utf8).write(to: url)

        let container = try await makeStore()
        let id = try await ImportEngine.importDocument(
            from: url,
            format: .txt,
            into: container.viewContext,
            progress: { _ in }
        )
        let document = try fetchDocument(id: id, in: container.viewContext)
        XCTAssertEqual(document.title, "Notas")
        XCTAssertEqual(document.format, .txt)
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.originalText, original)
        XCTAssertEqual(document.importCursor, 1)
        XCTAssertEqual(document.orderedParagraphs.map(\.text), ["Primer párrafo.", "Segundo párrafo.", "Tercer párrafo."])
        XCTAssertEqual(Set(document.orderedParagraphs.map(\.id)).count, 3)
    }

    @MainActor
    func testCancelledTextImportResumesWithoutLosingItsParagraphs() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Cancel.txt")
        try Data("Primero.\n\nSegundo.".utf8).write(to: url)
        let container = try await makeStore()
        let context = container.viewContext
        let task = Task {
            try await ImportEngine.importDocument(from: url, format: .txt, into: context) { update in
                if update.completed == 0 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected the import to be cancelled before saving paragraphs")
        } catch is CancellationError {
            // Continue the same document rather than importing a duplicate.
        }
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let document = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(document.importState, .partial)
        XCTAssertTrue(document.orderedParagraphs.isEmpty)

        try await ImportEngine.resume(documentID: document.id, into: context, progress: { _ in })
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.orderedParagraphs.map(\.text), ["Primero.", "Segundo."])
        XCTAssertEqual(try context.count(for: request), 1)
    }

    @MainActor
    func testDigitalPDFImportsByPageAndTracksMissingText() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Digital.pdf")
        try makePDF(at: url, pages: 3) { page in
            page == 1 ? nil : "Texto de la página \(page + 1)."
        }

        let container = try await makeStore()
        let id = try await ImportEngine.importDocument(
            from: url,
            format: .pdf,
            into: container.viewContext,
            batchSize: 1,
            progress: { _ in }
        )
        let document = try fetchDocument(id: id, in: container.viewContext)
        XCTAssertEqual(document.format, .pdf)
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.importTotal, 3)
        XCTAssertEqual(document.importCursor, 3)
        XCTAssertEqual(document.sections.map(\.title), ["Página 1", "Página 2", "Página 3"])
        XCTAssertEqual(document.missingPages, [1])
        XCTAssertEqual(document.orderedParagraphs.map { Int($0.sectionIndex) }, [0, 2])
        XCTAssertTrue(document.orderedParagraphs[0].text.contains("página 1"))
        XCTAssertTrue(document.orderedParagraphs[1].text.contains("página 3"))
        XCTAssertEqual(document.originalText, "")

        let model = ReaderViewModel()
        model.start(context: container.viewContext, documentID: id)
        let anchor = model.currentParagraphID
        try await ScannedPageOCR.save([1: ["Texto reconocido."]], documentID: id, into: container.viewContext)
        model.reloadDocument()
        XCTAssertEqual(model.paragraphs.map(\.sectionIndex), [0, 1, 2])
        XCTAssertEqual(model.currentParagraphID, anchor)
    }

    @MainActor
    func testPDFResumeContinuesFromTheSavedCursorWithoutDuplicates() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Resume.pdf")
        try makePDF(at: url, pages: 3) { page in
            page == 1 ? nil : "Contenido de la página \(page + 1)."
        }

        let container = try await makeStore()
        let context = container.viewContext
        let id = try await ImportEngine.importDocument(
            from: url,
            format: .pdf,
            into: context,
            batchSize: 1,
            progress: { _ in }
        )
        let document = try fetchDocument(id: id, in: context)

        let pageThree = document.orderedParagraphs.filter { $0.sectionIndex == 2 }
        let pageThreeIDs = Set(pageThree.map(\.id))
        for paragraph in pageThree {
            context.delete(paragraph)
        }
        document.importCursor = 1
        document.importStateRaw = ImportState.partial.rawValue
        document.paragraphCount = 1
        try context.save()

        try await ImportEngine.resume(
            documentID: id,
            into: context,
            batchSize: 1,
            progress: { _ in }
        )

        let resumed = try fetchDocument(id: id, in: context)
        XCTAssertEqual(resumed.importState, .ready)
        XCTAssertEqual(resumed.importCursor, 3)
        let resumedPageThree = resumed.orderedParagraphs.filter { $0.sectionIndex == 2 }
        XCTAssertEqual(Set(resumedPageThree.map(\.id)), pageThreeIDs)
        XCTAssertEqual(resumed.orderedParagraphs.count, 2)
    }

    @MainActor
    func testReflowableEPUBImportsReadingOrderSectionsAndTitles() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Libro.epub")
        try Data(base64Encoded: Self.sampleEPUB, options: .ignoreUnknownCharacters)!.write(to: url)

        let container = try await makeStore()
        let id = try await ImportEngine.importDocument(
            from: url,
            format: .epub,
            into: container.viewContext,
            progress: { _ in }
        )
        let document = try fetchDocument(id: id, in: container.viewContext)
        XCTAssertEqual(document.format, .epub)
        XCTAssertEqual(document.title, "Libro de prueba Margen")
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.sections.map(\.title), ["Capítulo primero", "Capítulo segundo"])
        XCTAssertEqual(document.importCursor, 2)

        let paragraphs = document.orderedParagraphs
        XCTAssertEqual(paragraphs.map { Int($0.sectionIndex) }, [0, 0, 0, 1, 1, 1])
        XCTAssertEqual(paragraphs.map(\.kind), [.heading, .body, .body, .heading, .body, .quote])
        XCTAssertTrue(paragraphs.map(\.text).contains { $0.contains("La lectura atenta") })
        XCTAssertTrue(paragraphs.map(\.text).contains { $0.contains("Un repaso sobre una sección") })
        XCTAssertTrue(paragraphs.map(\.text).contains("La cita debe pertenecer al párrafo seleccionado."))
        XCTAssertEqual(document.originalText, "")
    }

    func testEPUBStructureUsesElementTagsAndAnchorsForTextRoles() {
        let xhtml = """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
              <body>
                <h3 id="pgepubid00003">Capítulo III</h3>
                <p id="h1-example" class="h2">Un párrafo.</p>
                <blockquote id="quote"><p id="quote.inner">Una cita.</p></blockquote>
                <aside id="note" epub:type="footnote"><p id="note-inner">Una nota.</p></aside>
              </body>
            </html>
            """
        let structure = EPUBTextStructure(xhtml: Data(xhtml.utf8))

        XCTAssertEqual(structure.kind(forSelector: "#pgepubid00003"), .heading)
        XCTAssertEqual(structure.kind(forSelector: "html > body > h6:nth-child(3)"), .heading)
        XCTAssertEqual(structure.kind(forSelector: "#h1-example"), .body)
        XCTAssertEqual(structure.kind(forSelector: "html > body > p.h2"), .body)
        XCTAssertEqual(structure.kind(forSelector: "#quote > p"), .quote)
        XCTAssertEqual(structure.kind(forSelector: "#quote\\.inner"), .quote)
        XCTAssertEqual(structure.kind(forSelector: "#note-inner"), .footnote)
        XCTAssertEqual(EPUBTextStructure(xhtml: Data("<broken>".utf8)).kind(forSelector: "body > blockquote > p"), .quote)
    }

    func testStableIdentifierIsDeterministicPerDocumentAndKey() {
        let document = UUID()
        let other = UUID()
        let a = StableIdentifier.make(documentID: document, key: "section/0/paragraph/0")
        let b = StableIdentifier.make(documentID: document, key: "section/0/paragraph/0")
        let c = StableIdentifier.make(documentID: document, key: "section/0/paragraph/1")
        let d = StableIdentifier.make(documentID: other, key: "section/0/paragraph/0")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
        XCTAssertNotEqual(a, d)
    }

    func testOCRPlannerOnlyTakesABoundedGroup() {
        XCTAssertEqual(ScannedPageOCR.nextGroup(from: [9, 3, 1, 4], limit: 2), [1, 3])
        XCTAssertEqual(ScannedPageOCR.nextGroup(from: [5], limit: 5), [5])
        XCTAssertEqual(ScannedPageOCR.nextGroup(from: [], limit: 5), [])
    }

    @MainActor
    func testReaderLoadsBoundedWindowAndRestoresSavedParagraph() async throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Long.txt")
        let paragraphs = (0..<120).map { "Párrafo número \($0)." }
        try Data(paragraphs.joined(separator: "\n\n").utf8).write(to: url)

        let container = try await makeStore()
        let id = try await ImportEngine.importDocument(
            from: url,
            format: .txt,
            into: container.viewContext,
            progress: { _ in }
        )
        let document = try fetchDocument(id: id, in: container.viewContext)
        let target = document.orderedParagraphs[60]
        try document.savePosition(target.id)

        let model = ReaderViewModel()
        model.start(context: container.viewContext, documentID: id)
        XCTAssertLessThanOrEqual(model.paragraphs.count, ReaderViewModel.windowSize)
        XCTAssertGreaterThan(model.paragraphs.count, 0)
        XCTAssertTrue(model.paragraphs.contains { $0.id == target.id })
        XCTAssertEqual(model.currentParagraphID, target.id)
        XCTAssertTrue(model.hasMoreBefore)
        XCTAssertTrue(model.hasMoreAfter)

        let other = model.paragraphs[0]
        model.currentParagraphID = other.id
        model.didScroll(to: other.id)
        let saved = try fetchDocument(id: id, in: container.viewContext)
        XCTAssertEqual(saved.lastParagraphID, other.id)

        model.jump(to: DocumentSection(index: 0, title: "Inicio"))
        XCTAssertLessThanOrEqual(model.paragraphs.count, ReaderViewModel.windowSize)

        let unopenedReview = RepasoViewModel()
        unopenedReview.start(context: container.viewContext, documentID: id, currentParagraphID: nil, client: ReaderAPI())
        XCTAssertTrue(unopenedReview.readableSections.isEmpty)

        let review = RepasoViewModel()
        review.start(context: container.viewContext, documentID: id, currentParagraphID: target.id, client: ReaderAPI())
        review.prepare(try XCTUnwrap(review.readableSections.first))
        XCTAssertNil(review.sectionProblem)
        review.generate()
        XCTAssertEqual(review.phase, .consent)
    }

    @MainActor
    func testLegacyV1StoreMigratesAndKeepsDocumentsProgressAndParagraphs() async throws {
        let fixture = try SQLiteTestFixture(label: "V1Migration")
        defer { fixture.cleanUp() }
        let documentID = UUID()
        let paragraphIDs = [UUID(), UUID()]
        try writeLegacyStore(in: fixture, documentID: documentID, paragraphIDs: paragraphIDs)

        let container = try await makeStore(storeURL: fixture.storeURL)
        let context = container.viewContext
        fixture.track(context)
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let document = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(document.id, documentID)
        XCTAssertEqual(document.originalText, "Uno.\n\nDos.")
        XCTAssertEqual(document.orderedParagraphs.map(\.id), paragraphIDs)
        XCTAssertEqual(document.resumableParagraphID, paragraphIDs[1])
        XCTAssertEqual(document.format, .txt)
        XCTAssertEqual(document.importState, .ready)
        XCTAssertEqual(document.importTotal, 0)

        let session = ReviewSession(context: context)
        session.id = UUID()
        session.createdAt = .now
        session.sectionIndex = 0
        session.sectionTitle = "Migrada"
        session.firstParagraphID = paragraphIDs[0]
        session.lastParagraphID = paragraphIDs[1]
        session.questionsData = Data("[]".utf8)
        session.document = document
        try context.save()
        XCTAssertEqual(document.reviews.count, 1)
    }

    @MainActor
    /// Tests default to an in-memory store so a run never reads or writes the
    /// simulator's real Margen.sqlite. Pass an explicit `storeURL` to test
    /// on-disk behavior, like migration.
    private func makeStore(storeURL: URL? = nil) async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(storeURL: storeURL, inMemory: storeURL == nil)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    @MainActor
    private func fetchDocument(id: UUID, in context: NSManagedObjectContext) throws -> ReadingDocument {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try XCTUnwrap(context.fetch(request).first)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func makePDF(
        at url: URL,
        pages: Int,
        text: (Int) -> String?
    ) throws {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 400))
        try renderer.writePDF(to: url) { context in
            for page in 0..<pages {
                context.beginPage()
                if let value = text(page) {
                    (value as NSString).draw(
                        at: CGPoint(x: 24, y: 24),
                        withAttributes: [.font: UIFont.systemFont(ofSize: 15)]
                    )
                }
            }
        }
    }

    @MainActor
    private func writeLegacyStore(in fixture: SQLiteTestFixture, documentID: UUID, paragraphIDs: [UUID]) throws {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: Persistence.makeLegacyModel())
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: fixture.storeURL, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        fixture.track(context)

        let document = NSEntityDescription.insertNewObject(forEntityName: "ReadingDocument", into: context)
        document.setValue(documentID, forKey: "id")
        document.setValue("Legado", forKey: "title")
        document.setValue(Date(timeIntervalSince1970: 1_700_000_000), forKey: "importedAt")
        document.setValue("Uno.\n\nDos.", forKey: "originalText")
        document.setValue(paragraphIDs[1], forKey: "lastParagraphID")

        let relationship = document.entity.relationshipsByName["paragraphs"]!
        let paragraphs = NSMutableSet()
        for (index, text) in ["Uno.", "Dos."].enumerated() {
            let paragraph = NSEntityDescription.insertNewObject(forEntityName: "ReadingParagraph", into: context)
            paragraph.setValue(paragraphIDs[index], forKey: "id")
            paragraph.setValue(Int64(index), forKey: "position")
            paragraph.setValue(text, forKey: "text")
            paragraphs.add(paragraph)
        }
        document.setValue(paragraphs, forKey: relationship.name)
        try context.save()
        try fixture.closeStore()
    }

    static let sampleEPUB = """
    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
    """
}
