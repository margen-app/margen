import CoreData
import UIKit
import XCTest
@testable import Margen

/// Drives the real `ReaderViewController` inside a window at the host screen's
/// size, over a real imported fixture, and asserts what is actually on
/// screen: positive, visible text frames in both display modes, no jump on
/// mode changes, and a live import-opening callback.
@MainActor
final class ReaderInitialLayoutTests: XCTestCase {
    private var savedContext: NSManagedObjectContext?
    private var savedImporter: ImportCoordinator?
    private var savedMode: String?
    private weak var window: UIWindow?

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

        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertEqual(evidence.rowCount, 40, "The first window should be resident.")
        XCTAssertGreaterThanOrEqual(evidence.visibleTexts.count, 1, "No text is on screen.")
        XCTAssertGreaterThan(evidence.tableHeight, 300, "The reading surface collapsed.")
        XCTAssertTrue(
            evidence.visibleTexts.contains { $0.contains("Párrafo número 0") },
            "The first paragraph should be visible at the top of a fresh import."
        )
        XCTAssertGreaterThan(evidence.containerHeight, 300, "The reader container collapsed.")
    }

    // MARK: - Page mode round trip

    @MainActor
    func testPageModeShowsVisiblePagesAndScrollModeReturnsToSameBlock() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        await settle(seconds: 0.3)

        let scrollTopBefore = try firstVisibleRowText(in: reader)

        try switchMode(in: reader)
        await settle(seconds: 0.8)
        // The window-level flush does not reach pages composed after the
        // switch; force the pager's own layout pass before asserting frames.
        flushLayoutUnder(reader.view)

        let pager = try XCTUnwrap(findView(ofType: PagedReaderView.self, in: reader.view), "Pager is missing in page mode.")
        XCTAssertFalse(pager.isHidden)
        XCTAssertGreaterThan(pager.bounds.height, 300, "Pager collapsed.")
        let pageScroll = try XCTUnwrap(scrollView(in: pager), "Pager has no scroll surface.")
        let pageTexts = texts(in: pager).filter { !$0.isEmpty }
        XCTAssertFalse(pageTexts.isEmpty, "No text is on screen in page mode.")
        let pages = pageViews(in: pager)
        XCTAssertFalse(
            pages.isEmpty,
            "No composed page exists; page geometry never settled."
        )
        for view in pages {
            XCTAssertGreaterThan(view.bounds.height, 80, "A composed page collapsed to \(view.bounds).")
            XCTAssertEqual(view.bounds.width, pager.bounds.width, accuracy: 1, "Page width does not match the pager.")
        }
        XCTAssertEqual(
            pageScroll.contentSize.width,
            pager.bounds.width * CGFloat(pages.count),
            accuracy: 1
        )
        XCTAssertEqual(pageScroll.contentOffset.x, 0, accuracy: 1, "Page mode did not open at the reading position.")

        try switchMode(in: reader)
        await settle(seconds: 0.8)

        let scrollTopAfter = try firstVisibleRowText(in: reader)
        XCTAssertEqual(scrollTopAfter, scrollTopBefore, "Returning to scroll mode jumped to another block.")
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
    }

    // MARK: - EPUB through the same pipeline

    @MainActor
    func testZZLayoutProbe() async throws {
        let store = try await makeStore()
        let id = try await importTXT(into: store, paragraphs: 60)
        let reader = try await makeWindowedReader(documentID: id)
        let preSwitch = ProcessInfo.processInfo.environment["PRE_SWITCH"] != nil
        if preSwitch {
            await settle(seconds: 0.3)
            _ = try? firstVisibleRowText(in: reader)
        }

        func allSubviews(_ root: UIView) -> [UIView] {
            root.subviews.flatMap { [$0] + allSubviews($0) }
        }

        try switchMode(in: reader)
        await settle(seconds: 0.8)

        let pager = try XCTUnwrap(allSubviews(reader.view).compactMap { $0 as? PagedReaderView }.first)
        let pagerScroll = try XCTUnwrap(allSubviews(pager).compactMap { $0 as? UIScrollView }.first)
        print("PROBE pager \(pager)")
        print("PROBE pagerScroll \(pagerScroll)")
        let pages = pagerScroll.subviews.compactMap { $0 as? ReaderPageContentView }
        print("PROBE pages count=\(pages.count) before-flush")
        print("PROBE scroll bounds=\(pagerScroll.bounds) contentGuide=\(pagerScroll.contentLayoutGuide.frame) frameGuide=\(pagerScroll.frameLayoutGuide.frame)")
        pagerScroll.layoutIfNeeded()
        print("PROBE pages after scroll.flush: \(pages.map { "\($0.frame)" })")
        for page in pages.prefix(3) {
            print("PROBE page frame=\(page.frame) translates=\(page.translatesAutoresizingMaskIntoConstraints)")
            for constraint in page.constraintsAffectingLayout(for: .vertical) {
                print("PROBE   V: \(constraint)")
            }
            for constraint in page.constraintsAffectingLayout(for: .horizontal) {
                print("PROBE   H: \(constraint)")
            }
            let texts = allSubviews(page).compactMap { $0 as? UITextView }
            print("PROBE page textViews=\(texts.count) first=\(texts.first.map { "frame=\($0.frame)" } ?? "none")")
        }
    }

    @MainActor
    func testFreshEPUBImportShowsVisibleTextInScrollMode() async throws {
        let store = try await makeStore()
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Libro.epub")
        try Data(base64Encoded: Self.sampleEPUB, options: .ignoreUnknownCharacters)!.write(to: url)
        let id = try await ImportEngine.importDocument(from: url, format: .epub, into: store.viewContext, progress: { _ in })

        let reader = try await makeWindowedReader(documentID: id)
        let evidence = try visibleTextEvidence(in: reader)
        XCTAssertFalse(evidence.visibleTexts.isEmpty, "An imported EPUB shows no text in the reader.")
        XCTAssertGreaterThan(evidence.tableHeight, 300)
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
    private func importTXT(into store: NSPersistentContainer, paragraphs: Int) async throws -> UUID {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Libro de prueba.txt")
        let lines = (0..<paragraphs).map { "Párrafo número \($0) del libro de prueba." }
        try Data(lines.joined(separator: "\n\n").utf8).write(to: url)
        return try await ImportEngine.importDocument(from: url, format: .txt, into: store.viewContext, progress: { _ in })
    }

    /// The same window geometry the app builds on a real device, with the
    /// reader pushed on a navigation stack like the Biblioteca flow.
    @MainActor
    private func makeWindowedReader(
        documentID: UUID,
        client: ReaderAPI = ReaderAPI()
    ) throws -> ReaderViewController {
        let reader = ReaderViewController(documentID: documentID, client: client)
        reader.hidesBottomBarWhenPushed = true
        let navigation = UINavigationController(rootViewController: reader)

        let screenBounds: CGRect
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            screenBounds = scene.screen.bounds
        } else {
            screenBounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        }
        let window = UIWindow(frame: screenBounds)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        self.window = window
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

    // MARK: - On-screen evidence

    struct Evidence {
        let rowCount: Int
        let tableHeight: CGFloat
        let containerHeight: CGFloat
        let visibleTexts: [String]
    }

    @MainActor
    private func visibleTextEvidence(in reader: ReaderViewController) throws -> Evidence {
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view), "The scroll table is missing.")
        let container = try XCTUnwrap(table.superview, "The table has no container.")
        var visibleTexts: [String] = []
        for case let cell as ReaderBlockCell in table.visibleCells where !cell.isHidden {
            let frame = cell.convert(cell.contentView.bounds, to: reader.view)
            guard frame.intersects(reader.view.bounds), frame.height > 4 else { continue }
            visibleTexts.append(contentsOf: texts(in: cell).filter { !$0.isEmpty })
        }
        return Evidence(
            rowCount: table.numberOfRows(inSection: 0),
            tableHeight: table.bounds.height,
            containerHeight: container.bounds.height,
            visibleTexts: visibleTexts
        )
    }

    @MainActor
    private func firstVisibleRowText(in reader: ReaderViewController) throws -> String? {
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        for case let cell as ReaderBlockCell in table.visibleCells {
            let frame = cell.convert(cell.contentView.bounds, to: reader.view)
            if frame.intersects(reader.view.bounds), frame.height > 4 {
                return texts(in: cell).first { !$0.isEmpty }
            }
        }
        return nil
    }

    @MainActor
    private func pageViews(in pager: PagedReaderView) -> [ReaderPageContentView] {
        guard let scroll = scrollView(in: pager) else { return [] }
        return scroll.subviews.compactMap { $0 as? ReaderPageContentView }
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

    private static let sampleEPUB = """
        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
    """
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
