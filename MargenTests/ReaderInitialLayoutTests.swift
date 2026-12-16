import CoreData
import UIKit
import XCTest
@testable import Margen

/// Drives the real `ReaderViewController` inside a window at the host screen's
/// size, over real imported fixtures, and asserts what is actually on screen:
/// exact text with positive frames that intersect the visible region, in both
/// display modes, on the first screenful and on a later page, plus the Índice
/// bar state and section jumps, and a live import-opening callback.
@MainActor
final class ReaderInitialLayoutTests: XCTestCase {
    private var savedContext: NSManagedObjectContext?
    private var savedImporter: ImportCoordinator?
    private var savedMode: String?
    private var window: UIWindow?

    override func setUpWithError() throws {
        try super.setUpWithError()
        savedContext = AppServices.context
        savedImporter = AppServices.importer
        savedMode = UserDefaults.standard.string(forKey: "readerDisplayMode")
        UserDefaults.standard.removeObject(forKey: "readerDisplayMode")
    }

    override func tearDownWithError() throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        AppServices.context = savedContext
        AppServices.importer = savedImporter
        if let savedMode {
            UserDefaults.standard.set(savedMode, forKey: "readerDisplayMode")
        } else {
            UserDefaults.standard.removeObject(forKey: "readerDisplayMode")
        }
        try super.tearDownWithError()
    }

    // MARK: - Scroll mode, fresh import

    @MainActor
    func testFreshTXTImportShowsVisibleTextImmediatelyInScrollMode() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)

        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.2)

        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertEqual(evidence.rowCount, 40, "The first window should be resident.")
        XCTAssertGreaterThanOrEqual(evidence.visibleTexts.count, 1, "No text is on screen.")
        XCTAssertGreaterThan(evidence.tableHeight, 300, "The reading surface collapsed.")
        XCTAssertGreaterThan(evidence.containerHeight, 300, "The reader container collapsed.")

        let firstFrame = try XCTUnwrap(
            evidence.textFrames.first { $0.text.contains("Párrafo número 0 del libro de prueba.") },
            "The exact first paragraph is not on screen; got \(evidence.visibleTexts.prefix(3))"
        )
        XCTAssertGreaterThan(firstFrame.frame.width, 100, "The first paragraph collapsed horizontally.")
        XCTAssertGreaterThan(firstFrame.frame.height, 10, "The first paragraph collapsed vertically.")
        XCTAssertTrue(
            firstFrame.frame.intersects(reader.view.bounds),
            "The first paragraph sits outside the viewport: \(firstFrame.frame)"
        )
    }

    @MainActor
    func testScrollProgressiveLoadsAtBothWindowEnds() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.2)
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))

        // Forward end: displaying the last resident row loads the next batch.
        table.scrollToRow(at: IndexPath(row: 39, section: 0), at: .bottom, animated: false)
        table.layoutIfNeeded()
        table.setContentOffset(CGPoint(
            x: table.contentOffset.x,
            y: table.contentSize.height + table.adjustedContentInset.bottom - table.bounds.height
        ), animated: false)
        await settle(seconds: 0.4)
        guard table.numberOfRows(inSection: 0) > 59 else {
            return XCTFail("The reader did not load the next window.")
        }
        table.scrollToRow(at: IndexPath(row: 59, section: 0), at: .bottom, animated: false)
        await settle(seconds: 0.4)

        let tail = try visibleTextEvidence(in: reader)
        XCTAssertTrue(
            tail.visibleTexts.contains { $0.contains("Párrafo número 59") },
            "Scrolling to the end never revealed the last paragraph; got \(tail.visibleTexts.suffix(3))"
        )

        // Backward end: returning to the top shows the original first text again.
        table.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
        await settle(seconds: 0.4)

        let head = try visibleTextEvidence(in: reader)
        XCTAssertTrue(
            head.visibleTexts.contains { $0.contains("Párrafo número 0 del libro de prueba.") },
            "Scrolling back to the start never restored the first paragraph; got \(head.visibleTexts.prefix(3))"
        )
    }

    // MARK: - Page mode round trip

    func testNativeDocumentTitleStaysVisibleWithBackInBothReadingModes() async throws {
        let defaults = UserDefaults.standard
        let oldTheme = defaults.object(forKey: "readerTheme")
        defer { defaults.set(oldTheme, forKey: "readerTheme") }
        defaults.set(ReaderSettings.Theme.sepia.rawValue, forKey: "readerTheme")

        let title = "Un título largo que identifica la obra al volver a la lectura"
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60, title: title)
        let source = UIViewController()
        source.navigationItem.title = "Biblioteca"
        let reader = try makeWindowedReader(documentID: id, from: source)
        let navigation = try XCTUnwrap(reader.navigationController)
        let bar = navigation.navigationBar

        @MainActor
        func titleLabel(in view: UIView) -> UILabel? {
            guard !view.isHidden, view.alpha > 0 else { return nil }
            if let label = view as? UILabel, label.text == title { return label }
            return view.subviews.lazy.compactMap { titleLabel(in: $0) }.first
        }

        @MainActor
        func assertTitleVisible() throws {
            XCTAssertEqual(reader.navigationItem.title, title)
            XCTAssertNil(reader.navigationItem.titleView, "The native title must coexist with the Back item.")
            XCTAssertTrue(bar.backItem === source.navigationItem)
            let label = try XCTUnwrap(titleLabel(in: bar), "The navigation bar did not display the document title.")
            XCTAssertTrue(label.window === window)
            let visibleFrame = label.convert(label.bounds, to: bar).intersection(bar.bounds)
            XCTAssertGreaterThan(visibleFrame.width, 36)
            XCTAssertGreaterThan(visibleFrame.height, 0)
        }

        await settle(seconds: 0.2)
        try assertTitleVisible()

        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        let row = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }.first)
        try XCTUnwrap(row.content.onSelectParagraph)()
        await settle(seconds: 0.2)
        try assertTitleVisible()

        try switchMode(in: reader)
        navigation.traitOverrides.preferredContentSizeCategory = .accessibilityMedium
        await settle(seconds: 0.4)
        try assertTitleVisible()
        XCTAssertTrue(navigation.popViewController(animated: false) === reader)
        XCTAssertTrue(navigation.visibleViewController === source)
    }

    @MainActor
    func testPageModeShowsVisiblePagesFlipsToADistinguishablePageAndReturnsToTheSameBlock() async throws {
        let previousSettings = ReaderSettings.load()
        defer { previousSettings.save() }
        var settings = previousSettings
        settings.pageTurn = .slide
        settings.save()

        let storeURL = try temporaryDirectory().appendingPathComponent("reader.sqlite")
        let store = Persistence.makeContainer(storeURL: storeURL)
        try await Persistence.load(store)
        AppServices.context = store.viewContext
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        try await waitForGeometry("initial Scroll", layout: reader.view, diagnostic: { reader.positionDiagnostic }) {
            reader.isChangingReadingMode || reader.isRestoringScrollPosition ? nil : self.visibleScrollGeometry(table)
        }

        let scrollTopBefore = try firstVisibleRowText(in: reader)

        try switchMode(in: reader)
        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view), "Pager is missing in page mode.")
        try await waitForGeometry("opening Páginas", layout: reader.view, diagnostic: { reader.positionDiagnostic }) {
            reader.isChangingReadingMode ? nil : self.visiblePageGeometry(pager, at: 0)
        }
        XCTAssertFalse(pager.isHidden)
        XCTAssertGreaterThan(pager.bounds.height, 300, "Pager collapsed.")
        let pageScroll = try XCTUnwrap(scrollView(in: pager), "Pager has no scroll surface.")
        XCTAssertEqual(pageScroll.contentOffset.x, 0, accuracy: 1, "Page mode did not open at the reading position.")

        let pages = pageViews(in: pager)
        XCTAssertFalse(pages.isEmpty, "No composed page exists; page geometry never settled.")
        for view in pages {
            XCTAssertGreaterThan(view.bounds.height, 80, "A composed page collapsed to \(view.bounds).")
            XCTAssertEqual(view.bounds.width, pager.bounds.width, accuracy: 1, "Page width does not match the pager.")
        }
        XCTAssertEqual(
            pageScroll.contentSize.width,
            pager.bounds.width * CGFloat(pages.count),
            accuracy: 1
        )

        let firstPage = try XCTUnwrap(pages.first)
        let firstPageTexts = texts(in: firstPage).filter { !$0.isEmpty }
        XCTAssertFalse(firstPageTexts.isEmpty, "No text is on screen in page mode.")
        XCTAssertEqual(
            firstPageTexts.first, scrollTopBefore,
            "Page mode did not open on the block scroll was showing."
        )
        for (text, frame) in textFrames(in: firstPage, coordinatesOf: reader.view) {
            XCTAssertGreaterThan(frame.width, 50, "Text \(text.prefix(24)) collapsed horizontally.")
            XCTAssertGreaterThan(frame.height, 6, "Text \(text.prefix(24)) collapsed vertically.")
            XCTAssertTrue(frame.intersects(reader.view.bounds), "Opening text sits outside the viewport: \(frame)")
        }

        // Flip forward with the real edge tap zone: the next page must be a
        // different, fully laid-out page whose text is inside the viewport.
        let initialSize = pager.bounds.size
        let destinationBeforeTurn = try XCTUnwrap(pages[safe: 1]).pageID
        reader.flipPage(at: CGPoint(x: pager.bounds.width * 0.9, y: 20), in: pager.bounds.size)
        try await waitForGeometry("forward flip", layout: reader.view, diagnostic: { reader.positionDiagnostic }) {
            self.visiblePageGeometry(pager, at: 1)
        }

        XCTAssertEqual(pageScroll.contentOffset.x, pager.bounds.width, accuracy: 2, "The flip did not advance one full page.")
        let secondPage = try XCTUnwrap(
            pageViews(in: pager).first {
                $0.convert($0.bounds, to: pager).contains(CGPoint(x: pager.bounds.midX, y: pager.bounds.midY))
            },
            "The flipped page is missing from the viewport."
        )
        XCTAssertEqual(pager.bounds.size, initialSize, reader.positionDiagnostic)
        XCTAssertEqual(secondPage.pageID, destinationBeforeTurn, "The destination changed during the turn. \(reader.positionDiagnostic)")
        let secondPageTexts = texts(in: secondPage).filter { !$0.isEmpty }
        XCTAssertFalse(secondPageTexts.isEmpty, "The entered page shows no text.")
        XCTAssertNotEqual(
            Set(firstPageTexts), Set(secondPageTexts),
            "Page 2 shows the same text as page 1; the flip did not move the reading surface."
        )
        let secondPageFrame = secondPage.convert(secondPage.bounds, to: reader.view)
        XCTAssertTrue(secondPageFrame.intersects(reader.view.bounds), "The entered page is off screen: \(secondPageFrame)")
        for (text, frame) in textFrames(in: secondPage, coordinatesOf: reader.view) {
            XCTAssertGreaterThan(frame.width, 50, "Entered-page text \(text.prefix(24)) collapsed horizontally.")
            XCTAssertGreaterThan(frame.height, 6, "Entered-page text \(text.prefix(24)) collapsed vertically.")
            XCTAssertTrue(frame.intersects(reader.view.bounds), "Entered text \(text.prefix(24)) sits outside the viewport: \(frame)")
        }
        let pageContent = try XCTUnwrap(firstVisiblePageText(in: secondPage, viewport: pager))
        let enteredFirstText = try XCTUnwrap(pageContent.readingTextView?.text)
        let enteredBlock = try XCTUnwrap(pageContent.block)
        XCTAssertEqual(enteredFirstText, secondPageTexts.first)
        let expected = ReaderPageID(firstBlockID: enteredBlock.id, firstTextOffset: enteredBlock.startUTF16)
        XCTAssertEqual(secondPage.pageID, expected, "Composed versus rendered. \(reader.positionDiagnostic)")
        let beforeScroll = try await readPersistedParagraph(id: id, in: store)
        XCTAssertEqual(
            beforeScroll, enteredBlock.paragraphID,
            "The flip did not save the entered page. Visible \(expected). \(reader.positionDiagnostic)"
        )

        // Back to scroll: the anchor must land on the block the flip left
        // current, not on the top of the book.
        try switchMode(in: reader)
        try await waitForGeometry("return to Scroll", layout: reader.view, diagnostic: { reader.positionDiagnostic }) {
            reader.isChangingReadingMode || reader.isRestoringScrollPosition ? nil : self.visibleScrollGeometry(table)
        }

        let scrollTopAfter = try XCTUnwrap(firstVisibleRow(in: reader))
        XCTAssertEqual(
            scrollTopAfter.readingTextView?.text, enteredFirstText,
            "Returning to Scroll jumped to another block. Visible \(expected). \(reader.positionDiagnostic)"
        )
        XCTAssertEqual(scrollTopAfter.block?.id, enteredBlock.id, reader.positionDiagnostic)
        let afterScroll = try await readPersistedParagraph(id: id, in: store)
        XCTAssertEqual(
            afterScroll, enteredBlock.paragraphID,
            "Scroll did not retain the entered page. Stored before \(String(describing: beforeScroll)). \(reader.positionDiagnostic)"
        )
    }

    func testSplitPageRestoresItsUTF16PositionInScrollWithSafeAreas() async throws {
        let previousSettings = ReaderSettings.load()
        defer { previousSettings.save() }
        var settings = previousSettings
        settings.pageTurn = .none
        settings.margins = .wide
        settings.textSize = .extraLarge
        settings.save()

        let store = try await makeStore()
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Continuación.txt")
        let longParagraph = String(repeating: "La palabra límite 👩🏽‍🚀 conserva su lugar. ", count: 60)
        let tail = (0..<40).map { "Párrafo posterior \($0) con espacio para desplazar." }
        try Data(([longParagraph] + tail).joined(separator: "\n\n").utf8).write(to: url)
        let id = try await ImportEngine.importDocument(from: url, format: .txt, into: store.viewContext, progress: { _ in })
        let document = try fetchDocument(id: id, in: store.viewContext)
        let reader = try makeWindowedReader(documentID: id)
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        reader.additionalSafeAreaInsets = UIEdgeInsets(top: 24, left: 40, bottom: max(0, table.bounds.height - 290), right: 40)
        reader.view.layoutIfNeeded()

        try switchMode(in: reader)
        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view))
        let pageScroll = try XCTUnwrap(scrollView(in: pager))
        reader.view.layoutIfNeeded()
        let pageCount = pageViews(in: pager).count
        guard pageCount > 1 else { return XCTFail("The fixture must compose more than one page.") }
        let paragraph = try XCTUnwrap(document.orderedParagraphs.first)
        let source = ReadingBlockSegmenter.blocks(for: paragraph.text, paragraphID: paragraph.id)
        var entered: ReadingBlock?
        for pageIndex in 1..<pageCount {
            reader.flipPage(at: CGPoint(x: pager.bounds.width * 0.9, y: 20), in: pager.bounds.size)
            pager.layoutIfNeeded()
            XCTAssertEqual(pageScroll.contentOffset.x, CGFloat(pageIndex) * pager.bounds.width, accuracy: 1)
            let page = try XCTUnwrap(pageViews(in: pager)[safe: pageIndex])
            let view = try XCTUnwrap(findView(ofType: ReaderBlockContentView.self, in: page))
            let slice = try XCTUnwrap(view.block)
            if slice.paragraphID == paragraph.id,
               let wholeBlock = source[safe: slice.index], slice.startUTF16 > wholeBlock.startUTF16 {
                entered = slice
                break
            }
        }
        let slice = try XCTUnwrap(entered, "The fixture must advance to a page that starts inside a block.")
        let enteredOffset = pageScroll.contentOffset.x
        XCTAssertEqual(document.lastParagraphID, slice.paragraphID)

        try switchMode(in: reader)
        reader.view.layoutIfNeeded()
        let row = try XCTUnwrap(firstVisibleRow(in: reader))
        let block = try XCTUnwrap(row.block)
        XCTAssertEqual(block.id, slice.id)
        XCTAssertEqual(document.lastParagraphID, slice.paragraphID)
        let text = try XCTUnwrap(row.readingTextView)
        let caret = try XCTUnwrap(text.position(from: text.beginningOfDocument, offset: slice.startUTF16 - block.startUTF16))
        let caretTop = text.convert(text.caretRect(for: caret), to: table).minY
        XCTAssertEqual(caretTop, table.bounds.inset(by: table.adjustedContentInset).minY, accuracy: 1)

        try switchMode(in: reader)
        reader.view.layoutIfNeeded()
        XCTAssertEqual(pageScroll.contentOffset.x, enteredOffset, accuracy: 1)
        reader.flipPage(at: CGPoint(x: pager.bounds.width * 0.1, y: 20), in: pager.bounds.size)
        XCTAssertEqual(pageScroll.contentOffset.x, enteredOffset - pager.bounds.width, accuracy: 1)
    }

    @MainActor
    func testPageModeSelectionShowsActionsInTheBottomBar() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        try switchMode(in: reader)
        await settle(seconds: 0.8)

        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view))
        let firstPage = try XCTUnwrap(pageViews(in: pager).first, "No composed page to tap.")
        let content = try XCTUnwrap(
            findView(ofType: ReaderBlockContentView.self, in: firstPage),
            "The composed page has no block content."
        )
        let block = try XCTUnwrap(content.block, "The block content lost its block.")

        pager.onBlockTap?(block, .body)
        await settle(seconds: 0.2)

        let actionsRow = try XCTUnwrap(
            findView(ofType: ReaderSelectedActionsRow.self, in: reader.view),
            "The selected-actions row is missing from the bottom bar."
        )
        XCTAssertFalse(actionsRow.isHidden, "Escuchar and Entender never appeared for the tapped block.")

        // A middle tap clears the selection and the actions disappear again.
        pager.onSurfaceTap?(CGPoint(x: pager.bounds.width / 2, y: pager.bounds.height / 2))
        await settle(seconds: 0.2)
        XCTAssertTrue(actionsRow.isHidden, "The actions stayed visible after clearing the selection.")
    }

    @MainActor
    func testScrollModeSelectionShowsActionsInTheSameBottomBar() async throws {
        // Make this test independent of any mode preference touched by a
        // different reader test or retained from the prior app session.
        UserDefaults.standard.set("scroll", forKey: "readerDisplayMode")
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.5)

        // The explicit fragment action still has the same bottom bar in
        // both reading modes. A normal tap does not invoke it.
        let tableView = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        let initialContent = try XCTUnwrap(
            tableView.visibleCells
                .compactMap { $0 as? ReaderBlockCell }
                .map(\.content)
                .first(where: { $0.block != nil && $0.kind != .image }),
            "The scroll table has no block content."
        )
        let blockID = try XCTUnwrap(initialContent.block).id
        XCTAssertNotNil(initialContent.onSelect, "The visible text block has no selection action.")
        XCTAssertFalse(initialContent.gestureRecognizers?.contains { $0 is UITapGestureRecognizer } ?? false)

        initialContent.onSelect?()
        await settle(seconds: 0.2)

        let actionsRow = try XCTUnwrap(
            findView(ofType: ReaderSelectedActionsRow.self, in: reader.view),
            "The selected-actions row is missing from the bottom bar in scroll mode."
        )
        XCTAssertFalse(actionsRow.isHidden, "Escuchar and Entender never appeared for the explicitly selected block.")

        // Re-fetch the row after the explicit action and close the selection.
        let selectedContent = try XCTUnwrap(
            tableView.visibleCells
                .compactMap { $0 as? ReaderBlockCell }
                .map(\.content)
                .first(where: { $0.block?.id == blockID }),
            "The selected block was not present after the row reload."
        )
        selectedContent.onSelect?()
        await settle(seconds: 0.2)
        XCTAssertTrue(actionsRow.isHidden, "The actions stayed visible after clearing the selection.")
    }

    func testReadingMarginsMatchInScrollAndPages() async throws {
        let defaults = UserDefaults.standard
        let oldMargins = defaults.object(forKey: "readerMargins")
        defer { defaults.set(oldMargins, forKey: "readerMargins") }
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let cases: [(margins: ReaderSettings.Margins, inset: CGFloat, additionalSafeArea: UIEdgeInsets)] = [
            (.wide, 50, .zero),
            (.regular, 38, .zero),
            (.narrow, 28, UIEdgeInsets(top: 0, left: 24, bottom: 0, right: 12)),
        ]

        for (margins, inset, additionalSafeArea) in cases {
            // Write the persisted preference directly to cover divergence from a warm render cache.
            defaults.set(margins.rawValue, forKey: "readerMargins")
            defaults.set("scroll", forKey: "readerDisplayMode")
            let reader = try await makeWindowedReader(documentID: id)
            reader.additionalSafeAreaInsets = additionalSafeArea
            await settle(seconds: 0.2)
            let safeFrame = reader.view.safeAreaLayoutGuide.layoutFrame
            let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
            let row = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }.first)
            let scrollText = try XCTUnwrap(findView(ofType: BlockTextView.self, in: row.content))
            let scrollFrame = scrollText.convert(scrollText.bounds, to: reader.view)
            XCTAssertGreaterThan(scrollFrame.width, 100)
            XCTAssertEqual(scrollFrame.width, safeFrame.width - 2 * inset, accuracy: 1, margins.rawValue)
            XCTAssertEqual(scrollFrame.minX, safeFrame.minX + inset, accuracy: 1, margins.rawValue)

            try switchMode(in: reader)
            await settle(seconds: 0.4)
            let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view))
            let page = try XCTUnwrap(pageViews(in: pager).first)
            let pageText = try XCTUnwrap(findView(ofType: BlockTextView.self, in: page))
            let pageFrame = pageText.convert(pageText.bounds, to: reader.view)
            XCTAssertEqual(pageFrame.width, scrollFrame.width, accuracy: 1, margins.rawValue)
            XCTAssertEqual(pageFrame.minX, scrollFrame.minX, accuracy: 1, margins.rawValue)
        }
    }

    func testProgrammaticPagerPositionDoesNotEmitReadingProgress() throws {
        let pager = PagedReaderView(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
        pager.turnStyle = .none
        let paragraphs = (0..<20).map { index -> ReaderDisplayItem in
            let id = UUID()
            let text = "Fragmento \(index) " + String(repeating: "para leer ", count: 24)
            let block = ReadingBlock(paragraphID: id, index: 0, startUTF16: 0, endUTF16: text.utf16.count, text: text)
            return ReaderDisplayItem(block: block, kind: .body)
        }
        let pages = ReaderPageLayout.pages(for: paragraphs, width: pager.bounds.width, height: pager.bounds.height)
        XCTAssertGreaterThan(pages.count, 2)
        var committed: [PagedReaderView.PageChange] = []
        pager.onPageChange = { committed.append($0) }
        pager.layoutIfNeeded()
        pager.recompose(pages: pages, anchor: 1)
        XCTAssertTrue(committed.isEmpty)
        pager.setPage(2, animated: false)
        XCTAssertTrue(committed.isEmpty)
        pager.setPage(1)
        XCTAssertEqual(committed.map(\.index), [1])
        XCTAssertEqual(committed.map(\.anchor), [pages[1].id])
        let scroll = try XCTUnwrap(scrollView(in: pager))
        pager.recompose(pages: Array(pages.dropFirst()), anchor: 0)
        pager.scrollViewDidEndScrollingAnimation(scroll)
        pager.scrollViewDidEndDecelerating(scroll)
        XCTAssertEqual(committed.count, 1, "An unrelated callback reported progress for a new composition.")
    }

    func testPagerConfirmsTheRenderedPageInBothDirectionsForEveryTurnStyle() async throws {
        let root = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        self.window = window
        window.rootViewController = root
        window.makeKeyAndVisible()
        let pager = PagedReaderView(frame: CGRect(x: 0, y: 0, width: 393, height: 520))
        root.view.addSubview(pager)
        pager.layoutIfNeeded()
        let items = (0..<20).map { index -> ReaderDisplayItem in
            let text = "Fragmento \(index) " + String(repeating: "para leer ", count: 24)
            let block = ReadingBlock(
                paragraphID: UUID(), index: 0, startUTF16: 0, endUTF16: text.utf16.count, text: text
            )
            return ReaderDisplayItem(block: block, kind: .body)
        }
        let pages = ReaderPageLayout.pages(for: items, width: pager.bounds.width, height: pager.bounds.height)
        XCTAssertGreaterThan(pages.count, 2)

        for style in ReaderSettings.PageTurn.allCases {
            pager.turnStyle = style
            var committed: [PagedReaderView.PageChange] = []
            pager.onPageChange = { committed.append($0) }
            pager.recompose(pages: pages, anchor: 1)
            XCTAssertTrue(committed.isEmpty)
            for index in [2, 1] {
                pager.setPage(index)
                try await waitForGeometry("\(style.rawValue) to page \(index)", layout: root.view, diagnostic: { pager.positionDiagnostic }) {
                    self.visiblePageGeometry(pager, at: index)
                }
                let visible = try XCTUnwrap(pageViews(in: pager)[safe: index])
                XCTAssertEqual(visible.pageID, pages[index].id)
                XCTAssertEqual(committed.last?.anchor, visible.pageID, pager.positionDiagnostic)
            }
            XCTAssertEqual(committed.map(\.index), [2, 1], style.rawValue)
        }
    }

    func testSpeechHighlightKeepsTheNativeSelectionAndRestoresTheAnnotation() throws {
        let text = "Árbol de limón 👩🏽‍🚀"
        let visible = BlockTextView()
        let word = (text as NSString).range(of: "Árbol")
        let mark = (text as NSString).range(of: "limón")
        visible.render(text: text, kind: .body, highlight: nil, annotationRanges: [mark])
        visible.selectedRange = word
        let persistedColor = try XCTUnwrap(visible.textStorage.attribute(.backgroundColor, at: mark.location, effectiveRange: nil) as? UIColor)
        visible.updateSpeechHighlight(mark)
        XCTAssertEqual(visible.selectedRange, word)
        XCTAssertNotEqual(visible.textStorage.attribute(.backgroundColor, at: mark.location, effectiveRange: nil) as? UIColor, persistedColor)
        visible.updateSpeechHighlight(nil)
        XCTAssertEqual(visible.selectedRange, word)
        XCTAssertEqual(visible.textStorage.attribute(.backgroundColor, at: mark.location, effectiveRange: nil) as? UIColor, persistedColor)
        XCTAssertEqual(visible.text, text)
    }

    func testPageIndicatorFitsAtNarrowAccessibilityWidths() throws {
        let widths: [CGFloat] = [320, 393]
        for width in widths {
            let host = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 320))
            let bar = ReaderPageIndicatorView()
            bar.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
            bar.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            ])
            let section = "La aventura de los que leen y atraviesan nuevos caminos"
            bar.configure(cue: (label: section, isPDF: false), pageNumber: "Pág. 16 del tramo")
            host.layoutIfNeeded()
            XCTAssertGreaterThan(bar.bounds.height, 44)
            XCTAssertEqual(bar.accessibilityLabel, "\(section). Pág. 16 del tramo")
            XCTAssertLessThanOrEqual(bar.frame.maxY, host.bounds.maxY)
        }
    }

    // MARK: - Saved and reopened book

    @MainActor
    func testReopenedDocumentOpensAtSavedPositionWithVisibleText() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)

        let document = try fetchDocument(id: id, in: store.viewContext)
        let target = document.orderedParagraphs[30]
        try document.savePosition(target.id)

        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.3)

        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertFalse(evidence.visibleTexts.isEmpty, "A reopened book shows no text.")
        XCTAssertTrue(
            evidence.visibleTexts.contains { $0.contains("Párrafo número 30") || $0.contains("Párrafo número 29") },
            "The reopened book should land on the saved window, got: \(evidence.visibleTexts.prefix(3))"
        )
    }

    // MARK: - Import-opening callback

    @MainActor
    func testReaderOpenedDuringImportShowsTextOnceTheFirstBatchArrives() async throws {
        let store = try await makeStore()
        let context = store.viewContext
        AppServices.context = context
        let importer = ImportCoordinator()
        AppServices.importer = importer

        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Tardío.txt")
        let paragraphs = (0..<120).map { "Párrafo número \($0) de la importación tardía." }
        try Data(paragraphs.joined(separator: "\n\n").utf8).write(to: url)

        // The document row exists (import running) before the reader opens.
        let documentID = UUID()
        let background = store.newBackgroundContext()
        let client = try await ImportEngine.makeTestJob(
            id: documentID,
            title: "Tardío",
            format: .txt,
            url: url,
            context: background
        )
        XCTAssertEqual(try fetchDocument(id: documentID, in: context).importState, .importing)

        let reader = try await makeWindowedReader(documentID: documentID, client: client)
        await settle(seconds: 0.2)
        let before = try? visibleTextEvidence(in: reader)
        XCTAssertEqual(before?.rowCount ?? 0, 0, "Nothing should be resident before the first batch.")

        // The real importer works on one background context whose snapshots
        // stay fresh; a new one here matches that and lets the view context
        // merge the save like `automaticallyMergesChangesFromParent` does.
        let importContext = store.newBackgroundContext()
        try await ImportEngine.importDocument(
            from: url,
            format: .txt,
            into: importContext,
            existingDocumentID: documentID,
            progress: { _ in }
        )
        // The reader reloads through the importer job callback and the
        // foreign-context save observer, both delayed by main-queue hops.
        await settle(seconds: 1.5)

        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertFalse(evidence.visibleTexts.isEmpty, "The reader never showed the imported text after the import job advanced.")
        XCTAssertTrue(
            evidence.visibleTexts.contains { $0.contains("Párrafo número 0 de la importación tardía.") },
            "The first imported batch did not reach the screen; got \(evidence.visibleTexts.prefix(3))"
        )
    }

    // MARK: - Índice bar state

    @MainActor
    func testToolbarIndexEnablesWhenSectionsArriveToAnOpenBook() async throws {
        let store = try await makeStore()
        let context = store.viewContext
        let documentID = UUID()

        // A running import without persisted sections yet: the Índice starts
        // disabled while the document title is already on the bar.
        let background = store.newBackgroundContext()
        try await background.perform {
            let document = ReadingDocument(context: background)
            document.id = documentID
            document.title = "Importación por tramos"
            document.importedAt = .now
            document.originalText = ""
            document.formatRaw = ReadingFormat.txt.rawValue
            document.importStateRaw = ImportState.importing.rawValue
            document.importCursor = 0
            document.importTotal = 2
            document.paragraphCount = 0
            try background.save()
        }

        let reader = try await makeWindowedReader(documentID: documentID)
        await settle(seconds: 0.3)
        let indexItem = try toolbarItem(in: reader, label: "Índice")
        XCTAssertFalse(indexItem.isEnabled, "Índice should start disabled without sections.")

        // The next batch arrives with paragraphs and persisted sections while
        // the same book stays open and the title never changes.
        let importContext = store.newBackgroundContext()
        try await importContext.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            guard let document = try importContext.fetch(request).first else {
                throw DocumentImporter.ImportError.missingSource
            }
            var position = Int64(0)
            for (chapter, title) in [(0, "Capítulo uno"), (1, "Capítulo dos")] {
                for order in 0..<8 {
                    let paragraph = ReadingParagraph(context: importContext)
                    paragraph.id = StableIdentifier.make(
                        documentID: documentID,
                        key: "section/\(chapter)/paragraph/\(order)"
                    )
                    paragraph.position = position
                    paragraph.text = "Texto del \(title.lowercased()), párrafo \(order)."
                    paragraph.sectionIndex = Int64(chapter)
                    paragraph.orderInSection = Int64(order)
                    paragraph.sectionTitle = title
                    paragraph.kindRaw = ParagraphKind.body.rawValue
                    paragraph.document = document
                    position += 1
                }
            }
            document.paragraphCount = position
            document.importCursor = 1
            document.sectionsData = try? JSONEncoder().encode([
                DocumentSection(index: 0, title: "Capítulo uno"),
                DocumentSection(index: 1, title: "Capítulo dos"),
            ])
            try importContext.save()
        }
        await settle(seconds: 1.0)

        let refreshedItem = try toolbarItem(in: reader, label: "Índice")
        XCTAssertTrue(
            refreshedItem.isEnabled,
            "Índice never woke up after the sections arrived with the title unchanged."
        )
    }

    // MARK: - Índice jump

    @MainActor
    func testIndexJumpShowsTheChapterInScrollAndPagesAndCloseKeepsPosition() async throws {
        let store = try await makeStore()
        let id = try await importMultiChapterBook(into: store)
        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.3)

        let indexItem = try toolbarItem(in: reader, label: "Índice")
        XCTAssertTrue(indexItem.isEnabled, "A multi-chapter book should enable Índice from the start.")

        // Scroll mode: jumping to chapter two shows its text on screen.
        try openTOC(in: reader)
        await settle(seconds: 0.5)
        let toc = try XCTUnwrap(
            (reader.presentedViewController as? UINavigationController)?.topViewController as? ReaderContentsViewController,
            "The Índice sheet did not open."
        )
        XCTAssertEqual(toc.sections.map(\.title), ["Capítulo uno", "Capítulo dos", "Capítulo tres"], "Chapter order is wrong.")
        try selectTOCRow(in: toc, row: 1)
        await settle(seconds: 1.0)

        let scrolled = try visibleTextEvidence(in: reader)
        XCTAssertTrue(
            scrolled.visibleTexts.contains { $0.contains("capítulo dos") },
            "The chapter-two jump never showed its text; got \(scrolled.visibleTexts.prefix(3))"
        )

        // Closing without a selection preserves the reading position.
        let positionBeforeClose = try firstVisibleRowText(in: reader)
        try openTOC(in: reader)
        await settle(seconds: 0.5)
        try closeTOC(in: reader)
        await settle(seconds: 0.5)
        XCTAssertEqual(try firstVisibleRowText(in: reader), positionBeforeClose, "Closing the Índice moved the reading position.")

        // Pages mode: the same jump must land the pager on the chapter's page,
        // even when the whole book fits one resident window.
        try switchMode(in: reader)
        await settle(seconds: 0.8)
        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view))
        let pageScroll = try XCTUnwrap(scrollView(in: pager))

        try openTOC(in: reader)
        await settle(seconds: 0.5)
        let pagesTOC = try XCTUnwrap(
            (reader.presentedViewController as? UINavigationController)?.topViewController as? ReaderContentsViewController
        )
        try selectTOCRow(in: pagesTOC, row: 2)
        await settle(seconds: 1.0)
        reader.view.layoutIfNeeded()

        let offset = pageScroll.contentOffset.x
        let width = max(pager.bounds.width, 1)
        let pageIndex = Int(round(offset / width))
        XCTAssertGreaterThan(offset, width - 2, "The pager never left the first page after the chapter-three jump.")
        let visiblePage = try XCTUnwrap(pageViews(in: pager)[safe: pageIndex], "No composed page at the landed index.")
        let visibleTexts = texts(in: visiblePage).filter { !$0.isEmpty }
        XCTAssertTrue(
            visibleTexts.contains { $0.contains("capítulo tres") },
            "The landed page shows other text; got \(visibleTexts.prefix(3))"
        )
        let pageFrame = visiblePage.convert(visiblePage.bounds, to: reader.view)
        XCTAssertTrue(pageFrame.intersects(reader.view.bounds), "The landed page is off screen: \(pageFrame)")
        for (text, frame) in textFrames(in: visiblePage, coordinatesOf: reader.view) {
            XCTAssertGreaterThan(frame.width, 50, "Jumped-page text \(text.prefix(24)) collapsed horizontally.")
            XCTAssertGreaterThan(frame.height, 6, "Jumped-page text \(text.prefix(24)) collapsed vertically.")
        }
    }

    // MARK: - EPUB through the same pipeline

    @MainActor
    func testFreshEPUBImportShowsVisibleTextInScrollMode() async throws {
        let store = try await makeStore()
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Libro.epub")
        let epub = try XCTUnwrap(Data(base64Encoded: ImportAndMigrationTests.sampleEPUB, options: .ignoreUnknownCharacters))
        try epub.write(to: url)
        let id = try await ImportEngine.importDocument(from: url, format: .epub, into: store.viewContext, progress: { _ in })

        let reader = try await makeWindowedReader(documentID: id)
        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertFalse(evidence.visibleTexts.isEmpty, "An imported EPUB shows no text in the reader.")
        XCTAssertGreaterThan(evidence.tableHeight, 300)
        XCTAssertTrue(
            evidence.visibleTexts.contains { $0.contains("La lectura atenta") },
            "The reader did not show the expected chapter text."
        )
    }

    // MARK: - Digital PDF

    @MainActor
    func testDigitalPDFPagesShowTextInScrollAndPages() async throws {
        let store = try await makeStore()
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Cuaderno.pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 320, height: 480))
        let pageTexts = (1...3).map { "Texto de la página \($0) del cuaderno digital." }
        try renderer.writePDF(to: url) { context in
            for text in pageTexts {
                context.beginPage()
                (text as NSString).draw(
                    at: CGPoint(x: 24, y: 32),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 16)]
                )
            }
        }
        let id = try await ImportEngine.importDocument(from: url, format: .pdf, into: store.viewContext, progress: { _ in })

        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.3)
        let scrolled = try visibleTextEvidence(in: reader)
        XCTAssertTrue(
            scrolled.visibleTexts.contains { $0.contains(pageTexts[0]) },
            "The digital PDF shows no first-page text in scroll mode; got \(scrolled.visibleTexts.prefix(3))"
        )
        XCTAssertTrue(try toolbarItem(in: reader, label: "Índice").isEnabled, "PDF pages should enable Índice.")

        try switchMode(in: reader)
        await settle(seconds: 0.8)
        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view))
        let openingPage = try XCTUnwrap(pageViews(in: pager).first)
        XCTAssertTrue(
            texts(in: openingPage).contains { $0.contains(pageTexts[0]) },
            "The PDF's first reader page lost its text."
        )
        try openTOC(in: reader)
        await settle(seconds: 0.5)
        let toc = try XCTUnwrap(
            (reader.presentedViewController as? UINavigationController)?.topViewController as? ReaderContentsViewController
        )
        XCTAssertEqual(toc.sections.map(\.title), ["Página 1", "Página 2", "Página 3"])
        try selectTOCRow(in: toc, row: 1)
        await settle(seconds: 0.5)
        XCTAssertTrue(pageViews(in: pager).flatMap {
            textFrames(in: $0, coordinatesOf: pager)
        }.contains { text, frame in
            text.contains(pageTexts[1]) && frame.height > 6 && frame.intersects(pager.bounds)
        }, "The second PDF page did not appear after jumping through the index.")
    }

    // MARK: - Fixtures and helpers

    /// One shared in-memory store keeps leaked-but-alive readers (retained by
    /// their gesture recognizers) fetching valid data when later tests save to
    /// the store, instead of crashing on a torn-down container.
    private static var storeTask: Task<NSPersistentContainer, Error>?

    private static func sharedStore() async throws -> NSPersistentContainer {
        if storeTask == nil {
            storeTask = Task {
                let container = Persistence.makeContainer(inMemory: true)
                try await Persistence.load(container)
                container.viewContext.automaticallyMergesChangesFromParent = true
                return container
            }
        }
        return try await storeTask!.value
    }

    private func makeStore() async throws -> NSPersistentContainer {
        let container = try await Self.sharedStore()
        AppServices.context = container.viewContext
        return container
    }

    @MainActor
    private func importTXT(
        into store: NSPersistentContainer, paragraphs: Int, title: String = "Libro de prueba"
    ) async throws -> UUID {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent(title).appendingPathExtension("txt")
        let lines = (0..<paragraphs).map { "Párrafo número \($0) del libro de prueba." }
        try Data(lines.joined(separator: "\n\n").utf8).write(to: url)
        return try await ImportEngine.importDocument(from: url, format: .txt, into: store.viewContext, progress: { _ in })
    }

    /// A ready book with three real chapters and persisted sections, small
    /// enough to fit one resident window so index jumps exercise the anchor.
    @MainActor
    private func importMultiChapterBook(into store: NSPersistentContainer) async throws -> UUID {
        let context = store.viewContext
        let documentID = UUID()
        let chapters = [
            (title: "Capítulo uno", body: "Arranca el capítulo uno"),
            (title: "Capítulo dos", body: "Arranca el capítulo dos"),
            (title: "Capítulo tres", body: "Arranca el capítulo tres"),
        ]
        try await context.perform {
            let document = ReadingDocument(context: context)
            document.id = documentID
            document.title = "Obra en capítulos"
            document.importedAt = .now
            document.originalText = ""
            document.formatRaw = ReadingFormat.txt.rawValue
            document.importStateRaw = ImportState.ready.rawValue
            var position = Int64(0)
            for (index, chapter) in chapters.enumerated() {
                for order in 0..<6 {
                    let paragraph = ReadingParagraph(context: context)
                    paragraph.id = StableIdentifier.make(
                        documentID: documentID,
                        key: "section/\(index)/paragraph/\(order)"
                    )
                    paragraph.position = position
                    paragraph.text = "\(chapter.body), párrafo \(order) con texto suficiente para paginar bien."
                    paragraph.sectionIndex = Int64(index)
                    paragraph.orderInSection = Int64(order)
                    paragraph.sectionTitle = chapter.title
                    paragraph.kindRaw = ParagraphKind.body.rawValue
                    paragraph.document = document
                    position += 1
                }
            }
            document.paragraphCount = position
            document.sectionsData = try? JSONEncoder().encode(chapters.enumerated().map { pair in
                DocumentSection(index: pair.offset, title: pair.element.title)
            })
            try context.save()
        }
        return documentID
    }

    /// The same window geometry the app builds on a real device, with the
    /// reader pushed on a navigation stack like the Biblioteca flow.
    @MainActor
    private func makeWindowedReader(
        documentID: UUID,
        client: ReaderAPI = ReaderAPI(),
        from source: UIViewController? = nil
    ) throws -> ReaderViewController {
        let reader = ReaderViewController.instantiate(documentID: documentID, client: client)
        reader.hidesBottomBarWhenPushed = true
        let navigation = UINavigationController(rootViewController: source ?? reader)

        let screenBounds: CGRect
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            screenBounds = scene.screen.bounds
        } else {
            screenBounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        }
        let window = UIWindow(frame: screenBounds)
        self.window?.isHidden = true
        self.window?.rootViewController = nil
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        self.window = window
        if source != nil {
            navigation.pushViewController(reader, animated: false)
        }
        return reader
    }

    /// Lets delayed main-queue work land: the 0.06 s scroll request, the
    /// cross-dissolve on mode switches, and the 0.12 s reload after saves.
    /// Awaiting (not blocking) keeps the main actor free to run them.
    private func settle(seconds: TimeInterval) async {
        let expectation = expectation(description: "settle")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { expectation.fulfill() }
        await fulfillment(of: [expectation], timeout: seconds + 5)
        window?.layoutIfNeeded()
    }

    private func switchMode(in reader: ReaderViewController) throws {
        let item = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.first)
        item.target?.perform(item.action, with: nil)
    }

    @MainActor
    private func toolbarItem(in reader: ReaderViewController, label: String) throws -> UIBarButtonItem {
        let items = reader.navigationItem.rightBarButtonItems ?? []
        return try XCTUnwrap(
            items.first { $0.accessibilityLabel == label },
            "The \(label) bar item is missing."
        )
    }

    @MainActor
    private func openTOC(in reader: ReaderViewController) throws {
        let item = try toolbarItem(in: reader, label: "Índice")
        try XCTUnwrap(item.target, "The Índice item has no target.").perform(item.action, with: nil)
    }

    @MainActor
    private func closeTOC(in reader: ReaderViewController) {
        if let item = (reader.presentedViewController as? UINavigationController)?
            .topViewController?.navigationItem.rightBarButtonItem,
            let target = item.target, let action = item.action {
            target.perform(action, with: nil)
        } else {
            reader.presentedViewController?.dismiss(animated: true)
        }
    }

    @MainActor
    private func selectTOCRow(in toc: ReaderContentsViewController, row: Int) throws {
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: toc.view), "The Índice table is missing.")
        let delegate = try XCTUnwrap(table.delegate, "The Índice table has no delegate.")
        delegate.tableView!(table, didSelectRowAt: IndexPath(row: row, section: 0))
    }

    // MARK: - On-screen evidence

    struct Evidence {
        let rowCount: Int
        let tableHeight: CGFloat
        let containerHeight: CGFloat
        let visibleTexts: [String]
        let textFrames: [(text: String, frame: CGRect)]
    }

    @MainActor
    private func visibleTextEvidence(in reader: ReaderViewController) throws -> Evidence {
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view), "The scroll table is missing.")
        let container = try XCTUnwrap(table.superview, "The table has no container.")
        var visibleTexts: [String] = []
        var textFrames: [(text: String, frame: CGRect)] = []
        for case let cell as ReaderBlockCell in table.visibleCells where !cell.isHidden {
            let frame = cell.convert(cell.contentView.bounds, to: reader.view)
            guard frame.intersects(reader.view.bounds), frame.height > 4 else { continue }
            let cellTexts = texts(in: cell).filter { !$0.isEmpty }
            visibleTexts.append(contentsOf: cellTexts)
            for (text, textFrame) in self.textFrames(in: cell, coordinatesOf: reader.view) {
                textFrames.append((text: text, frame: textFrame))
            }
        }
        return Evidence(
            rowCount: table.numberOfRows(inSection: 0),
            tableHeight: table.bounds.height,
            containerHeight: container.bounds.height,
            visibleTexts: visibleTexts,
            textFrames: textFrames
        )
    }

    @MainActor
    private func firstVisibleRowText(in reader: ReaderViewController) throws -> String? {
        try firstVisibleRow(in: reader)?.readingTextView?.text
    }

    private func firstVisibleRow(in reader: ReaderViewController) throws -> ReaderBlockContentView? {
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        guard !table.isHidden else { return nil }
        let viewport = table.bounds.inset(by: table.adjustedContentInset)
        return (table.indexPathsForVisibleRows ?? []).sorted { $0.row < $1.row }.lazy.compactMap { path -> ReaderBlockContentView? in
            guard let cell = table.cellForRow(at: path) as? ReaderBlockCell, !cell.isHidden,
                  let text = cell.content.readingTextView, !text.isHidden, !text.text.isEmpty,
                  !text.convert(text.bounds, to: table).intersection(viewport).isEmpty else { return nil }
            return cell.content
        }.first
    }

    private func waitForGeometry(
        _ step: String, layout: UIView, diagnostic: @MainActor () -> String,
        observe: @MainActor () -> [CGRect]?
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        var previous: [CGRect]?
        while clock.now < deadline {
            layout.layoutIfNeeded()
            let geometry = observe()
            if let geometry, geometry == previous { return }
            previous = geometry
            // Observe a later run-loop turn without consulting the saved ID.
            try await clock.sleep(for: .milliseconds(25))
        }
        throw ReaderGeometryTimeout(step: step, details: diagnostic())
    }

    private struct ReaderGeometryTimeout: LocalizedError {
        let step: String
        let details: String
        var errorDescription: String? { "Reader geometry did not settle for \(step). \(details)" }
    }

    private func visiblePageGeometry(_ pager: PagedReaderView, at index: Int) -> [CGRect]? {
        guard !pager.isHidden, !pager.hasPageTurnInProgress,
              let scroll = scrollView(in: pager), pager.bounds.width > 0,
              abs(scroll.contentOffset.x - pager.bounds.width * CGFloat(index)) <= 2,
              let page = pageViews(in: pager)[safe: index],
              let first = firstVisiblePageText(in: page, viewport: pager) else { return nil }
        if #available(iOS 17.4, *), scroll.isScrollAnimating { return nil }
        return [scroll.bounds, page.convert(page.bounds, to: pager), first.convert(first.bounds, to: pager)]
    }

    private func visibleScrollGeometry(_ table: UITableView) -> [CGRect]? {
        let viewport = table.bounds.inset(by: table.adjustedContentInset)
        guard !table.isHidden, table.bounds.height > 0,
              let first = table.indexPathsForVisibleRows?.min(by: { $0.row < $1.row }),
              let cell = table.cellForRow(at: first), !cell.isHidden,
              !cell.frame.intersection(viewport).isEmpty else { return nil }
        if #available(iOS 17.4, *), table.isScrollAnimating { return nil }
        return [table.bounds, cell.frame, CGRect(origin: .zero, size: table.contentSize)]
    }

    private func firstVisiblePageText(in page: ReaderPageContentView, viewport: UIView) -> ReaderBlockContentView? {
        var visible: [(ReaderBlockContentView, CGFloat)] = []
        @MainActor func visit(_ view: UIView, clip: CGRect) {
            guard !view.isHidden else { return }
            let clip = view.clipsToBounds ? view.convert(view.bounds, to: viewport).intersection(clip) : clip
            guard !clip.isEmpty else { return }
            if let block = view as? ReaderBlockContentView, let text = block.readingTextView,
               !text.isHidden, !text.text.isEmpty {
                let frame = text.convert(text.bounds, to: viewport).intersection(clip)
                if !frame.isEmpty { visible.append((block, frame.minY)) }
            }
            for child in view.subviews { visit(child, clip: clip) }
        }
        visit(page, clip: viewport.bounds)
        return visible.min { $0.1 < $1.1 }?.0
    }

    private func readPersistedParagraph(id: UUID, in store: NSPersistentContainer) async throws -> UUID? {
        let context = store.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            request.fetchLimit = 1
            return try XCTUnwrap(context.fetch(request).first).lastParagraphID
        }
    }

    @MainActor
    private func pageViews(in pager: PagedReaderView) -> [ReaderPageContentView] {
        guard let scroll = scrollView(in: pager) else { return [] }
        return scroll.subviews.compactMap { $0 as? ReaderPageContentView }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    private func scrollView(in root: UIView) -> UIScrollView? {
        findView(ofType: UIScrollView.self, in: root)
    }

    private func findView<T: UIView>(ofType type: T.Type, in root: UIView) -> T? {
        if let match = root as? T { return match }
        for subview in root.subviews {
            if let match = findView(ofType: type, in: subview) { return match }
        }
        return nil
    }

    /// Every non-hidden text string drawn inside a view subtree, in display
    /// order: block text views, then labels.
    private func texts(in root: UIView) -> [String] {
        var result: [String] = []
        if let textView = root as? UITextView, !root.isHidden {
            result.append(textView.text)
        }
        if let label = root as? UILabel, !root.isHidden {
            result.append(label.text ?? "")
        }
        for subview in root.subviews where !subview.isHidden {
            result.append(contentsOf: texts(in: subview))
        }
        return result
    }

    /// Text views with their frames converted into `ancestor`'s coordinate
    /// space, so assertions can check positive sizes and real visibility.
    private func textFrames(in root: UIView, coordinatesOf ancestor: UIView) -> [(text: String, frame: CGRect)] {
        var result: [(text: String, frame: CGRect)] = []
        if let textView = root as? UITextView, !root.isHidden, !textView.text.isEmpty {
            result.append((text: textView.text, frame: textView.convert(textView.bounds, to: ancestor)))
        }
        for subview in root.subviews where !subview.isHidden {
            result.append(contentsOf: textFrames(in: subview, coordinatesOf: ancestor))
        }
        return result
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    @MainActor
    private func fetchDocument(id: UUID, in context: NSManagedObjectContext) throws -> ReadingDocument {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try XCTUnwrap(context.fetch(request).first)
    }

}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Import hooks used by the opening-during-import test

extension ImportEngine {
    /// Creates the document row the way a running import does, so the reader
    /// can open while the batches are still arriving. Returns the real client
    /// the flow would hand to the reader.
    @MainActor
    static func makeTestJob(
        id: UUID,
        title: String,
        format: ReadingFormat,
        url: URL,
        context: NSManagedObjectContext
    ) async throws -> ReaderAPI {
        let sections = [DocumentSection(index: 0, title: title)]
        let sectionsData = try? JSONEncoder().encode(sections)
        try await context.perform {
            let document = ReadingDocument(context: context)
            document.id = id
            document.title = title
            document.importedAt = .now
            document.originalText = ""
            document.formatRaw = format.rawValue
            document.sourceFileName = url.lastPathComponent
            document.importStateRaw = ImportState.importing.rawValue
            document.importCursor = 0
            document.importTotal = 1
            document.paragraphCount = 0
            document.sectionsData = sectionsData
            try context.save()
        }
        return ReaderAPI()
    }

    /// Saves the paragraphs of an already-created importing document, the way
    /// `ImportEngine.persist` does for the TXT branch.
    @MainActor
    static func importDocument(
        from url: URL,
        format: ReadingFormat,
        into context: NSManagedObjectContext,
        existingDocumentID: UUID,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws {
        let imported = try DocumentImporter.read(url)
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", existingDocumentID as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else {
                throw DocumentImporter.ImportError.missingSource
            }
            var nextPosition = Int64(0)
            for (order, seed) in imported.paragraphs.enumerated() {
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = StableIdentifier.make(
                    documentID: existingDocumentID,
                    key: "section/0/paragraph/\(order)"
                )
                paragraph.position = nextPosition
                paragraph.text = seed.text
                paragraph.sectionIndex = 0
                paragraph.orderInSection = Int64(order)
                paragraph.document = document
                nextPosition += 1
            }
            document.paragraphCount = Int64(imported.paragraphs.count)
            document.importCursor = 1
            document.importTotal = 1
            document.importStateRaw = ImportState.ready.rawValue
            try context.save()
        }
        await progress(ImportUpdate(
            documentID: existingDocumentID,
            title: "Tardío",
            completed: 1,
            total: 1,
            state: .ready,
            error: nil
        ))
    }
}
