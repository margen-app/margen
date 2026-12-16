import CoreData
import PDFKit
import UIKit
import XCTest
@testable import Margen

final class ReaderFlowTests: XCTestCase {
    @MainActor
    func testUIKitReaderShowsActionsOnlyForSelectedBlock() {
        let view = ReaderBlockContentView(frame: .zero)
        let text = "Un fragmento para leer."
        let block = ReadingBlock(paragraphID: UUID(), index: 0, startUTF16: 0, endUTF16: text.utf16.count, text: text)
        var openedHelp = false

        for isSelected in [false, true] {
            view.configure(
                block: block,
                kind: .body,
                isSelected: isSelected,
                isSpeaking: false,
                wordRange: nil,
                speechState: nil,
                onSelect: {},
                onListenDevice: {},
                onListenCloud: {},
                onUnderstand: { openedHelp = true }
            )
            XCTAssertTrue(view.understandButton.isDescendant(of: view))
            XCTAssertEqual(view.understandButton.superview?.isHidden, !isSelected)
        }

        view.understandButton.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(openedHelp)
    }

    @MainActor
    func testUIKitParagraphHelpShowsTheOriginalAndAllActions() {
        let paragraph = "Este es el fragmento original."
        let help = ParagraphHelpViewController.instantiate(paragraph: paragraph, client: ReaderAPI())
        help.loadViewIfNeeded()

        func visibleSubviews(in view: UIView) -> [UIView] {
            view.subviews.filter { !$0.isHidden }.flatMap { [$0] + visibleSubviews(in: $0) }
        }

        let visibleViews = visibleSubviews(in: help.view)
        let passages = visibleViews.compactMap { ($0 as? UITextView)?.text }
        let titles = visibleViews.compactMap { ($0 as? UIButton)?.configuration?.title }

        XCTAssertTrue(passages.contains(paragraph))
        XCTAssertTrue(Set(["Pista", "Claro", "Explícalo tú"]).isSubset(of: titles))
    }

    @MainActor
    func testParagraphHelpChangesPoseWithoutSendingARequest() throws {
        let help = ParagraphHelpViewController.instantiate(paragraph: "Este es el fragmento original.", client: ReaderAPI())
        help.loadViewIfNeeded()

        @MainActor func descendants(_ root: UIView) -> [UIView] {
            root.subviews.flatMap { [$0] + descendants($0) }
        }
        let views = descendants(help.view)
        let scene = try XCTUnwrap(views.compactMap { $0 as? MargiSectionScene }.first)
        for (identifier, context) in [
            ("paragraphHelp.claro", MargiContext.clarity),
            ("paragraphHelp.hint", .hint),
            ("paragraphHelp.explain", .selfExplanation),
        ] {
            let button = try XCTUnwrap(views.compactMap { $0 as? UIButton }.first {
                $0.accessibilityIdentifier == identifier
            })
            button.sendActions(for: .primaryActionTriggered)
            XCTAssertEqual(scene.artwork.context, context)
            XCTAssertNil(help.presentedViewController)
            XCTAssertTrue(button.accessibilityTraits.contains(.selected))
        }
        let consent = try XCTUnwrap(views.compactMap { $0 as? UISwitch }.first)
        XCTAssertFalse(consent.isOn)
    }

    func testTextImportPreservesSourceAndSplitsUnicodeParagraphs() throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Apuntes.TXT")
        let original = "Árbol\r\nsegunda línea\r\n  \r\nPárrafo dos\u{2029}Párrafo tres"
        var bytes = Data([0xEF, 0xBB, 0xBF])
        bytes.append(contentsOf: original.utf8)
        try bytes.write(to: url)

        let imported = try DocumentImporter.read(url)

        XCTAssertEqual(imported.original, original)
        XCTAssertEqual(imported.paragraphs.map(\.text), ["Árbol\nsegunda línea", "Párrafo dos", "Párrafo tres"])
    }

    func testRejectsBlankAndUnreadableText() throws {
        let directory = try temporaryDirectory()
        let url = directory.appendingPathComponent("Empty.txt")
        try Data([0xEF, 0xBB, 0xBF, 0x20]).write(to: url)
        XCTAssertThrowsError(try DocumentImporter.read(url)) {
            XCTAssertEqual($0 as? DocumentImporter.ImportError, .noText)
        }

        try Data([0xC3, 0x28]).write(to: url)
        XCTAssertThrowsError(try DocumentImporter.read(url)) {
            XCTAssertEqual($0 as? DocumentImporter.ImportError, .unknownEncoding)
        }
    }

    @MainActor
    func testPDFImportsSelectableTextAndRejectsPageWithoutText() throws {
        let directory = try temporaryDirectory()
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 300))
        let selectable = directory.appendingPathComponent("Reading.pdf")
        try renderer.writePDF(to: selectable) { context in
            context.beginPage()
            ("Texto seleccionable" as NSString).draw(
                at: CGPoint(x: 20, y: 20),
                withAttributes: [.font: UIFont.systemFont(ofSize: 16)]
            )
        }
        XCTAssertEqual(try DocumentImporter.read(selectable).paragraphs.map(\.text), ["Texto seleccionable"])

        let noText = directory.appendingPathComponent("ImageOnly.pdf")
        let imageBounds = CGRect(x: 0, y: 0, width: 50, height: 50)
        let image = UIGraphicsImageRenderer(size: imageBounds.size).image { context in
            UIColor.black.setFill()
            context.fill(imageBounds)
        }
        let imagePDF = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 300))
        try imagePDF.writePDF(to: noText) { context in
            context.beginPage()
            image.draw(at: CGPoint(x: 20, y: 20))
        }
        XCTAssertEqual(try XCTUnwrap(PDFDocument(url: noText)).pageCount, 1)
        XCTAssertThrowsError(try DocumentImporter.read(noText)) {
            XCTAssertEqual($0 as? DocumentImporter.ImportError, .noText)
        }
    }

    @MainActor
    func testStableParagraphsAndProgressAfterReopeningStore() throws {
        let fixture = try SQLiteTestFixture(label: "ReaderProgress")
        defer { fixture.cleanUp() }
        let file = fixture.directory.appendingPathComponent("Reading.txt")
        let original = "Primer párrafo.\r\n\r\nSegundo párrafo."
        try Data(original.utf8).write(to: file)
        let imported = try DocumentImporter.read(file)

        let documentID: UUID
        let savedParagraphIDs: [UUID]
        do {
            let context = try openStore(at: fixture.storeURL)
            fixture.track(context)
            try imported.save(to: context)
            let document = try fetchDocument(in: context)
            documentID = document.id
            savedParagraphIDs = document.orderedParagraphs.map(\.id)
            XCTAssertEqual(savedParagraphIDs.count, 2)
            XCTAssertEqual(Set(savedParagraphIDs).count, 2)

            let lastID = try XCTUnwrap(savedParagraphIDs.last)
            try document.savePosition(lastID)
            try document.savePosition(UUID())
            XCTAssertEqual(document.lastParagraphID, lastID)

            try fixture.closeStore()
        }

        let reopened = try openStore(at: fixture.storeURL)
        fixture.track(reopened)
        let restored = try fetchDocument(in: reopened)
        XCTAssertEqual(restored.id, documentID)
        XCTAssertEqual(restored.originalText, original)
        XCTAssertEqual(restored.orderedParagraphs.map(\.text), imported.paragraphs.map(\.text))
        XCTAssertEqual(restored.orderedParagraphs.map(\.id), savedParagraphIDs)
        XCTAssertEqual(restored.resumableParagraphID, savedParagraphIDs.last)
        restored.lastParagraphID = UUID()
        XCTAssertNil(restored.resumableParagraphID)
    }

    func testClaroSendsOnlySelectedParagraphAndCanRetry() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ClaroStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        let selectedParagraph = "Esta es la sección con 7 ejemplos."

        do {
            _ = try await api.clarify(selectedParagraph)
            XCTFail("Expected the first request to fail.")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Inténtalo de nuevo.")
        }

        let rewritten = try await api.clarify(selectedParagraph)
        XCTAssertEqual(rewritten, "Hay 7 ejemplos en esta sección.")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    @MainActor
    private func openStore(at url: URL) throws -> NSManagedObjectContext {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: Persistence.makeModel())
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private func fetchDocument(in context: NSManagedObjectContext) throws -> ReadingDocument {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        return try XCTUnwrap(context.fetch(request).first)
    }
}

private final class ClaroStub: URLProtocol {
    private static let attempts = NSLock()
    private static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let payload = try? JSONDecoder().decode([String: String].self, from: requestBody())
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/v1/claro")
        XCTAssertEqual(payload, ["paragraph": "Esta es la sección con 7 ejemplos."])

        let attempt = Self.attempts.withLock {
            Self.requestCount += 1
            return Self.requestCount
        }
        let failure = !attempt.isMultiple(of: 2)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: failure ? 502 : 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json", "Cache-Control": "no-store"]
        )!
        let body = failure ? #"{"error":"Inténtalo de nuevo."}"# : #"{"text":"Hay 7 ejemplos en esta sección."}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private func requestBody() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1_024
        var bytes = [UInt8](repeating: 0, count: bufferSize)
        while true {
            let count = stream.read(&bytes, maxLength: bufferSize)
            if count <= 0 { break }
            data.append(contentsOf: bytes.prefix(count))
        }
        return data
    }
}
