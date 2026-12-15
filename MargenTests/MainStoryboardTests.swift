import CoreData
import UIKit
import XCTest
@testable import Margen

@MainActor
final class MainStoryboardTests: XCTestCase {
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
        let root = RootContainerViewController(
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
        XCTAssertTrue(stacks[0].popViewController(animated: false) === reader)
        XCTAssertTrue(stacks[0].topViewController === home)
    }

    private func button(_ identifier: String, below view: UIView) -> UIButton? {
        firstView(in: view) { (control: UIButton) in control.accessibilityIdentifier == identifier }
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
