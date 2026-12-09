import CoreData
import UIKit
import XCTest
@testable import Margen

@MainActor
final class TabGeometryTests: XCTestCase {
    private let widths: [CGFloat] = [320, 375, 393, 402, 430, 700]
    private let categories: [UIContentSizeCategory] = [.large, .accessibilityExtraExtraExtraLarge]

    func testInicioColumnAndShortcutsFitBothConstructionPaths() async throws {
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments)
            let streak = try makeStreak()
            for storyboard in [true, false] {
                for width in widths {
                    for category in categories {
                        let home = makeHome(container.viewContext, streak: streak, storyboard: storyboard)
                        home.traitOverrides.preferredContentSizeCategory = category
                        try withWindow(root: home, width: width) { _ in
                            let column = try view("Inicio.Contenido", in: home.view)
                            let scroll = try XCTUnwrap(column.superview as? UIScrollView)
                            assertColumn(column, in: home.view, width: width)
                            XCTAssertEqual(scroll.contentSize.width, width, accuracy: 1)
                            let card = try view(hasDocuments ? "Inicio.Continuar" : "Inicio.PrimeraLectura", in: column)
                            XCTAssertFalse(card.isHidden)
                            XCTAssertEqual(card.frame.width, column.bounds.width, accuracy: 1)
                            XCTAssertFalse(try view("Inicio.Título", in: column).hasAmbiguousLayout)
                            let intro = try XCTUnwrap(view("Inicio.Descripción", in: column) as? UILabel)
                            XCTAssertEqual(intro.text, hasDocuments ? "Continúa donde lo dejaste." : "Tu espacio para entender más.")
                            let importButton = try view("Inicio.Importar", in: column)
                            let library = try view("Inicio.Biblioteca", in: column)
                            let review = try view("Inicio.Repaso", in: column)
                            let large = category.isAccessibilityCategory
                            let importFrame = importButton.convert(importButton.bounds, to: column)
                            let libraryFrame = library.convert(library.bounds, to: column)
                            let reviewFrame = review.convert(review.bounds, to: column)
                            XCTAssertGreaterThanOrEqual(reviewFrame.height, 44)
                            XCTAssertGreaterThanOrEqual(reviewFrame.minY + 1, libraryFrame.maxY)
                            if large {
                                XCTAssertGreaterThanOrEqual(libraryFrame.minY + 1, importFrame.maxY)
                                XCTAssertEqual(importFrame.width, column.bounds.width, accuracy: 1)
                            } else {
                                XCTAssertGreaterThanOrEqual(libraryFrame.minX + 1, importFrame.maxX)
                                XCTAssertEqual(libraryFrame.minY, importFrame.minY, accuracy: 1)
                                XCTAssertEqual(reviewFrame.maxY, importFrame.maxY, accuracy: 1)
                            }
                            let heatmap = try XCTUnwrap(view("Inicio.Calendario", in: column) as? UIStackView)
                            XCTAssertEqual(heatmap.arrangedSubviews.count, 13)
                            XCTAssertLessThanOrEqual(heatmap.convert(heatmap.bounds, to: column).maxX, column.bounds.maxX + 1)
                        }
                    }
                }
            }
        }
    }

    func testBibliotecaHeaderEmptyStateAndRowsFitTheViewport() async throws {
        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments)
            for storyboard in [true, false] {
                for width in widths {
                    for category in categories {
                        let library = makeLibrary(container.viewContext, storyboard: storyboard)
                        library.traitOverrides.preferredContentSizeCategory = category
                        try withWindow(root: library, width: width) { _ in
                            let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                            let heading = try view("Biblioteca.Título", in: table)
                            assertColumn(heading, in: library.view, width: width)
                            XCTAssertGreaterThanOrEqual(try view("Biblioteca.Importar", in: table).bounds.height, 44)
                            let empty = try view("Biblioteca.Vacía", in: table)
                            XCTAssertEqual(empty.isHidden, hasDocuments)
                            XCTAssertEqual(table.numberOfRows(inSection: 0), hasDocuments ? 5 : 0)
                            XCTAssertLessThanOrEqual(table.contentSize.width, width + 1)
                            if hasDocuments {
                                let cell = try XCTUnwrap(table.visibleCells.first)
                                let card = try view("Biblioteca.Tarjeta", in: cell)
                                assertColumn(card, in: library.view, width: width)
                            } else {
                                assertColumn(empty, in: library.view, width: width)
                                XCTAssertGreaterThanOrEqual(try view("Biblioteca.PrimeraImportación", in: empty).bounds.height, 44)
                            }
                        }
                    }
                }
            }
        }
    }

    func testBundledTypographyLoadsAllFourFaces() {
        for (weight, face) in [
            (UIFont.Weight.regular, "Regular"), (.medium, "Medium"), (.semibold, "SemiBold"), (.bold, "Bold"),
        ] {
            let font = MargenTheme.TabContent.unscaledFont(16, weight: weight)
            XCTAssertEqual(font.fontName, "PlusJakartaSans-\(face)")
        }
    }

    func testBibliotecaOmitsProgressWhenTheImportTotalIsUnknown() async throws {
        for (state, expected) in [
            (ImportState.partial, "EPUB · Importación incompleta"), (.importing, "EPUB · Importando"),
        ] {
            let container = try await store(populated: true)
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "title == %@", "Mapa de lecturas")
            let document = try XCTUnwrap(try container.viewContext.fetch(request).first)
            document.importStateRaw = state.rawValue
            document.importCursor = 0
            document.importTotal = 0
            try container.viewContext.save()

            let library = makeLibrary(container.viewContext, storyboard: true)
            try withWindow(root: library, width: 393) { window in
                let table = try XCTUnwrap(view("Biblioteca.Lista", in: library.view) as? UITableView)
                let indexPath = IndexPath(row: 3, section: 0)
                table.scrollToRow(at: indexPath, at: .middle, animated: false)
                window.layoutIfNeeded()
                let cell = try XCTUnwrap(table.cellForRow(at: indexPath))
                let metadata = try XCTUnwrap(view("Biblioteca.Metadatos", in: cell) as? UILabel)
                XCTAssertEqual(metadata.text, expected)
            }
        }
    }

    func testNativeTabsKeepTheirCapsuleInsideTheSafeAreaAndHideWithTheReader() async throws {
        let container = try await store(populated: true)
        let home = makeHome(container.viewContext, streak: try makeStreak(), storyboard: true)
        let library = makeLibrary(container.viewContext, storyboard: true)
        let tabs = makeTabs(home: home, library: library)
        tabs.traitOverrides.verticalSizeClass = .regular

        try withWindow(root: tabs, width: 393) { window in
            let bar = tabs.tabBar
            let capsule = try view("Margen.TabCapsule", in: bar)
            let selection = try view("Margen.TabSelection", in: capsule)
            XCTAssertFalse(capsule.isUserInteractionEnabled)
            XCTAssertTrue(capsule.accessibilityElementsHidden)
            XCTAssertEqual(bar.items?.compactMap(\.title), AppTab.allCases.map(\.title))
            XCTAssertGreaterThanOrEqual(bar.bounds.height - bar.safeAreaInsets.bottom, 44)
            XCTAssertGreaterThanOrEqual((bar.bounds.width - bar.safeAreaInsets.left - bar.safeAreaInsets.right) / 3, 44)
            assertCapsuleFits(capsule, selection: selection, in: bar)

            let firstPosition = selection.frame.midX
            tabs.selectedIndex = AppTab.biblioteca.index
            window.layoutIfNeeded()
            XCTAssertEqual(bar.selectedItem?.title, AppTab.biblioteca.title)
            XCTAssertGreaterThan(selection.frame.midX, firstPosition)
            let middlePosition = selection.frame.midX
            tabs.selectedIndex = AppTab.repaso.index
            window.layoutIfNeeded()
            XCTAssertEqual(bar.selectedItem?.title, AppTab.repaso.title)
            XCTAssertGreaterThan(selection.frame.midX, middlePosition)

            tabs.selectedIndex = AppTab.biblioteca.index
            let navigation = try XCTUnwrap(tabs.selectedViewController as? UINavigationController)
            let readerPlaceholder = UIViewController()
            readerPlaceholder.hidesBottomBarWhenPushed = true
            navigation.pushViewController(readerPlaceholder, animated: false)
            window.layoutIfNeeded()
            XCTAssertTrue(visibleFrame(of: capsule, in: window).isEmpty)

            navigation.popViewController(animated: false)
            window.frame.size = CGSize(width: 852, height: 393)
            tabs.traitOverrides.verticalSizeClass = .compact
            tabs.view.setNeedsLayout()
            window.layoutIfNeeded()
            tabs.view.layoutIfNeeded()
            XCTAssertEqual(bar.selectedItem?.title, AppTab.biblioteca.title)
            assertCapsuleFits(capsule, selection: selection, in: bar)
            let table = try view("Biblioteca.Lista", in: library.view)
            let contentBottom = table.convert(table.bounds, to: window).maxY
            let capsuleTop = capsule.convert(capsule.bounds, to: window).minY
            XCTAssertLessThanOrEqual(contentBottom, capsuleTop + 1)
        }
    }

    private func visibleFrame(of view: UIView, in window: UIWindow) -> CGRect {
        var frame = view.convert(view.bounds, to: window).intersection(window.bounds)
        var current: UIView? = view
        while let ancestor = current {
            if ancestor.isHidden || ancestor.alpha == 0 { return .null }
            if ancestor.clipsToBounds {
                frame = frame.intersection(ancestor.convert(ancestor.bounds, to: window))
            }
            current = ancestor.superview
        }
        return frame
    }

    private func assertCapsuleFits(_ capsule: UIView, selection: UIView, in bar: UITabBar, file: StaticString = #filePath, line: UInt = #line) {
        let safe = bar.safeAreaInsets
        XCTAssertFalse(capsule.isHidden, file: file, line: line)
        XCTAssertFalse(selection.isHidden, file: file, line: line)
        XCTAssertEqual(capsule.frame.minX, safe.left + 20, accuracy: 1, file: file, line: line)
        XCTAssertEqual(capsule.frame.maxX, bar.bounds.maxX - safe.right - 20, accuracy: 1, file: file, line: line)
        XCTAssertLessThanOrEqual(capsule.frame.maxY, bar.bounds.maxY - safe.bottom + 1, file: file, line: line)
        XCTAssertEqual(selection.frame.midY, capsule.bounds.midY, accuracy: 0.5, file: file, line: line)
        XCTAssertTrue(capsule.bounds.contains(selection.frame), file: file, line: line)
    }

    func testCaptureVisualHandoff() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("Simulator has no connected scene for a visual capture.")
        }
        let previous = scene.windows.first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previous?.makeKey()
        }

        for hasDocuments in [false, true] {
            let container = try await store(populated: hasDocuments, compactTitles: true)
            let home = makeHome(container.viewContext, streak: try makeStreak(), storyboard: true)
            let library = makeLibrary(container.viewContext, storyboard: true)
            let tabs = makeTabs(home: home, library: library)
            window.rootViewController = tabs
            window.makeKeyAndVisible()

            for (style, appearance) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                window.overrideUserInterfaceStyle = style
                for (index, screen) in ["inicio", "biblioteca"].enumerated() {
                    tabs.selectedIndex = index
                    let state = hasDocuments ? "documentos" : "vacio"
                    try await capture("MargenVisual-\(screen)-\(appearance)-\(state)", window: window)

                    if hasDocuments && index == AppTab.inicio.index && style == .light {
                        let column = try view("Inicio.Contenido", in: home.view)
                        let scroll = try XCTUnwrap(column.superview as? UIScrollView)
                        let insets = scroll.adjustedContentInset
                        let bottom = max(-insets.top, scroll.contentSize.height - scroll.bounds.height + insets.bottom)
                        scroll.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
                        let streak = try view("Inicio.Racha", in: home.view)
                        let cardFrame = streak.convert(streak.bounds, to: scroll)
                        XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(cardFrame))
                        let capsule = try view("Margen.TabCapsule", in: tabs.tabBar)
                        let capsuleTop = capsule.convert(capsule.bounds, to: window).minY
                        let streakBottom = streak.convert(streak.bounds, to: window).maxY
                        XCTAssertGreaterThanOrEqual(capsuleTop - streakBottom, 39)
                        try await capture("MargenVisual-inicio-claro-racha", window: window)
                        scroll.setContentOffset(CGPoint(x: 0, y: -insets.top), animated: false)
                    }
                }
            }
        }
    }

    private func makeTabs(
        home: UIViewController, library: UIViewController, repaso: UIViewController? = nil
    ) -> MargenTabBarController {
        let thirdTab = repaso ?? UIViewController()
        if repaso == nil { thirdTab.view.backgroundColor = .systemBackground }
        let tabs = MargenTabBarController()
        tabs.viewControllers = [home, library, thirdTab].enumerated().map { index, root in
            let navigation = UINavigationController(rootViewController: root)
            let tab = AppTab.allCases[index]
            navigation.setNavigationBarHidden(tab != .repaso || repaso == nil, animated: false)
            navigation.tabBarItem = tab.makeTabBarItem()
            return navigation
        }
        return tabs
    }

    private func capture(_ name: String, window: UIWindow) async throws {
        window.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 250_000_000)
        var complete = false
        let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
            complete = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard complete, let png = image.pngData() else {
            throw XCTSkip("Simulator could not capture the mounted UIKit window.")
        }
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func makeHome(
        _ context: NSManagedObjectContext, streak: ReadingStreak, storyboard: Bool,
        onOpenAccount: (() -> Void)? = nil
    ) -> HomeViewController {
        if storyboard {
            return UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(identifier: "HomeViewController") { coder in
                HomeViewController(coder: coder, context: context, importer: ImportCoordinator(), streak: streak,
                                   onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {},
                                   onOpenAccount: onOpenAccount)
            }
        }
        return HomeViewController(context: context, importer: ImportCoordinator(), streak: streak,
                                  onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {},
                                  onOpenAccount: onOpenAccount)
    }

    private func makeLibrary(_ context: NSManagedObjectContext, storyboard: Bool) -> LibraryViewController {
        let client = ReaderAPI(configuredURL: nil, token: nil)
        if storyboard {
            return UIStoryboard(name: "Biblioteca", bundle: nil).instantiateViewController(identifier: "LibraryViewController") { coder in
                LibraryViewController(coder: coder, context: context, importer: ImportCoordinator(), client: client, onOpenReader: { _ in })
            }
        }
        return LibraryViewController(context: context, importer: ImportCoordinator(), client: client, onOpenReader: { _ in })
    }

    private func withWindow(
        root: UIViewController, width: CGFloat, _ body: (UIWindow) throws -> Void
    ) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        window.rootViewController = root
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        for _ in 0..<3 {
            window.setNeedsLayout()
            window.layoutIfNeeded()
            root.view.setNeedsLayout()
            root.view.layoutIfNeeded()
        }
        try body(window)
    }

    private func view(_ id: String, in root: UIView) throws -> UIView {
        func find(_ node: UIView) -> UIView? {
            if node.accessibilityIdentifier == id { return node }
            for child in node.subviews {
                if let match = find(child) { return match }
            }
            return nil
        }
        return try XCTUnwrap(find(root), "Missing \(id)")
    }

    private func assertColumn(_ view: UIView, in root: UIView, width: CGFloat) {
        let frame = view.convert(view.bounds, to: root)
        let expected = min(600, width - 40)
        XCTAssertEqual(frame.width, expected, accuracy: 1)
        XCTAssertEqual(frame.midX, width / 2, accuracy: 1)
        XCTAssertFalse(view.hasAmbiguousLayout)
    }

    private func makeStreak() throws -> ReadingStreak {
        let suite = "MargenVisual-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let calendar = Calendar(identifier: .gregorian)
        let today = Date()
        let streak = ReadingStreak(defaults: defaults, calendar: calendar, now: { today })
        for offset in [-24, -19, -10, -5, -1, 0] {
            if let day = calendar.date(byAdding: .day, value: offset, to: today) {
                streak.recordOpen(on: day)
            }
        }
        return streak
    }

    private func store(populated: Bool, compactTitles: Bool = false) async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        guard populated else { return container }

        let context = container.viewContext
        let examples: [(String, ReadingFormat, ImportState)] = [
            (compactTitles ? "Islas de calor en Lima" : "Un documento con un título largo para comprobar cómo fluye el texto con accesibilidad", .epub, .ready),
            ("Cuaderno de campo", .pdf, .ready),
            ("Apuntes sobre el agua", .txt, .ready),
            ("Mapa de lecturas", .epub, .partial),
            ("Crónicas de la costa", .epub, .ready),
        ]
        for (index, example) in examples.enumerated() {
            let (title, format, state) = example
            let document = ReadingDocument(context: context)
            document.id = UUID()
            document.title = title
            document.importedAt = Date(timeIntervalSince1970: Double(100 - index))
            document.originalText = "Texto de prueba."
            document.formatRaw = format.rawValue
            document.importStateRaw = state.rawValue
            if index == 0 {
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = UUID()
                paragraph.position = 0
                paragraph.sectionIndex = 0
                paragraph.orderInSection = 0
                paragraph.sectionTitle = "Introducción"
                paragraph.kindRaw = ParagraphKind.body.rawValue
                paragraph.text = document.originalText
                paragraph.document = document
                document.paragraphCount = 1
                document.lastOpenedAt = document.importedAt
                document.lastParagraphID = paragraph.id
            }
        }
        try context.save()
        return container
    }

    // MARK: - Integrated offline evidence

    /// Mounts the production UIKit screens with the distributed books, an
    /// isolated library, and no configured network services.
    func testCaptureIntegratedOfflineSections() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("Simulator has no connected scene for a visual capture.")
        }
        let previousWindow = scene.windows.first(where: \.isKeyWindow)
        let previousContext = AppServices.context
        let modeKey = "readerDisplayMode"
        let previousMode = UserDefaults.standard.object(forKey: modeKey)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousWindow?.makeKey()
            AppServices.context = previousContext
            UserDefaults.standard.set(previousMode, forKey: modeKey)
        }

        let suite = "MargenOffline-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let container = try await store(populated: false)
        let context = container.viewContext
        context.automaticallyMergesChangesFromParent = true
        let seeds = DefaultLibrary.seeds.map { seed in
            DefaultLibrarySeed(documentID: UUID(), resourceName: seed.resourceName,
                               pathExtension: seed.pathExtension, expectedTitle: seed.expectedTitle)
        }
        defer {
            for seed in seeds {
                DocumentStorage.deleteSource(relativePath: "\(seed.documentID.uuidString).\(seed.pathExtension)")
                DocumentStorage.deleteImages(documentID: seed.documentID)
            }
        }

        let importer = DefaultLibraryImporter(importer: ImportCoordinator(), defaults: defaults)
        await importer.importPendingSeeds(context: context, seeds: seeds)
        let books = try context.fetch(NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument"))
        XCTAssertEqual(books.count, 3)
        XCTAssertEqual(Set(books.map(\.id)), Set(seeds.map(\.documentID)))
        XCTAssertEqual(Set(books.map { $0.format.rawValue }), ["epub", "pdf", "txt"])
        XCTAssertTrue(books.allSatisfy { $0.importState == .ready })
        let epub = try XCTUnwrap(books.first { $0.format == .epub })
        let pdf = try XCTUnwrap(books.first { $0.format == .pdf })
        let pdfURL = try XCTUnwrap(pdf.storedSourceURL)

        let opening = UIViewController()
        opening.view = LaunchOverlayView(frame: .zero)
        window.rootViewController = opening
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        try await capture("MargenOffline-apertura-componente", window: window)

        let auth = SupabaseAuthController(configuration: nil)
        let analytics = AnalyticsService(
            auth: auth,
            consent: AnalyticsConsentStore(defaults: defaults),
            outbox: AnalyticsOutbox(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite)),
            defaults: defaults
        )
        let account = AccountViewController(auth: auth, analytics: analytics)
        let accountNavigation = UINavigationController(rootViewController: account)
        accountNavigation.modalPresentationStyle = .pageSheet
        var openedAccount = false
        let home = makeHome(context, streak: ReadingStreak(defaults: defaults), storyboard: true) {
            openedAccount = true
            window.rootViewController?.present(accountNavigation, animated: false)
        }
        let library = makeLibrary(context, storyboard: true)
        let repaso = RepasoHomeViewController(context: context, onOpenLibrary: {}, onOpenRepaso: { _ in },
                                              onOpenReader: { _, _ in })
        let tabs = makeTabs(home: home, library: library, repaso: repaso)
        window.rootViewController = tabs
        try await capture("MargenOffline-inicio-biblioteca-predeterminada", window: window)
        let accountButton = try XCTUnwrap(try view("Inicio.Cuenta", in: home.view) as? UIButton)
        XCTAssertGreaterThanOrEqual(accountButton.bounds.width, 44)
        XCTAssertGreaterThanOrEqual(accountButton.bounds.height, 44)
        accountButton.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(openedAccount)
        try await capture("MargenOffline-cuenta-sin-configurar", window: window)
        accountNavigation.dismiss(animated: false)
        tabs.selectedIndex = AppTab.biblioteca.index
        try await capture("MargenOffline-biblioteca-epub-pdf-txt", window: window)
        tabs.selectedIndex = AppTab.repaso.index
        try await capture("MargenOffline-repaso-sin-sesion", window: window)

        let client = ReaderAPI(configuredURL: nil, token: nil)
        let excerpt = try XCTUnwrap(epub.orderedParagraphs.first { $0.kind == .body && $0.text.count >= 64 })
        AppServices.context = context
        UserDefaults.standard.set("scroll", forKey: modeKey)
        let reader = ReaderViewController(documentID: epub.id, initialParagraphID: excerpt.id, client: client)
        window.rootViewController = UINavigationController(rootViewController: reader)
        try await capture("MargenOffline-lector-scroll", window: window)
        let modeButton = try XCTUnwrap(reader.navigationItem.rightBarButtonItems?.first)
        XCTAssertEqual(modeButton.accessibilityLabel, "Cambiar a lectura paginada")
        try XCTUnwrap(modeButton.target).perform(try XCTUnwrap(modeButton.action), with: nil)
        XCTAssertEqual(reader.navigationItem.rightBarButtonItems?.first?.accessibilityLabel, "Cambiar a lectura con scroll")
        try await capture("MargenOffline-lector-paginas", window: window)

        try await captureReaderTools(in: window, book: epub, excerpt: excerpt, client: client, context: context)
        window.rootViewController = UINavigationController(rootViewController: PDFPageImageViewController(url: pdfURL, pageIndex: 0))
        try await capture("MargenOffline-pdf-original", window: window)
        try await captureOCR(in: window, context: context)
    }

    private func captureReaderTools(
        in window: UIWindow, book: ReadingDocument, excerpt: ReadingParagraph, client: ReaderAPI,
        context: NSManagedObjectContext
    ) async throws {
        let store = AnnotationsStore()
        store.start(context: context, documentID: book.id)
        let section = Int(excerpt.sectionIndex)
        let bookmark = try XCTUnwrap(store.addBookmark(document: book, sectionIndex: section,
                                                       sectionTitle: excerpt.sectionTitle, paragraphID: excerpt.id,
                                                       blockIndex: 0, label: nil))
        let quote = excerpt.text.prefix(32)
        let nextQuote = excerpt.text.dropFirst(32).prefix(32)
        let mark = try XCTUnwrap(store.addAnnotation(document: book, paragraphID: excerpt.id, sectionIndex: section,
                                                     paragraphText: excerpt.text, range: NSRange(location: 0, length: quote.utf16.count),
                                                     note: nil))
        let note = try XCTUnwrap(store.addAnnotation(document: book, paragraphID: excerpt.id, sectionIndex: section,
                                                     paragraphText: excerpt.text,
                                                     range: NSRange(location: quote.utf16.count, length: nextQuote.utf16.count),
                                                     note: "Nota de prueba para la captura."))
        let annotatedReader = ReaderViewController(documentID: book.id, initialParagraphID: excerpt.id, client: client)
        window.rootViewController = UINavigationController(rootViewController: annotatedReader)
        try await capture("MargenOffline-resaltado-en-lector-fixture", window: window)
        let contents = ReaderContentsViewController(
            sections: book.sections, currentIndex: section,
            bookmarks: [.init(paragraphID: bookmark.paragraphID, blockIndex: Int(bookmark.blockIndex),
                              title: bookmark.sectionTitle ?? "Marcador", detail: String(quote))],
            annotations: [mark, note].map {
                .init(annotation: $0, title: $0.noteText ?? "Resaltado", detail: $0.quotedText)
            }
        )
        window.rootViewController = UINavigationController(rootViewController: contents)
        try await capture("MargenOffline-indice", window: window)
        let segments = try XCTUnwrap(contents.view.subviews.compactMap { $0 as? UISegmentedControl }.first)
        for (index, name) in [(1, "marcadores"), (2, "resaltados-y-notas")] {
            segments.selectedSegmentIndex = index
            segments.sendActions(for: .valueChanged)
            try await capture("MargenOffline-\(name)-fixture", window: window)
        }

        let settings = ReaderSettingsViewController(settings: ReaderSettings())
        window.rootViewController = UINavigationController(rootViewController: settings)
        try await capture("MargenOffline-personalizacion", window: window)
        let settingsTable = try XCTUnwrap(settings.view.subviews.compactMap { $0 as? UITableView }.first)
        settingsTable.scrollToRow(at: IndexPath(row: 0, section: 1), at: .top, animated: false)
        try await capture("MargenOffline-temas-y-movimiento", window: window)

        let screens: [(String, UIViewController)] = [
            ("busqueda", BookSearchViewController(documentID: book.id, context: context, initialQuery: "Quijote")),
            ("audio-sin-descarga", BookAudioSheetViewController(documentID: book.id, context: context,
                                                                client: client, preparation: BookAudioPreparation())),
            ("ayuda-fragmento-sin-enviar", ParagraphHelpViewController(paragraph: excerpt.text, client: client)),
        ]
        for (name, screen) in screens {
            window.rootViewController = UINavigationController(rootViewController: screen)
            try await capture("MargenOffline-\(name)", window: window)
        }
    }

    private func captureOCR(in window: UIWindow, context: NSManagedObjectContext) async throws {
        // The bundled PDF has extractable text. Import a test-only page with
        // pixels in place of embedded text to reach the real OCR entry state.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let size = CGSize(width: 500, height: 200)
        let image = UIGraphicsImageRenderer(size: size).image { drawing in
            UIColor.white.setFill()
            drawing.fill(CGRect(origin: .zero, size: size))
            ("Página escaneada de prueba" as NSString).draw(at: CGPoint(x: 18, y: 50), withAttributes: [
                .font: UIFont.systemFont(ofSize: 26), .foregroundColor: UIColor.black,
            ])
        }
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).writePDF(to: url) { drawing in
            drawing.beginPage()
            image.draw(at: .zero)
        }
        let id = try await ImportEngine.importDocument(from: url, format: .pdf, into: context, progress: { _ in })
        defer { DocumentStorage.deleteSource(relativePath: "\(id.uuidString).pdf") }
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        let scanned = try XCTUnwrap(context.fetch(request).first)
        XCTAssertEqual(scanned.missingPages, [0])
        let source = try XCTUnwrap(scanned.storedSourceURL)
        let ocr = ScannedPagesViewController(documentID: id, pdfURL: source, pages: scanned.missingPages, context: context)
        window.rootViewController = UINavigationController(rootViewController: ocr)
        try await capture("MargenOffline-ocr-antes-de-reconocer-fixture", window: window)
    }
}
