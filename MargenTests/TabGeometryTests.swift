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
            let thirdTab = UIViewController()
            thirdTab.view.backgroundColor = .systemBackground
            let tabs = MargenTabBarController()
            tabs.viewControllers = [home, library, thirdTab].enumerated().map { index, root in
                let navigation = UINavigationController(rootViewController: root)
                navigation.setNavigationBarHidden(true, animated: false)
                let tab = AppTab.allCases[index]
                navigation.tabBarItem = UITabBarItem(title: tab.title, image: UIImage(systemName: tab.systemImage), tag: index)
                return navigation
            }
            window.rootViewController = tabs
            window.makeKeyAndVisible()

            for (style, appearance) in [(UIUserInterfaceStyle.light, "claro"), (.dark, "oscuro")] {
                window.overrideUserInterfaceStyle = style
                for (index, screen) in ["inicio", "biblioteca"].enumerated() {
                    tabs.selectedIndex = index
                    window.layoutIfNeeded()
                    try await Task.sleep(nanoseconds: 180_000_000)
                    var complete = false
                    let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                        complete = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                    }
                    guard complete, let png = image.pngData() else {
                        throw XCTSkip("Simulator could not capture the mounted UIKit window.")
                    }
                    let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
                    let state = hasDocuments ? "documentos" : "vacio"
                    attachment.name = "MargenVisual-\(screen)-\(appearance)-\(state)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
            }
        }
    }

    private func makeHome(
        _ context: NSManagedObjectContext, streak: ReadingStreak, storyboard: Bool
    ) -> HomeViewController {
        if storyboard {
            return UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(identifier: "HomeViewController") { coder in
                HomeViewController(coder: coder, context: context, importer: ImportCoordinator(), streak: streak,
                                   onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {})
            }
        }
        return HomeViewController(context: context, importer: ImportCoordinator(), streak: streak,
                                  onOpenLibrary: {}, onOpenReader: { _ in }, onOpenRepaso: {})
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
}
