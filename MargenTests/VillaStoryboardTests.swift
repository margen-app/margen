import CoreData
import PDFKit
import UIKit
import XCTest
@testable import Margen

/// Exercises the actual storyboard entry points used by the reader.
@MainActor
final class VillaStoryboardTests: XCTestCase {
    func testNoteEditorLoadsInitialTextAndKeepsSaveAndCancelConnected() throws {
        let text = String(repeating: "Una nota extensa. ", count: 100)
        let controller = NoteEditorViewController.fromStoryboard(note: text)
        controller.loadViewIfNeeded()
        let editor = try XCTUnwrap(controller.value(forKey: "textView") as? UITextView)
        XCTAssertEqual(editor.text, text)
        XCTAssertEqual(controller.navigationItem.leftBarButtonItem?.action, NSSelectorFromString("cancelEditing"))
        XCTAssertEqual(controller.navigationItem.rightBarButtonItem?.action, NSSelectorFromString("saveNote"))
        XCTAssertNotNil(editor.superview)
    }

    func testNoteDetailRejectsAnUnlocatableQuoteAndCanUpdateBeforeLoading() throws {
        let controller = ReaderNoteDetailViewController.fromStoryboard(note: "Anterior", quote: "Cita", canLocateQuote: false)
        controller.setNote("Actualizada")
        var jumped = false
        controller.onJump = { jumped = true }
        controller.loadViewIfNeeded()
        let note = try XCTUnwrap(controller.value(forKey: "note") as? UILabel)
        let jump = try XCTUnwrap(controller.value(forKey: "jump") as? UIButton)
        XCTAssertEqual(note.text, "Actualizada")
        XCTAssertFalse(jump.isEnabled)
        controller.perform(NSSelectorFromString("jumpRequested"))
        XCTAssertFalse(jumped)
    }

    func testNoteDetailReturnsTheLocateActionOnce() {
        let controller = ReaderNoteDetailViewController.fromStoryboard(note: "Nota", quote: "Cita", canLocateQuote: true)
        var count = 0
        controller.onJump = { count += 1 }
        controller.loadViewIfNeeded()
        controller.perform(NSSelectorFromString("jumpRequested"))
        XCTAssertEqual(count, 1)
    }

    func testImagePreviewPreservesBothImageOrientationsAndItsZoomDelegate() throws {
        for size in [CGSize(width: 40, height: 80), CGSize(width: 80, height: 40)] {
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor.orange.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            let controller = ImagePreviewViewController.fromStoryboard(image: image)
            controller.loadViewIfNeeded()
            let scroll = try XCTUnwrap(controller.value(forKey: "scrollView") as? UIScrollView)
            let preview = try XCTUnwrap(controller.value(forKey: "imageView") as? UIImageView)
            XCTAssertEqual(preview.image?.size, size)
            XCTAssertTrue(scroll.delegate === controller)
            XCTAssertTrue(controller.viewForZooming(in: scroll) === preview)
            XCTAssertEqual(scroll.maximumZoomScale, 5)
        }
    }

    func testPDFStoryboardRetainsTheRequestedNonFirstPage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 300))
        try renderer.writePDF(to: url) { context in
            context.beginPage()
            context.beginPage()
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let controller = PDFPageImageViewController.fromStoryboard(url: url, pageIndex: 1)
        controller.loadViewIfNeeded()
        XCTAssertEqual(controller.url, url)
        XCTAssertEqual(controller.pageIndex, 1)
        XCTAssertEqual(controller.title, "Página 2")
        let scroll = try XCTUnwrap(controller.value(forKey: "scrollView") as? UIScrollView)
        XCTAssertTrue(scroll.delegate === controller)
        XCTAssertNotNil(controller.navigationItem.rightBarButtonItem)
    }

    func testSearchStartsWithTheRealQueryAndReturnsItsParagraphAndUTF16Range() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let document = makeDocument(in: container.viewContext)
        let paragraph = ReadingParagraph(context: container.viewContext)
        paragraph.id = UUID()
        paragraph.text = "La fotosíntesis transforma energía."
        paragraph.kindRaw = ParagraphKind.body.rawValue
        paragraph.position = 0
        paragraph.sectionIndex = 0
        paragraph.orderInSection = 0
        paragraph.sectionTitle = "Sección"
        paragraph.document = document
        try container.viewContext.save()
        let search = BookSearchViewController.fromStoryboard(documentID: document.id, context: container.viewContext, initialQuery: "fotosíntesis")
        search.loadViewIfNeeded()
        let table = try XCTUnwrap(search.value(forKey: "table") as? UITableView)
        XCTAssertEqual(search.tableView(table, numberOfRowsInSection: 0), 1)
        var received: (UUID, NSRange)?
        search.onJump = { received = ($0, $1) }
        search.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(received?.0, paragraph.id)
        XCTAssertEqual(received?.1, (paragraph.text as NSString).range(of: "fotosíntesis"))
        search.search(for: "inexistente")
        XCTAssertEqual(search.tableView(table, numberOfRowsInSection: 0), 0)
    }

    func testContentsLoadsEmptySegmentsWithItsRealTableDelegate() throws {
        let controller = ReaderContentsViewController.fromStoryboard(sections: [], currentIndex: nil, bookmarks: [], annotations: [])
        controller.loadViewIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "table") as? UITableView)
        let selector = try XCTUnwrap(controller.value(forKey: "selector") as? UIStackView)
        XCTAssertTrue(table.delegate === controller)
        XCTAssertTrue(table.dataSource === controller)
        XCTAssertEqual(selector.arrangedSubviews.count, 3)
        for button in selector.arrangedSubviews.compactMap({ $0 as? UIButton }) {
            button.sendActions(for: .primaryActionTriggered)
            XCTAssertTrue(button.accessibilityTraits.contains(.selected))
            XCTAssertEqual(controller.tableView(table, numberOfRowsInSection: 0), 0)
        }
    }

    func testNarrationStoryboardPropagatesFollowAndCloseWithoutChangingPosition() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let document = makeDocument(in: container.viewContext)
        let saved = UUID()
        document.lastParagraphID = saved
        var following = false
        var closed = false
        let folio = ReaderFolioViewController.fromStoryboard(document: document) { following = $0 }
        folio.onClose = { closed = true }
        folio.configure(state: .hidden, section: "Sección", followsNarration: false)
        folio.loadViewIfNeeded()
        let toggle = try XCTUnwrap(folio.value(forKey: "followsSwitch") as? UISwitch)
        toggle.isOn = true
        toggle.sendActions(for: .valueChanged)
        XCTAssertTrue(following)
        folio.perform(NSSelectorFromString("closeRequested"))
        XCTAssertTrue(closed)
        XCTAssertEqual(document.lastParagraphID, saved)
    }

    func testContentsShowsTheEmptyStateAfterTheLastAnnotationIsRemoved() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let annotation = ReaderAnnotation(context: container.viewContext)
        let controller = ReaderContentsViewController.fromStoryboard(
            sections: [], currentIndex: nil, bookmarks: [],
            annotations: [.init(annotation: annotation, title: "Nota", detail: "Cita")])
        controller.loadViewIfNeeded()
        let table = try XCTUnwrap(controller.value(forKey: "table") as? UITableView)
        let selector = try XCTUnwrap(controller.value(forKey: "selector") as? UIStackView)
        let notes = try XCTUnwrap(selector.arrangedSubviews.last as? UIButton)
        notes.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(controller.tableView(table, numberOfRowsInSection: 0), 1)
        XCTAssertNil(table.backgroundView)
        controller.updateAnnotations([])
        XCTAssertEqual(controller.tableView(table, numberOfRowsInSection: 0), 0)
        XCTAssertNotNil(table.backgroundView)
    }

    private func makeDocument(in context: NSManagedObjectContext) -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Documento de prueba"
        document.originalText = "Texto de prueba."
        document.importedAt = .now
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        return document
    }
}
