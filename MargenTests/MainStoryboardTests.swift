import CoreData
import UIKit
import XCTest
@testable import Margen

@MainActor
final class MainStoryboardTests: XCTestCase {
    func testAcademicStoryboardResourcesReplaceTheStandaloneScreens() {
        XCTAssertNil(Bundle.main.url(forResource: "LaunchOverlayView", withExtension: "nib"))
        for scene in ["Main", "Importacion", "Repaso", "Lector", "Herramientas"] {
            XCTAssertNotNil(Bundle.main.url(forResource: scene, withExtension: "storyboardc"), scene)
        }
        for scene in ["Inicio", "Biblioteca", "Cuenta", "Ajustes", "AyudaIA", "Audio", "OCR",
                      "Notas", "Visualizadores", "Busqueda", "Contenidos", "Narracion"] {
            XCTAssertNil(Bundle.main.url(forResource: scene, withExtension: "storyboardc"), scene)
        }
    }

    func testMainLoadsProductionRootsAndReturnsFromCuentaAndLector() async throws {
        let previousContext = AppServices.context
        let previousImporter = AppServices.importer
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try XCTUnwrap(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
        let previousWindow = scene.windows.first(where: \.isKeyWindow)

        let persistence = Persistence(inMemory: true)
        let importer = ImportCoordinator()
        let client = ReaderAPI(configuredURL: nil, token: nil)
        let auth = SupabaseAuthController(configuration: nil)
        let analytics = AnalyticsService(auth: auth)
        let root = RootContainerViewController.instantiate(
            persistence: persistence,
            importer: importer,
            client: client,
            defaultLibrary: DefaultLibraryImporter(importer: importer),
            auth: auth,
            analytics: analytics
        )
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
            AppServices.context = previousContext
            AppServices.importer = previousImporter
        }

        try await waitUntil("Main attached") { root.children.contains { $0 is MargenTabBarController } }
        let tabs = try XCTUnwrap(root.children.first as? MargenTabBarController)
        let stacks = try XCTUnwrap(tabs.viewControllers as? [UINavigationController])
        XCTAssertEqual(stacks.count, 3)
        guard stacks.count == 3 else { return }
        let home = try XCTUnwrap(stacks[0].topViewController as? HomeViewController)
        XCTAssertTrue(stacks[1].topViewController is LibraryViewController)
        XCTAssertTrue(stacks[2].topViewController is RepasoHomeViewController)
        XCTAssertEqual(tabs.selectedIndex, AppTab.inicio.index)

        XCTAssertTrue(AppServices.context === persistence.context)
        XCTAssertNil(MainStoryboardDependencies.decoding)
        root.selectTab(.biblioteca)
        XCTAssertTrue(tabs.selectedViewController === stacks[1])
        root.selectTab(.repaso)
        XCTAssertTrue(tabs.selectedViewController === stacks[2])
        root.selectTab(.inicio)
        XCTAssertTrue(tabs.selectedViewController === stacks[0])

        let accountButton = try XCTUnwrap(button("Inicio.Cuenta", below: home.view))
        accountButton.sendActions(for: .primaryActionTriggered)
        try await waitUntil("Cuenta presented") {
            tabs.presentedViewController != nil || root.presentedViewController != nil
        }
        let account = try XCTUnwrap((tabs.presentedViewController ?? root.presentedViewController) as? UINavigationController)
        XCTAssertTrue(account.topViewController is AccountViewController)
        try await waitUntil("Cuenta animation completed") { !account.isBeingPresented }
        await withCheckedContinuation { continuation in
            account.dismiss(animated: false) { continuation.resume() }
        }
        XCTAssertTrue(stacks[0].topViewController === home)

        let context = try XCTUnwrap(persistence.context)
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Lectura del storyboard principal"
        document.importedAt = Date()
        document.originalText = "Este fragmento pertenece al documento seleccionado."
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        let paragraph = ReadingParagraph(context: context)
        paragraph.id = UUID()
        paragraph.position = 0
        paragraph.sectionIndex = 0
        paragraph.orderInSection = 0
        paragraph.kindRaw = ParagraphKind.body.rawValue
        paragraph.text = document.originalText
        paragraph.document = document
        document.paragraphCount = 1
        try context.save()

        try await waitUntil("Inicio observes the in-memory document") {
            self.button("Inicio.Continuar", below: home.view)?.isHidden == false
        }
        let readButton = try XCTUnwrap(button("Inicio.Continuar", below: home.view))
        readButton.sendActions(for: .touchUpInside)
        try await waitUntil("Lector pushed") { stacks[0].topViewController is ReaderViewController }
        let reader = try XCTUnwrap(stacks[0].topViewController as? ReaderViewController)
        XCTAssertTrue(reader.hidesBottomBarWhenPushed)
        XCTAssertTrue(stacks[0].viewControllers.first === home)
        try await waitUntil("Lector displays the selected document title") {
            reader.navigationItem.title == document.title || reader.title == document.title
        }
        try await waitUntil("Lector transition completed") { stacks[0].transitionCoordinator == nil }
        window.layoutIfNeeded()
        reader.view.layoutIfNeeded()
        let table = try XCTUnwrap(firstView(in: reader.view) { $0 is UITableView } as? UITableView)
        let bodyCell = try XCTUnwrap(table.visibleCells.compactMap { $0 as? ReaderBlockCell }
            .first { $0.content.kind == .body && $0.content.block?.paragraphID == paragraph.id })
        let textView = try XCTUnwrap(bodyCell.content.readingTextView)
        XCTAssertTrue(textView.hasText)
        XCTAssertEqual(textView.text, bodyCell.content.block?.text)
        let renderedReader = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
            XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
        }
        let renderedPNG = try XCTUnwrap(renderedReader.pngData())
        let attachment = XCTAttachment(data: renderedPNG, uniformTypeIdentifier: "public.png")
        attachment.name = "Main-production-route-first-reader-render"
        attachment.lifetime = .keepAlways
        add(attachment)
        try assertReaderPixels(renderedPNG, textView: textView, in: window, viewport: table)
        XCTAssertTrue(stacks[0].popViewController(animated: false) === reader)
        XCTAssertTrue(stacks[0].topViewController === home)
    }

    func testToolStoryboardsBindActionsToTheirInjectedControllers() throws {
        let passage = "Este fragmento se conserva al cambiar de herramienta."
        let help = ParagraphHelpViewController.instantiate(
            paragraph: passage, client: ReaderAPI(configuredURL: nil, token: nil)
        )
        help.loadViewIfNeeded()
        let hint = try XCTUnwrap(button("paragraphHelp.hint", below: help.view))
        let claro = try XCTUnwrap(button("paragraphHelp.claro", below: help.view))
        let request = try XCTUnwrap(button("paragraphHelp.requestHint", below: help.view))
        XCTAssertEqual(hint.actions(forTarget: help, forControlEvent: .primaryActionTriggered), ["selectHint"])
        XCTAssertEqual(request.actions(forTarget: help, forControlEvent: .primaryActionTriggered), ["requestHint"])
        let consent = try XCTUnwrap(firstView(in: help.view) { (control: UISwitch) in
            control.accessibilityIdentifier == "paragraphHelp.consent"
        })
        XCTAssertEqual(consent.actions(forTarget: help, forControlEvent: .valueChanged), ["consentChanged"])
        XCTAssertFalse(consent.isOn)
        claro.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(claro.accessibilityTraits.contains(.selected))
        XCTAssertEqual(help.paragraph, passage)
        XCTAssertTrue(help.navigationItem.rightBarButtonItem?.target === help)

        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        let documentID = UUID()
        let ocr = ScannedPagesViewController.instantiate(
            documentID: documentID,
            pdfURL: URL(fileURLWithPath: "/tmp/margen-storyboard-fixture.pdf"),
            pages: [0], context: context
        )
        ocr.loadViewIfNeeded()
        let recognize = try XCTUnwrap(firstView(in: ocr.view) { (control: UIButton) in
            control.configuration?.title == "Reconocer texto"
        })
        XCTAssertEqual(recognize.actions(forTarget: ocr, forControlEvent: .primaryActionTriggered), ["recognize"])
        XCTAssertEqual(ocr.documentID, documentID)
        XCTAssertEqual(ocr.pages, [0])
        XCTAssertTrue(ocr.context === context)
        XCTAssertTrue(ocr.navigationItem.rightBarButtonItem?.target === ocr)
    }

    private func button(_ identifier: String, below view: UIView) -> UIButton? {
        firstView(in: view) { (control: UIButton) in control.accessibilityIdentifier == identifier }
    }

    func testOCRStoryboardCancelsDiscardsAndSavesOnlyTheSelectedPage() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext
        context.automaticallyMergesChangesFromParent = true
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "OCR local de prueba"
        document.importedAt = Date()
        document.originalText = "Texto original conservado"
        document.formatRaw = ReadingFormat.pdf.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        document.missingPagesData = try JSONEncoder().encode([0, 1])
        try context.save()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("ocr-storyboard-\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: source) }
        let size = CGSize(width: 600, height: 220)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { drawing in
            UIColor.white.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            ("El agua cambia de estado con el calor." as NSString).draw(
                at: CGPoint(x: 24, y: 70),
                withAttributes: [.font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.black]
            )
        }
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { drawing in
            for _ in 0..<2 {
                drawing.beginPage()
                image.draw(at: .zero)
            }
        }.write(to: source)

        let ocr = ScannedPagesViewController.instantiate(
            documentID: document.id, pdfURL: source, pages: [0], context: context
        )
        ocr.loadViewIfNeeded()
        func control(_ title: String) throws -> UIButton {
            try XCTUnwrap(firstView(in: ocr.view) { (button: UIButton) in
                button.configuration?.title == title
            })
        }
        func waitForPreview() async throws {
            for _ in 0..<200 {
                if self.firstView(in: ocr.view, matching: { (button: UIButton) in
                    button.configuration?.title == "Guardar texto"
                }) != nil { return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            XCTFail("OCR did not show its preview")
            throw CocoaError(.coderReadCorrupt)
        }

        // Cancel before the recognition task runs; no source data is saved.
        try control("Reconocer texto").sendActions(for: .primaryActionTriggered)
        try control("Cancelar").sendActions(for: .primaryActionTriggered)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(document.missingPages, [0, 1])
        XCTAssertEqual(document.paragraphCount, 0)

        try control("Reconocer texto").sendActions(for: .primaryActionTriggered)
        try await waitForPreview()
        XCTAssertEqual(document.paragraphCount, 0, "Preview must not save automatically")
        XCTAssertNotNil(firstView(in: ocr.view) { (text: UITextView) in
            text.text.localizedCaseInsensitiveContains("agua")
        })
        try control("Descartar").sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(document.missingPages, [0, 1])
        XCTAssertEqual(document.paragraphCount, 0)

        try control("Reconocer texto").sendActions(for: .primaryActionTriggered)
        try await waitForPreview()
        try control("Guardar texto").sendActions(for: .primaryActionTriggered)
        try await waitUntil("OCR saves the explicitly accepted page") { document.paragraphCount > 0 }
        XCTAssertEqual(document.missingPages, [1])
        XCTAssertEqual(document.originalText, "Texto original conservado")
        XCTAssertTrue(document.orderedParagraphs.allSatisfy { $0.sectionIndex == 0 })
        XCTAssertTrue(document.orderedParagraphs.map(\.text).joined().localizedCaseInsensitiveContains("agua"))
    }

    func testAudioStoryboardKeepsPreparationOffUntilItsExplicitAction() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Audio de prueba sin enviar"
        document.importedAt = Date()
        document.originalText = "Este texto permanece local."
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        try context.save()
        let preparation = BookAudioPreparation()
        let audio = BookAudioSheetViewController.instantiate(
            documentID: document.id, context: context,
            client: ReaderAPI(configuredURL: nil, token: nil), preparation: preparation
        )
        audio.loadViewIfNeeded()
        let prepare = try XCTUnwrap(firstView(in: audio.view) { (button: UIButton) in
            button.configuration?.title == "Preparar audio del libro"
        })
        XCTAssertEqual(prepare.actions(forTarget: audio, forControlEvent: .primaryActionTriggered), ["prepareAudio"])
        XCTAssertFalse(prepare.isHidden)
        XCTAssertTrue(prepare.isEnabled)
        XCTAssertNil(document.audioOptInAt)
        XCTAssertNil(preparation.counts(documentID: document.id, context: context))
        XCTAssertFalse(preparation.isRunning)
        XCTAssertNotNil(firstView(in: audio.view) { (label: UILabel) in
            label.text?.contains("se enviará a Deepgram") == true
        })
        XCTAssertTrue(audio.navigationItem.rightBarButtonItem?.target === audio)
    }

    func testCuentaStoryboardFormConnectsBothActionsAndUsesScaledFonts() async throws {
        let endpoint = try XCTUnwrap(URL(string: "https://cuenta.margen.invalid"))
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: endpoint, apiKey: "offline-fixture")
        )
        let controller = AccountViewController.instantiate(auth: auth, analytics: AnalyticsService(auth: auth))
        let view = try XCTUnwrap(controller.view)
        let email = try XCTUnwrap(firstView(in: view) { (field: UITextField) in field.textContentType == .emailAddress })
        let password = try XCTUnwrap(firstView(in: view) { (field: UITextField) in field.textContentType == .password })
        let name = try XCTUnwrap(firstView(in: view) { (field: UITextField) in field.textContentType == .nickname })
        let title = try XCTUnwrap(firstView(in: view) { (label: UILabel) in
            label.text == "Iniciar sesión o crear una cuenta"
        })
        XCTAssertTrue(password.isSecureTextEntry)
        XCTAssertTrue(title.adjustsFontForContentSizeCategory)
        XCTAssertTrue([email, password, name].allSatisfy(\.adjustsFontForContentSizeCategory))
        XCTAssertTrue(title.font.fontName.hasPrefix("PlusJakartaSans"))

        let signIn = try XCTUnwrap(firstView(in: view) { (button: UIButton) in
            button.configuration?.title == "Iniciar sesión"
        })
        let signUp = try XCTUnwrap(firstView(in: view) { (button: UIButton) in
            button.configuration?.title == "Crear cuenta"
        })

        email.text = "lector@example.invalid"
        password.text = "corta"
        signIn.sendActions(for: .primaryActionTriggered)
        try await waitUntil("Cuenta validates the short password") {
            self.firstView(in: view) { (label: UILabel) in
                label.text == SupabaseAuthError.weakPassword.errorDescription
            } != nil
        }

        password.text = "lectura123"
        name.text = "?"
        signUp.sendActions(for: .primaryActionTriggered)
        try await waitUntil("Cuenta validates the display name on sign up") {
            self.firstView(in: view) { (label: UILabel) in
                label.text == "Usa un nombre de 2 a 32 caracteres, sin símbolos raros."
            } != nil
        }
        XCTAssertNil(auth.session)
    }

    private func firstView<View: UIView>(in view: UIView, matching: (View) -> Bool) -> View? {
        if let candidate = view as? View, matching(candidate) { return candidate }
        for child in view.subviews {
            if let match = firstView(in: child, matching: matching) { return match }
        }
        return nil
    }

    private func waitUntil(_ label: String, _ ready: () -> Bool) async throws {
        for _ in 0..<80 {
            if ready() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting for \(label)")
        throw CocoaError(.coderReadCorrupt)
    }
}
