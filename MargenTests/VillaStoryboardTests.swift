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

// MARK: - Extended Villa acceptance

extension VillaStoryboardTests {
    /// Same data, UIKit runtime, dimensions and appearance on both sides.
    /// Pixel metrics are diagnostics; geometry assertions independently detect drift.
    func testSevenStoryboardsAgainstOriginalUIKitInBothAppearances() async throws {
        let store = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(store)
        let doc = makeDocument(in: store.viewContext)
        doc.title = "Ideas para comprender el mundo"
        let paragraph = ReadingParagraph(context: store.viewContext)
        paragraph.id = UUID()
        paragraph.text = "Comprender una idea es poder explicarla con tus propias palabras."
        paragraph.kindRaw = ParagraphKind.body.rawValue
        paragraph.document = doc
        paragraph.position = 0
        paragraph.sectionIndex = 0
        paragraph.orderInSection = 0
        paragraph.sectionTitle = "Primera sección"
        try store.viewContext.save()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 180, height: 280)).image { ctx in
            UIColor.systemOrange.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 180, height: 280))
            UIColor.systemPurple.setFill(); ctx.fill(CGRect(x: 20, y: 20, width: 80, height: 180))
        }
        let pdf = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 180, height: 280)).writePDF(to: pdf) { ctx in
            ctx.beginPage()
            ctx.beginPage()
            UIColor.systemPurple.setFill()
            ctx.cgContext.fill(CGRect(x: 15, y: 20, width: 100, height: 170))
            ("Página dos" as NSString).draw(at: CGPoint(x: 20, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
        }
        defer { try? FileManager.default.removeItem(at: pdf) }
        var report: [[String: Any]] = []
        for width: CGFloat in [320, 402] {
            for theme in [UIUserInterfaceStyle.light, .dark] {
                let folio = ReaderFolioViewController.fromStoryboard(document: doc) { _ in }
                let oldFolio = VillaReferenceReaderFolioViewController(document: doc) { _ in }
                folio.configure(state: .hidden, section: "Primera sección", followsNarration: true)
                oldFolio.configure(state: .hidden, section: "Primera sección", followsNarration: true)
                let sections = [DocumentSection(index: 0, title: "Primera sección"), DocumentSection(index: 1, title: "Una sección con un título extenso que debe ajustarse sin recortarse")]
                let annotation = ReaderAnnotation(context: store.viewContext)
                annotation.noteText = "Mi explicación de la lectura."
                let oldBookmarks = VillaReferenceReaderContentsViewController(sections: sections, currentIndex: 0, bookmarks: [.init(paragraphID: paragraph.id, blockIndex: 3, title: "Mi marcador", detail: "Fragmento guardado")], annotations: [])
                let newBookmarks = ReaderContentsViewController.fromStoryboard(sections: sections, currentIndex: 0, bookmarks: [.init(paragraphID: paragraph.id, blockIndex: 3, title: "Mi marcador", detail: "Fragmento guardado")], annotations: [])
                let oldNotes = VillaReferenceReaderContentsViewController(sections: sections, currentIndex: 0, bookmarks: [], annotations: [.init(annotation: annotation, title: "Una idea para recordar", detail: paragraph.text)])
                let newNotes = ReaderContentsViewController.fromStoryboard(sections: sections, currentIndex: 0, bookmarks: [], annotations: [.init(annotation: annotation, title: "Una idea para recordar", detail: paragraph.text)])
                func select(_ segment: Int, in controller: UIViewController) {
                    controller.loadViewIfNeeded()
                    func find(_ view: UIView) -> UIButton? {
                        if view.accessibilityIdentifier == "reader.contents.segment.\(segment)" { return view as? UIButton }
                        return view.subviews.lazy.compactMap { find($0) }.first
                    }
                    find(controller.view)?.sendActions(for: .primaryActionTriggered)
                }
                select(1, in: oldBookmarks); select(1, in: newBookmarks)
                select(2, in: oldNotes); select(2, in: newNotes)
                let pairs: [(String, UIViewController, UIViewController)] = [
                    ("editor", VillaReferenceNoteEditorViewController(note: paragraph.text), NoteEditorViewController.fromStoryboard(note: paragraph.text)),
                    ("detalle", VillaReferenceReaderNoteDetailViewController(note: "Mi interpretación de la lectura.", quote: paragraph.text, canLocateQuote: true), ReaderNoteDetailViewController.fromStoryboard(note: "Mi interpretación de la lectura.", quote: paragraph.text, canLocateQuote: true)),
                    ("imagen", VillaReferenceImagePreviewViewController(image: image), ImagePreviewViewController.fromStoryboard(image: image)),
                    ("pdf", VillaReferencePDFPageImageViewController(url: pdf, pageIndex: 1), PDFPageImageViewController.fromStoryboard(url: pdf, pageIndex: 1)),
                    ("busqueda", VillaReferenceBookSearchViewController(documentID: doc.id, context: store.viewContext, initialQuery: "idea"), BookSearchViewController.fromStoryboard(documentID: doc.id, context: store.viewContext, initialQuery: "idea")),
                    ("contenidos", VillaReferenceReaderContentsViewController(sections: sections, currentIndex: 0, bookmarks: [], annotations: []), ReaderContentsViewController.fromStoryboard(sections: sections, currentIndex: 0, bookmarks: [], annotations: [])),
                    ("contenidos-vacio", VillaReferenceReaderContentsViewController(sections: [], currentIndex: nil, bookmarks: [], annotations: []), ReaderContentsViewController.fromStoryboard(sections: [], currentIndex: nil, bookmarks: [], annotations: [])),
                    ("marcadores", oldBookmarks, newBookmarks),
                    ("notas", oldNotes, newNotes),
                    ("narracion", oldFolio, folio),
                ]
                for (name, old, new) in pairs {
                    let label = "villa-\(name)-\(Int(width))-\(theme == .dark ? "oscuro" : "claro")"
                    let reference = try await renderVilla(old, width: width, theme: theme, waitForPDF: name == "pdf")
                    let candidate = try await renderVilla(new, width: width, theme: theme, waitForPDF: name == "pdf")
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1
                    let comparison = UIGraphicsImageRenderer(size: CGSize(width: width * 2, height: 874), format: format).image { _ in
                        reference.image.draw(at: .zero)
                        candidate.image.draw(at: CGPoint(x: width, y: 0))
                    }
                    let attachment = XCTAttachment(image: comparison)
                    attachment.name = label + "-UIKit-izquierda-Storyboard-derecha"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    let metric = try villaPixelDifference(reference.image, candidate.image)
                    report.append(["scene": name, "width": Int(width), "theme": theme == .dark ? "dark" : "light", "meanChannelDifference": metric,
                                   "referenceFrames": reference.frames, "storyboardFrames": candidate.frames])
                    // Controls shared by both implementations must keep their geometry.
                    for key in reference.frames.keys.sorted() where candidate.frames[key] != nil {
                        let a = reference.frames[key]!, b = candidate.frames[key]!
                        XCTAssertEqual(a[0], b[0], accuracy: 1, "\(label): \(key) x")
                        XCTAssertEqual(a[1], b[1], accuracy: 1, "\(label): \(key) y")
                        XCTAssertEqual(a[2], b[2], accuracy: 1, "\(label): \(key) width")
                        XCTAssertEqual(a[3], b[3], accuracy: 1, "\(label): \(key) height")
                    }
                }
            }
        }
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "villa-comparacion-UIKit-storyboard.json"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testEditorSavesOnceAndCancelDoesNotOverwriteTheSavedNote() async throws {
        let original = "Nota conservada"
        let root = UIViewController()
        let window = try villaWindow(width: 402)
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        var saved = original
        var count = 0
        let editor = NoteEditorViewController.fromStoryboard(note: original)
        let didSave = expectation(description: "El lector recibe una sola escritura")
        editor.onSave = { saved = $0; count += 1; didSave.fulfill() }
        root.present(UINavigationController(rootViewController: editor), animated: false)
        await villaSettle(0.3)
        let text = try XCTUnwrap(editor.value(forKey: "textView") as? UITextView)
        text.text = "  " + String(repeating: "Una idea importante. ", count: 200) + "  "
        let expected = text.text.trimmingCharacters(in: .whitespacesAndNewlines)
        editor.perform(NSSelectorFromString("saveNote"))
        editor.perform(NSSelectorFromString("saveNote"))
        await fulfillment(of: [didSave], timeout: 4)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(saved, expected)
        await villaSettle(0.2)
        let cancel = NoteEditorViewController.fromStoryboard(note: saved)
        cancel.onSave = { _ in XCTFail("Cancelar no debe guardar") }
        root.present(UINavigationController(rootViewController: cancel), animated: false)
        await villaSettle(0.3)
        let changed = try XCTUnwrap(cancel.value(forKey: "textView") as? UITextView)
        changed.text = "Edición descartada"
        cancel.perform(NSSelectorFromString("cancelEditing"))
        let deadline = Date().addingTimeInterval(5)
        while root.presentedViewController != nil && Date() < deadline {
            await villaSettle(0.05)
        }
        XCTAssertEqual(saved, expected)
        XCTAssertNil(root.presentedViewController)
    }

    func testNoteDeletionRequiresConfirmationAndEditingUsesItsCallback() async throws {
        let note = ReaderNoteDetailViewController.fromStoryboard(note: "Nota", quote: "Cita", canLocateQuote: true)
        var deleted = false, edited = false
        note.onDelete = { deleted = true }
        note.onEdit = { edited = true }
        let window = try villaWindow(width: 320)
        window.rootViewController = UINavigationController(rootViewController: note)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil }
        await villaSettle(0.2)
        XCTAssertTrue(note.view.window === window)
        note.perform(NSSelectorFromString("editRequested"))
        XCTAssertTrue(edited)
        note.perform(NSSelectorFromString("confirmDeletion"))
        await villaSettle(0.4)
        let alert = try XCTUnwrap(note.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.actions.map(\.style), [.cancel, .destructive])
        XCTAssertEqual(alert.actions.map(\.title), ["Cancelar", "Eliminar"])
        XCTAssertFalse(deleted, "Abrir la confirmación no elimina datos")
        alert.dismiss(animated: false)
        await villaSettle(0.1)
        XCTAssertFalse(deleted)
    }

    func testPDFActuallyRendersTheSecondPageAndFitsTheViewport() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 120, height: 240)).writePDF(to: url) { context in
            context.beginPage(); UIColor.red.setFill(); context.cgContext.fill(CGRect(x: 0, y: 0, width: 120, height: 240))
            context.beginPage(); UIColor.blue.setFill(); context.cgContext.fill(CGRect(x: 0, y: 0, width: 120, height: 240))
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let controller = PDFPageImageViewController.fromStoryboard(url: url, pageIndex: 1)
        _ = try await renderVilla(controller, width: 320, theme: .light, waitForPDF: true)
        let image = try XCTUnwrap(controller.value(forKey: "imageView") as? UIImageView)
        let cg = try XCTUnwrap(image.image?.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertGreaterThan(pixel[2], pixel[0], "Debe renderizar la segunda página azul, no la primera roja")
        XCTAssertEqual(image.bounds.width / image.bounds.height, 0.5, accuracy: 0.01)
    }

    func testLongContentAndAccessibleTextRemainScrollableAt320Points() async throws {
        for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            let detail = ReaderNoteDetailViewController.fromStoryboard(note: String(repeating: "Interpretación personal. ", count: 150), quote: String(repeating: "Fragmento original. ", count: 100), canLocateQuote: false)
            detail.traitOverrides.preferredContentSizeCategory = category
            _ = try await renderVilla(detail, width: 320, theme: .dark)
            let stack = try XCTUnwrap(detail.value(forKey: "stack") as? UIStackView)
            let scroll = try XCTUnwrap(stack.superview as? UIScrollView)
            XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height)
            XCTAssertLessThanOrEqual(scroll.contentSize.width, scroll.bounds.width + 1)
            let jump = try XCTUnwrap(detail.value(forKey: "jump") as? UIButton)
            XCTAssertFalse(jump.isEnabled)
            for button in stack.arrangedSubviews.compactMap({ $0 as? UIButton }) {
                XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
            }
        }
    }

    func testContentsRoutesSectionsBookmarksAndNotesWithoutMovingTheSavedPosition() async throws {
        let store = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(store)
        let document = makeDocument(in: store.viewContext)
        let saved = UUID()
        document.lastParagraphID = saved
        let section = DocumentSection(index: 2, title: "Capítulo con un título extenso para comprobar el ajuste")
        let bookmark = ReaderContentsViewController.BookmarkRow(paragraphID: saved, blockIndex: 7, title: "Mi marcador", detail: "Fragmento guardado")
        let annotation = ReaderAnnotation(context: store.viewContext)
        annotation.noteText = "Una nota personal"
        let row = ReaderContentsViewController.AnnotationRow(annotation: annotation, title: "Nota", detail: "Cita")
        let contents = ReaderContentsViewController.fromStoryboard(sections: [section], currentIndex: 2, bookmarks: [bookmark], annotations: [row])
        var selectedSection: Int?, selectedBlock: Int?, selectedNote: ReaderAnnotation?
        contents.onSelect = { selectedSection = $0.index }
        contents.onSelectBookmark = { selectedBlock = $0.blockIndex }
        contents.onSelectAnnotation = { selectedNote = $0.annotation }
        contents.loadViewIfNeeded()
        let table = try XCTUnwrap(contents.value(forKey: "table") as? UITableView)
        let selector = try XCTUnwrap(contents.value(forKey: "selector") as? UIStackView)
        let cell = contents.tableView(table, cellForRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(cell.accessibilityTraits.contains(.selected))
        contents.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(selectedSection, 2)
        (selector.arrangedSubviews[1] as? UIButton)?.sendActions(for: .primaryActionTriggered)
        contents.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertEqual(selectedBlock, 7)
        (selector.arrangedSubviews[2] as? UIButton)?.sendActions(for: .primaryActionTriggered)
        contents.tableView(table, didSelectRowAt: IndexPath(row: 0, section: 0))
        XCTAssertTrue(selectedNote === annotation)
        let swipe = try XCTUnwrap(contents.tableView(table, trailingSwipeActionsConfigurationForRowAt: IndexPath(row: 0, section: 0)))
        XCTAssertFalse(swipe.performsFirstActionWithFullSwipe)
        XCTAssertEqual(document.lastParagraphID, saved)
    }

    func testImagePreviewUsesTheOriginalTapDismissalWithoutAnAddedOverlay() {
        let controller = ImagePreviewViewController.fromStoryboard(image: UIImage())
        controller.loadViewIfNeeded()
        XCTAssertEqual(controller.view.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }.count, 1)
        XCTAssertFalse(controller.view.subviews.contains { $0 is UIButton })
    }

    func testImagePreviewFitsTheWholeImageAndCanZoomInBothOrientations() async throws {
        for size in [CGSize(width: 180, height: 280), CGSize(width: 280, height: 180)] {
            let image = UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor.orange.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            }
            let preview = ImagePreviewViewController.fromStoryboard(image: image)
            _ = try await renderVilla(preview, width: 320, theme: .dark)
            let scroll = try XCTUnwrap(preview.value(forKey: "scrollView") as? UIScrollView)
            let view = try XCTUnwrap(preview.value(forKey: "imageView") as? UIImageView)
            XCTAssertEqual(view.frame.minX, 0, accuracy: 1)
            XCTAssertEqual(view.frame.minY, 0, accuracy: 1)
            XCTAssertEqual(view.bounds.size, scroll.bounds.size)
            scroll.setZoomScale(2, animated: false)
            XCTAssertEqual(scroll.zoomScale, 2, accuracy: 0.01)
            XCTAssertGreaterThan(scroll.contentSize.width, scroll.bounds.width)
            scroll.setZoomScale(1, animated: false)
            XCTAssertEqual(scroll.zoomScale, 1, accuracy: 0.01)
        }
    }

    private func villaSettle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func villaWindow(width: CGFloat) throws -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try XCTUnwrap(scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 874)
        return window
    }

    private func renderVilla(_ controller: UIViewController, width: CGFloat, theme: UIUserInterfaceStyle,
                             waitForPDF: Bool = false) async throws -> (image: UIImage, frames: [String: [CGFloat]]) {
        // Golden images describe resting layouts, not intermediate keyboard frames.
        let animations = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(animations) }
        let window = try villaWindow(width: width)
        let previous = window.windowScene?.windows.first(where: \.isKeyWindow)
        window.overrideUserInterfaceStyle = theme
        let isImage = controller is ImagePreviewViewController || controller is VillaReferenceImagePreviewViewController
        let host = isImage ? controller : UINavigationController(rootViewController: controller)
        host.overrideUserInterfaceStyle = theme
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKey() }
        await villaSettle(0.15)
        controller.view.endEditing(true)
        await villaSettle(0.15)
        if controller is NoteEditorViewController || controller is VillaReferenceNoteEditorViewController {
            let deadline = Date().addingTimeInterval(3)
            while controller.view.keyboardLayoutGuide.layoutFrame.minY < controller.view.safeAreaLayoutGuide.layoutFrame.maxY - 1 && Date() < deadline {
                await villaSettle(0.05)
                host.view.layoutIfNeeded()
            }
        }
        XCTAssertTrue(controller.view.window === window)
        XCTAssertEqual(window.bounds.width, width, accuracy: 0.1)
        if waitForPDF {
            func renderedImage(in view: UIView) -> UIImage? {
                if let image = (view as? UIImageView)?.image { return image }
                return view.subviews.lazy.compactMap { renderedImage(in: $0) }.first
            }
            for _ in 0..<80 {
                if renderedImage(in: controller.view) != nil { break }
                await villaSettle(0.05)
            }
            XCTAssertNotNil(renderedImage(in: controller.view), "La página debe terminar de renderizar")
        }
        host.view.layoutIfNeeded()
        controller.view.layoutIfNeeded()
        var frames: [String: [CGFloat]] = [:]
        func collect(_ view: UIView) {
            let role: String? = view is UITableView ? "layout.table" : view is UISearchBar ? "layout.search" : view is UITextView ? "layout.editor" : nil
            if let role {
                let frame = view.convert(view.bounds, to: controller.view)
                frames[role] = [frame.minX, frame.minY, frame.width, frame.height]
            }
            if let id = view.accessibilityIdentifier, !id.isEmpty {
                let frame = view.convert(view.bounds, to: controller.view)
                frames[id] = [frame.minX, frame.minY, frame.width, frame.height]
            }
            for child in view.subviews { collect(child) }
        }
        collect(controller.view)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        return (image, frames)
    }

    private func villaPixelDifference(_ first: UIImage, _ second: UIImage) throws -> Double {
        let a = try XCTUnwrap(first.cgImage), b = try XCTUnwrap(second.cgImage)
        XCTAssertEqual(a.width, b.width); XCTAssertEqual(a.height, b.height)
        let count = a.width * a.height * 4
        var left = [UInt8](repeating: 0, count: count), right = left
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let ca = try XCTUnwrap(CGContext(data: &left, width: a.width, height: a.height, bitsPerComponent: 8, bytesPerRow: a.width * 4, space: space, bitmapInfo: info))
        let cb = try XCTUnwrap(CGContext(data: &right, width: b.width, height: b.height, bitsPerComponent: 8, bytesPerRow: b.width * 4, space: space, bitmapInfo: info))
        ca.draw(a, in: CGRect(x: 0, y: 0, width: a.width, height: a.height))
        cb.draw(b, in: CGRect(x: 0, y: 0, width: b.width, height: b.height))
        let error = zip(left, right).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
        return error / Double(count) / 255
    }
}


// MARK: - Original UIKit reference, d3a3aba (test target only)

private typealias VillaReferencePageStyle = MargenTheme.Companion

@MainActor
private final class VillaReferenceReaderContentsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    struct BookmarkRow {
        let paragraphID: UUID
        let blockIndex: Int
        let title: String
        let detail: String
    }

    struct AnnotationRow {
        let annotation: ReaderAnnotation
        let title: String
        let detail: String
    }

    private enum Segment: Int, CaseIterable {
        case index
        case bookmarks
        case annotations

        var title: String {
            switch self {
            case .index: "Índice"
            case .bookmarks: "Marcadores"
            case .annotations: "Notas"
            }
        }
    }

    let sections: [DocumentSection]
    let currentIndex: Int?
    var onSelect: ((DocumentSection) -> Void)?
    var onSelectBookmark: ((BookmarkRow) -> Void)?
    var onSelectAnnotation: ((AnnotationRow) -> Void)?
    var onDeleteAnnotation: ((AnnotationRow) -> Bool)?

    private let bookmarkRows: [BookmarkRow]
    private var annotationRows: [AnnotationRow]
    private var segment = Segment.index
    private let selector = UIStackView()
    private let table = UITableView(frame: .zero, style: .plain)

    init(
        sections: [DocumentSection],
        currentIndex: Int?,
        bookmarks: [BookmarkRow],
        annotations: [AnnotationRow]
    ) {
        self.sections = sections
        self.currentIndex = currentIndex
        self.bookmarkRows = bookmarks
        self.annotationRows = annotations
        super.init(nibName: nil, bundle: nil)
        title = "Contenidos"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func updateAnnotations(_ rows: [AnnotationRow]) {
        annotationRows = rows
        if isViewLoaded, segment == .annotations { table.reloadData() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)

        selector.spacing = 4
        selector.translatesAutoresizingMaskIntoConstraints = false
        selector.accessibilityIdentifier = "reader.contents.segments"
        selector.isLayoutMarginsRelativeArrangement = true
        selector.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)
        for destination in Segment.allCases {
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = "reader.contents.segment.\(destination.rawValue)"
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self] _ in
                self?.segment = destination
                self?.reload()
            }, for: .primaryActionTriggered)
            selector.addArrangedSubview(button)
        }
        renderSelector()

        table.backgroundColor = .clear
        table.separatorStyle = .singleLine
        table.separatorColor = MargenTheme.Companion.rule
        table.separatorInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        table.tableFooterView = UIView(frame: .zero)
        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 52
        table.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(selector)
        view.addSubview(table)
        NSLayoutConstraint.activate([
            selector.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            selector.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            selector.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),

            table.topAnchor.constraint(equalTo: selector.bottomAnchor, constant: 8),
            table.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),

        ])
    }

    private func renderSelector() {
        let palette = MargenTheme.TabContent.self
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        selector.axis = stacked ? .vertical : .horizontal
        selector.distribution = stacked ? .fill : .fillEqually
        for (option, view) in zip(Segment.allCases, selector.arrangedSubviews) {
            guard let button = view as? UIButton else { continue }
            let selected = option == segment
            var configuration = MargenTheme.Interface.action(
                option.title,
                fill: selected ? MargenTheme.Companion.selection : .clear,
                foreground: MargenTheme.Companion.text
            )
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
            configuration.titleAlignment = .center
            configuration.cornerStyle = .fixed
            configuration.background.cornerRadius = 8
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = palette.font(.footnote, weight: selected ? .bold : .semibold)
                return attributes
            }
            button.configuration = configuration
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    private func reload() {
        renderSelector()
        table.reloadData()
        let state: (isEmpty: Bool, title: String, detail: String, symbol: String)
        switch segment {
        case .index:
            state = (sections.isEmpty, "Sin secciones", "Este documento todavía no tiene secciones.", "list.bullet")
        case .bookmarks:
            state = (bookmarkRows.isEmpty, "Sin marcadores", "Usa «Agregar marcador» en el menú del lector.", "bookmark")
        case .annotations:
            state = (annotationRows.isEmpty, "Sin notas ni resaltados", "Selecciona texto para empezar.", "note.text")
        }
        table.backgroundView = state.isEmpty
            ? MargenTheme.Interface.emptyState(title: state.title, detail: state.detail, symbol: state.symbol)
            : nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch segment {
        case .index: return sections.count
        case .bookmarks: return bookmarkRows.count
        case .annotations: return annotationRows.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ContentsCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ContentsCell")
        var configuration = UIListContentConfiguration.subtitleCell()
        configuration.textProperties.numberOfLines = 0
        configuration.secondaryTextProperties.numberOfLines = 0
        configuration.textProperties.font = MargenTheme.TabContent.font(.body)
        configuration.textProperties.color = MargenTheme.Companion.text
        configuration.secondaryTextProperties.font = MargenTheme.TabContent.font(.footnote)
        configuration.secondaryTextProperties.color = MargenTheme.Companion.muted
        configuration.textToSecondaryTextVerticalPadding = 5

        let isCurrent = segment == .index && sections[indexPath.row].index == currentIndex
        configuration.imageProperties.tintColor = MargenTheme.Companion.marginal
        configuration.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        switch segment {
        case .index:
            let section = sections[indexPath.row]
            configuration.text = section.title
            configuration.secondaryText = isCurrent ? "Sección actual" : nil
            configuration.image = isCurrent ? UIImage(systemName: "bookmark.fill") : nil
        case .bookmarks:
            let row = bookmarkRows[indexPath.row]
            configuration.text = row.title
            configuration.textProperties.font = MargenTheme.TabContent.font(.body, weight: .semibold)
            configuration.secondaryText = row.detail
            configuration.secondaryTextProperties.font = MargenTheme.serif(.footnote)
            configuration.image = UIImage(systemName: "bookmark.fill")
        case .annotations:
            let row = annotationRows[indexPath.row]
            configuration.text = row.title
            configuration.textProperties.font = MargenTheme.TabContent.font(.body, weight: .semibold)
            configuration.secondaryText = row.detail
            configuration.secondaryTextProperties.font = MargenTheme.serif(.footnote)
            configuration.image = UIImage(systemName: row.annotation.noteText != nil ? "note.text" : "highlighter")
        }
        cell.contentConfiguration = configuration
        cell.accessoryType = isCurrent ? .none : .disclosureIndicator
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = isCurrent ? MargenTheme.Companion.selection : .clear
        background.cornerRadius = 7
        background.backgroundInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        cell.backgroundConfiguration = background
        cell.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        if segment == .annotations {
            cell.accessibilityHint = annotationRows[indexPath.row].annotation.noteText != nil
                ? "Abre el contenido de la nota" : "Abre el fragmento resaltado"
        } else {
            cell.accessibilityHint = nil
        }
        return cell
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard segment == .annotations, annotationRows.indices.contains(indexPath.row) else { return nil }
        let row = annotationRows[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Eliminar") { [weak self] _, _, completion in
            completion(self?.onDeleteAnnotation?(row) ?? false)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch segment {
        case .index:
            onSelect?(sections[indexPath.row])
        case .bookmarks:
            onSelectBookmark?(bookmarkRows[indexPath.row])
        case .annotations:
            onSelectAnnotation?(annotationRows[indexPath.row])
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            renderSelector()
            table.reloadData()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }
}


@MainActor
private final class VillaReferenceBookSearchViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    struct SearchResult: Identifiable {
        let id = UUID()
        let paragraphID: UUID
        let sectionIndex: Int64
        let sectionTitle: String
        let snippet: String
        let matchRange: NSRange
        let snippetMatch: NSRange
    }

    let documentID: UUID
    private let context: NSManagedObjectContext
    var onJump: ((UUID, NSRange) -> Void)?

    private let searchBar = UISearchBar()
    private let table = UITableView(frame: .zero, style: .plain)
    private var results: [SearchResult] = []

    static let maxResults = 80

    init(documentID: UUID, context: NSManagedObjectContext, initialQuery: String? = nil) {
        self.documentID = documentID
        self.context = context
        super.init(nibName: nil, bundle: nil)
        title = "Buscar en el libro"
        self.initialQuery = initialQuery
    }

    private var initialQuery: String?

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)

        searchBar.delegate = self
        searchBar.placeholder = "Palabra o frase"
        searchBar.searchBarStyle = .minimal
        searchBar.tintColor = MargenTheme.Companion.marginal
        searchBar.searchTextField.font = MargenTheme.TabContent.font(.callout)
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.searchTextField.backgroundColor = MargenTheme.Companion.inset
        searchBar.searchTextField.accessibilityLabel = "Buscar en el libro"
        searchBar.translatesAutoresizingMaskIntoConstraints = false

        table.backgroundColor = .clear
        table.separatorStyle = .singleLine
        table.separatorColor = MargenTheme.Companion.rule
        table.separatorInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        table.tableFooterView = UIView(frame: .zero)
        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 60
        table.keyboardDismissMode = .onDrag
        table.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchBar)
        view.addSubview(table)
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            table.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

        ])

        if let initialQuery, !initialQuery.isEmpty {
            searchBar.text = initialQuery
            search(for: initialQuery)
        } else {
            search(for: "")
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        search(for: searchBar.text ?? "")
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            search(for: "")
        }
    }

    /// Searches the stored paragraphs of this document only, so results can
    /// never leave the source book.
    func search(for query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            table.backgroundView = MargenTheme.Interface.emptyState(
                title: "Busca en el libro", detail: "Escribe una palabra o frase para buscar.", symbol: "magnifyingglass"
            )
            table.reloadData()
            return
        }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document.id == %@ AND kindRaw != %@ AND text CONTAINS[cd] %@",
            documentID as CVarArg,
            ParagraphKind.image.rawValue,
            trimmed
        )
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true)]
        request.fetchLimit = Self.maxResults
        let matches = (try? context.fetch(request)) ?? []

        results = matches.compactMap { paragraph in
            let text = paragraph.text
            let found = (text as NSString).range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive])
            guard found.location != NSNotFound, found.length > 0 else { return nil }
            let title = paragraph.sectionTitle ?? "Sección \(paragraph.sectionIndex + 1)"
            let snippet = Self.snippet(text: text, range: found)
            return SearchResult(
                paragraphID: paragraph.id,
                sectionIndex: paragraph.sectionIndex,
                sectionTitle: title,
                snippet: snippet.text,
                matchRange: found,
                snippetMatch: snippet.match
            )
        }
        table.backgroundView = results.isEmpty
            ? MargenTheme.Interface.emptyState(
                title: "Sin resultados", detail: "Prueba otra palabra o frase en este libro.", symbol: "text.magnifyingglass"
            )
            : nil
        table.reloadData()
    }

    private static func snippet(text: String, range: NSRange) -> (text: String, match: NSRange) {
        let nsText = text as NSString
        let contextCharacters = 60
        let start = max(0, range.location - contextCharacters)
        let end = min(nsText.length, range.location + range.length + contextCharacters)
        var snippet = nsText.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
        if start > 0 { snippet = "…" + snippet }
        if end < nsText.length { snippet += "…" }
        return (snippet, NSRange(location: range.location - start + (start > 0 ? 1 : 0), length: range.length))
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "SearchCell")
        let result = results[indexPath.row]
        var configuration = UIListContentConfiguration.subtitleCell()
        let showSection = indexPath.row == 0 || results[indexPath.row - 1].sectionIndex != result.sectionIndex
        let snippet = NSMutableAttributedString(string: result.snippet, attributes: [
            .font: MargenTheme.serif(.subheadline),
            .foregroundColor: MargenTheme.Companion.text,
        ])
        if NSMaxRange(result.snippetMatch) <= snippet.length {
            snippet.addAttributes([
                .font: MargenTheme.serif(.subheadline, weight: .semibold),
                .backgroundColor: MargenTheme.Companion.selection,
            ], range: result.snippetMatch)
        }
        if showSection {
            configuration.text = result.sectionTitle
            configuration.secondaryAttributedText = snippet
        } else {
            configuration.attributedText = snippet
        }
        cell.accessibilityLabel = result.sectionTitle + ". " + result.snippet
        configuration.textProperties.numberOfLines = 0
        configuration.secondaryTextProperties.numberOfLines = 0
        configuration.textToSecondaryTextVerticalPadding = 5
        configuration.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        configuration.secondaryTextProperties.color = MargenTheme.Companion.muted
        configuration.textProperties.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        configuration.textProperties.color = MargenTheme.Companion.marginal
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = .clear
        cell.backgroundConfiguration = background
        configuration.secondaryTextProperties.font = MargenTheme.TabContent.font(.footnote)
        cell.contentConfiguration = configuration
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let result = results[indexPath.row]
        onJump?(result.paragraphID, result.matchRange)
    }
}


@MainActor
private final class VillaReferenceNoteEditorViewController: UIViewController {
    var onSave: ((String) -> Void)?

    private let textView = UITextView()
    private let initialText: String

    init(note: String) {
        initialText = note
        super.init(nibName: nil, bundle: nil)
        title = "Nota"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Cancelar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Guardar", primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let text = self.textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            self.dismiss(animated: true) {
                self.onSave?(text)
            }
        })

        textView.font = MargenTheme.TabContent.font(.body)
        textView.text = initialText
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = MargenTheme.Companion.text
        textView.tintColor = MargenTheme.Companion.marginal
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        MargenTheme.Interface.card(textView, fill: MargenTheme.Companion.surface)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        textView.becomeFirstResponder()
    }
}


@MainActor
private final class VillaReferenceReaderNoteDetailViewController: UIViewController {
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onJump: (() -> Void)?
    private let quote: String
    private let note = UILabel()
    private let canLocateQuote: Bool

    init(note text: String, quote: String, canLocateQuote: Bool) {
        self.quote = quote
        self.canLocateQuote = canLocateQuote
        super.init(nibName: nil, bundle: nil)
        note.text = text
        title = "Nota"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func setNote(_ text: String) { note.text = text }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Editar", primaryAction: UIAction { [weak self] _ in
            self?.onEdit?()
        })

        let quoteHeading = UILabel()
        quoteHeading.text = "Fragmento guardado"
        quoteHeading.font = MargenTheme.TabContent.font(.subheadline, weight: .semibold)
        quoteHeading.textColor = MargenTheme.Companion.text
        quoteHeading.adjustsFontForContentSizeCategory = true
        quoteHeading.numberOfLines = 0
        quoteHeading.accessibilityTraits = .header

        let quoteLabel = UILabel()
        quoteLabel.text = quote
        quoteLabel.font = MargenTheme.serif(.body)
        quoteLabel.textColor = MargenTheme.Companion.text
        quoteLabel.adjustsFontForContentSizeCategory = true
        quoteLabel.numberOfLines = 0
        note.font = MargenTheme.TabContent.font(.title3)
        note.textColor = MargenTheme.Companion.text
        note.adjustsFontForContentSizeCategory = true
        note.numberOfLines = 0
        note.accessibilityIdentifier = "reader.note.detail"

        let jump = UIButton(type: .system)
        jump.configuration = MargenTheme.Companion.primary("Ver en el texto", symbol: "arrow.turn.down.right")
        jump.isEnabled = canLocateQuote
        jump.addAction(UIAction { [weak self] _ in self?.onJump?() }, for: .primaryActionTriggered)

        let delete = UIButton(type: .system)
        delete.configuration = MargenTheme.Companion.link("Eliminar nota", symbol: "trash")
        delete.configuration?.baseForegroundColor = MargenTheme.Companion.destructiveText
        delete.addAction(UIAction { [weak self] _ in self?.confirmDeletion() }, for: .primaryActionTriggered)

        let quoteBody = UIStackView(arrangedSubviews: [quoteHeading, quoteLabel])
        quoteBody.axis = .vertical
        quoteBody.spacing = 6
        let margin = UIView()
        margin.backgroundColor = MargenTheme.Companion.marginal
        margin.widthAnchor.constraint(equalToConstant: 2).isActive = true
        let quotation = UIStackView(arrangedSubviews: [margin, quoteBody])
        quotation.spacing = 12
        let stack = UIStackView(arrangedSubviews: [note, quotation, jump, delete])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(24, after: note)
        stack.setCustomSpacing(20, after: quotation)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            jump.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            delete.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    private func confirmDeletion() {
        let alert = UIAlertController(title: "¿Eliminar la nota?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        alert.addAction(UIAlertAction(title: "Eliminar", style: .destructive) { [weak self] _ in self?.onDelete?() })
        present(alert, animated: true)
    }
}


@MainActor
private final class VillaReferenceReaderFolioViewController: UIViewController {
    private typealias Style = MargenTheme.Companion

    private let document: ReadingDocument
    private let onFollowChange: (Bool) -> Void
    private let titleLabel = UILabel()
    private let sourceLabel = UILabel()
    private let listening = MargiView(context: .listening)
    private let artwork = CompanionDocumentArtworkView()
    private let transport = ReaderPlayerBarView()
    private let errorRow = ReaderSpeechErrorRow()
    private let stoppedLabel = UILabel()
    private let followsSwitch = UISwitch()
    private let followsRow = UIStackView()
    private var state = ReaderBottomBarState.hidden
    private var section: String?
    private var followsNarration = false
    var onClose: (() -> Void)?

    init(document: ReadingDocument, onFollowChange: @escaping (Bool) -> Void) {
        self.document = document
        self.onFollowChange = onFollowChange
        super.init(nibName: nil, bundle: nil)
        title = "Narración"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "reader.folio"
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.largeTitleDisplayMode = .never
        let close = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"), style: .plain, target: self, action: #selector(closeRequested)
        )
        close.accessibilityLabel = "Cerrar reproductor expandido"
        navigationItem.leftBarButtonItem = close

        Style.Typography.style(titleLabel, as: .largeTitle, weight: .bold)
        titleLabel.text = document.title
        titleLabel.numberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.accessibilityIdentifier = "reader.folio.title"
        titleLabel.accessibilityTraits.insert(.header)

        Style.Typography.style(sourceLabel, as: .subheadline)
        sourceLabel.textColor = Style.muted
        sourceLabel.numberOfLines = 0
        sourceLabel.accessibilityIdentifier = "reader.folio.source"

        Style.Typography.style(stoppedLabel, as: .subheadline, weight: .semibold)
        stoppedLabel.text = "Narración detenida"
        stoppedLabel.textColor = Style.muted
        stoppedLabel.accessibilityIdentifier = "reader.folio.stopped"

        let returnButton = UIButton(configuration: Style.link("Volver al lector", symbol: "book"), primaryAction: UIAction {
            [weak self] _ in self?.onClose?()
        })
        returnButton.contentHorizontalAlignment = .leading
        returnButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        returnButton.accessibilityIdentifier = "reader.folio.return"
        transport.useFolioTransport()

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, sourceLabel, makeScene(), transport, errorRow, stoppedLabel,
            makeFollowControl(), Style.divider(), returnButton,
        ])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(3, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.accessibilityIdentifier = "reader.folio.scroll"
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            stack.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 580),
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true
        render()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopListeningGesture()
    }

    @objc private func closeRequested() { onClose?() }

    private func makeScene() -> UIView {
        let scene = UIView()
        scene.accessibilityIdentifier = "reader.folio.scene"
        scene.layer.cornerCurve = .continuous
        MargenTheme.Interface.card(scene, fill: Style.warningFill, radius: 24)
        let shelf = UIView()
        shelf.backgroundColor = Style.formatTXT
        shelf.layer.cornerRadius = 24
        shelf.layer.cornerCurve = .continuous
        shelf.translatesAutoresizingMaskIntoConstraints = false
        shelf.accessibilityElementsHidden = true
        scene.addSubview(shelf)

        artwork.configure(document)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        listening.translatesAutoresizingMaskIntoConstraints = false
        scene.addSubview(artwork)
        scene.addSubview(listening)
        let proportionalCover = artwork.widthAnchor.constraint(equalTo: scene.widthAnchor, multiplier: 0.36)
        proportionalCover.priority = .defaultHigh
        let paddedHeight = scene.heightAnchor.constraint(equalTo: artwork.heightAnchor, constant: 26)
        paddedHeight.priority = UILayoutPriority(749)
        NSLayoutConstraint.activate([
            proportionalCover, paddedHeight,
            scene.heightAnchor.constraint(greaterThanOrEqualToConstant: 166),
            scene.heightAnchor.constraint(lessThanOrEqualToConstant: 240),
            shelf.leadingAnchor.constraint(equalTo: scene.centerXAnchor),
            shelf.topAnchor.constraint(equalTo: scene.centerYAnchor),
            shelf.trailingAnchor.constraint(equalTo: scene.trailingAnchor),
            shelf.bottomAnchor.constraint(equalTo: scene.bottomAnchor),
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 1.40),
            artwork.heightAnchor.constraint(lessThanOrEqualToConstant: 210),
            artwork.leadingAnchor.constraint(equalTo: scene.leadingAnchor, constant: 16),
            artwork.centerYAnchor.constraint(equalTo: scene.centerYAnchor),
            artwork.topAnchor.constraint(greaterThanOrEqualTo: scene.topAnchor, constant: 12),
            artwork.bottomAnchor.constraint(lessThanOrEqualTo: scene.bottomAnchor, constant: -12),
            listening.leadingAnchor.constraint(equalTo: artwork.trailingAnchor, constant: 4),
            listening.trailingAnchor.constraint(equalTo: scene.trailingAnchor, constant: -8),
            listening.topAnchor.constraint(equalTo: scene.topAnchor, constant: 6),
            listening.bottomAnchor.constraint(equalTo: scene.bottomAnchor, constant: -6),
        ])
        return scene
    }

    private func makeFollowControl() -> UIView {
        let title = UILabel()
        Style.Typography.style(title, as: .subheadline, weight: .semibold)
        title.text = "Seguir la narración"
        title.numberOfLines = 0
        title.isAccessibilityElement = false

        let subtitle = UILabel()
        Style.Typography.style(subtitle, as: .footnote)
        subtitle.text = "Mueve el texto cuando avanza la voz."
        subtitle.textColor = Style.muted
        subtitle.numberOfLines = 0

        let copy = UIStackView(arrangedSubviews: [title, subtitle])
        copy.axis = .vertical
        copy.spacing = 2

        followsSwitch.setContentHuggingPriority(.required, for: .horizontal)
        followsSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        followsSwitch.onTintColor = Style.olive
        followsSwitch.accessibilityLabel = "Seguir la narración"
        followsSwitch.accessibilityIdentifier = "reader.folio.follow"
        followsSwitch.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            followsNarration = followsSwitch.isOn
            onFollowChange(followsNarration)
        }, for: .valueChanged)

        let switchArea = UIStackView(arrangedSubviews: [followsSwitch, UIView()])
        switchArea.alignment = .center
        switchArea.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let switchWidth = followsSwitch.frame(forAlignmentRect: CGRect(origin: .zero, size: followsSwitch.intrinsicContentSize)).width
        switchArea.widthAnchor.constraint(greaterThanOrEqualToConstant: ceil(switchWidth) + 2).isActive = true

        followsRow.addArrangedSubview(copy)
        followsRow.addArrangedSubview(switchArea)
        followsRow.spacing = 8
        updateFollowLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: VillaReferenceReaderFolioViewController, _) in
            controller.updateFollowLayout()
        }
        return followsRow
    }

    private func updateFollowLayout() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        followsRow.axis = accessible ? .vertical : .horizontal
        followsRow.alignment = accessible ? .fill : .center
    }

    func configure(state: ReaderBottomBarState, section: String?, followsNarration: Bool) {
        self.state = state
        self.section = section
        self.followsNarration = followsNarration
        if isViewLoaded { render() }
    }

    private func render() {
        let source = state.player?.sourceLabel
        sourceLabel.text = [section, source].compactMap { $0 }.joined(separator: " · ")
        sourceLabel.isHidden = sourceLabel.text?.isEmpty != false
        transport.isHidden = state.player == nil
        if let player = state.player { transport.configure(player) }
        errorRow.isHidden = state.speechError == nil
        if let error = state.speechError { errorRow.configure(error) }
        stoppedLabel.isHidden = state.player != nil || state.speechError != nil
        followsSwitch.setOn(followsNarration, animated: false)
        listening.setContext(state.speechError == nil ? .listening : .reviewResult(hasMistakes: true), animated: false)
    }

    func updatePlayback(elapsed: TimeInterval, remaining: TimeInterval?) {
        guard isViewLoaded, !transport.isHidden else { return }
        transport.updatePlayback(elapsed: elapsed, remaining: remaining)
    }

    func playListeningGesture() { listening.play(.listening) }
    func stopListeningGesture() { listening.stopGesture() }
}


@MainActor
private final class VillaReferenceImagePreviewViewController: UIViewController, UIScrollViewDelegate {
    private let image: UIImage
    private let scrollView = UIScrollView()
    private let imageView = UIImageView(image: nil)

    init(image: UIImage) {
        self.image = image
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissPreview))
        view.addGestureRecognizer(tap)

        isAccessibilityElement = true
        accessibilityLabel = "Imagen del documento"
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Cerrar") { [weak self] _ in
            self?.dismissPreview()
            return true
        }]

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerYAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func dismissPreview() -> Void {
        dismiss(animated: true)
    }
}


@MainActor
private final class VillaReferencePDFPageImageViewController: UIViewController, UIScrollViewDelegate {
    let url: URL
    let pageIndex: Int

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var lastViewport: CGSize = .zero

    init(url: URL, pageIndex: Int) {
        self.url = url
        self.pageIndex = pageIndex
        super.init(nibName: nil, bundle: nil)
        title = "Página \(pageIndex + 1)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = VillaReferencePageStyle.inset
        VillaReferencePageStyle.styleNavigation(navigationItem)
        let close = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        close.accessibilityLabel = "Cerrar vista previa"
        navigationItem.rightBarButtonItem = close

        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.accessibilityIdentifier = "pdf.preview.viewport"
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Página \(pageIndex + 1) del PDF"
        imageView.accessibilityIdentifier = "pdf.preview.page"
        scrollView.addSubview(imageView)

        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        load()
    }

    private func load() {
        let source = url
        let index = pageIndex
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rendered: UIImage? = {
                guard let pdf = PDFDocument(url: source),
                      !pdf.isLocked,
                      let page = pdf.page(at: index)
                else { return nil }
                let crop = page.bounds(for: .cropBox).size
                let rotated = page.rotation % 180 != 0
                let width = rotated ? crop.height : crop.width
                let height = rotated ? crop.width : crop.height
                guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
                let scale = min(1_400 / width, 1_800 / height)
                let size = CGSize(width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
                return page.thumbnail(of: size, for: .cropBox)
            }()
            DispatchQueue.main.async {
                guard let self else { return }
                self.spinner.stopAnimating()
                self.spinner.isHidden = true
                if let rendered {
                    self.imageView.image = rendered
                    self.fitPageIfNeeded()
                } else {
                    self.presentUnavailable("La página no está disponible o el PDF está protegido.")
                }
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitPageIfNeeded()
    }

    private func fitPageIfNeeded() {
        let viewport = scrollView.bounds.size
        guard let image = imageView.image,
              image.size.width > 0, image.size.height > 0,
              viewport.width > 28, viewport.height > 28,
              viewport != lastViewport else { return }
        lastViewport = viewport
        let fit = min((viewport.width - 28) / image.size.width, (viewport.height - 28) / image.size.height)
        scrollView.setZoomScale(1, animated: false)
        let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        imageView.frame = CGRect(origin: .zero, size: size)
        scrollView.contentSize = size
        centerPage()
        scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: -scrollView.contentInset.top)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPage()
    }

    private func centerPage() {
        let viewport = scrollView.bounds.size
        let size = imageView.frame.size
        let horizontal = max(0, (viewport.width - size.width) / 2)
        let vertical = max(0, (viewport.height - size.height) / 2)
        scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    private func presentUnavailable(_ message: String) {
        let state = MargenTheme.Interface.emptyState(title: "Página no disponible", detail: message, symbol: "doc.questionmark")
        state.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(state)
        NSLayoutConstraint.activate([
            state.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            state.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            state.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            state.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        scrollView.isHidden = true
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}
