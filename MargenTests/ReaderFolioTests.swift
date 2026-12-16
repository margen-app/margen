import CoreData
import UIKit
import XCTest
@testable import Margen

@MainActor
final class ReaderFolioTests: XCTestCase {
    private let widths: [CGFloat] = [320, 375, 393, 402, 430]
    private let categories: [UIContentSizeCategory] = [.large, .accessibilityExtraExtraExtraLarge]

    func testCompactFolioSeparatesItsControlsFromThePageAndOpensExplicitly() throws {
        for width in widths {
            for category in categories {
                let root = UIViewController()
                root.traitOverrides.preferredContentSizeCategory = category
                let surface = UIView()
                let bar = ReaderBottomBarView()
                var expanded = false
                var state = ReaderBottomBarState.hidden
                state.pageNumber = "Pág. 2 del tramo"
                state.player = playback()
                state.folio = .init(title: "Un título largo que identifica toda la lectura", onExpand: { expanded = true })
                bar.configure(state: state)
                root.view.addSubview(surface)
                root.view.addSubview(bar)
                surface.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    surface.topAnchor.constraint(equalTo: root.view.safeAreaLayoutGuide.topAnchor),
                    surface.leadingAnchor.constraint(equalTo: root.view.leadingAnchor),
                    surface.trailingAnchor.constraint(equalTo: root.view.trailingAnchor),
                    surface.bottomAnchor.constraint(equalTo: bar.topAnchor),
                    bar.leadingAnchor.constraint(equalTo: root.view.leadingAnchor),
                    bar.trailingAnchor.constraint(equalTo: root.view.trailingAnchor),
                    bar.bottomAnchor.constraint(equalTo: root.view.safeAreaLayoutGuide.bottomAnchor),
                ])
                try withWindow(root, width: width) {
                    let open = try XCTUnwrap(element("reader.folio.expand", in: bar) as? UIButton)
                    let status = try XCTUnwrap(element("reader.audio.status", in: bar) as? UILabel)
                    XCTAssertEqual(status.text, "Narrando desde aquí")
                    XCTAssertEqual(surface.frame.maxY, bar.frame.minY, accuracy: 1)
                    let controlNames = ["Pausar", "Detener", "Abrir reproductor"]
                    let controls = descendants(of: bar).compactMap { $0 as? UIButton }
                        .filter { controlNames.contains($0.accessibilityLabel ?? "") }
                    XCTAssertEqual(controls.count, 3)
                    for control in controls {
                        XCTAssertGreaterThanOrEqual(control.bounds.width, 44)
                        XCTAssertGreaterThanOrEqual(control.bounds.height, 44)
                        XCTAssertTrue(bar.bounds.insetBy(dx: -1, dy: -1).contains(control.convert(control.bounds, to: bar)))
                    }
                    open.sendActions(for: .primaryActionTriggered)
                    XCTAssertTrue(expanded)
                }
            }
        }
    }

    func testCompactFolioExpansionHasATemplateGlyphInBothAppearances() throws {
        for appearance in [UIUserInterfaceStyle.light, .dark] {
            let root = UIViewController()
            root.overrideUserInterfaceStyle = appearance
            let bar = ReaderBottomBarView()
            root.view.addSubview(bar)
            NSLayoutConstraint.activate([
                bar.leadingAnchor.constraint(equalTo: root.view.leadingAnchor),
                bar.trailingAnchor.constraint(equalTo: root.view.trailingAnchor),
                bar.bottomAnchor.constraint(equalTo: root.view.safeAreaLayoutGuide.bottomAnchor),
            ])
            var state = ReaderBottomBarState.hidden
            state.player = playback()
            state.folio = .init(title: "Lectura de prueba", onExpand: {})
            bar.configure(state: state)

            try withWindow(root, width: 393) {
                let open = try XCTUnwrap(element("reader.folio.expand", in: bar) as? UIButton)
                let image = try XCTUnwrap(open.image(for: .normal))
                XCTAssertTrue(open.isEnabled)
                XCTAssertFalse(open.isHidden)
                XCTAssertEqual(open.accessibilityLabel, "Abrir reproductor")
                XCTAssertEqual(open.bounds.size, CGSize(width: 44, height: 44))
                XCTAssertTrue(image.isSymbolImage)
                XCTAssertEqual(image.renderingMode, .alwaysTemplate)
                XCTAssertGreaterThan(image.size.width, 0)
                XCTAssertGreaterThan(image.size.height, 0)
                let expectedTint = MargenTheme.Companion.text.resolvedColor(with: open.traitCollection)
                XCTAssertEqual(open.tintColor.resolvedColor(with: open.traitCollection), expectedTint)
            }
        }
    }

    func testExpandedFolioWrapsTheRealTitleKeepsFollowAndPreservesTheSavedPosition() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let document = ReadingDocument(context: container.viewContext)
        document.id = UUID()
        document.title = "El ingenioso hidalgo don Quijote de la Mancha"
        document.originalText = "Texto de prueba."
        document.importedAt = .now
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        let savedPosition = UUID()
        document.lastParagraphID = savedPosition

        for width in widths {
            for category in categories {
                for theme in [UIUserInterfaceStyle.light, .dark] {
                    var follows = false
                    var closed = false
                    let folio = ReaderFolioViewController.fromStoryboard(document: document) { follows = $0 }
                    folio.onClose = { closed = true }
                    folio.traitOverrides.preferredContentSizeCategory = category
                    let root = UINavigationController(rootViewController: folio)
                    root.overrideUserInterfaceStyle = theme
                    var state = ReaderBottomBarState.hidden
                    state.player = playback()
                    folio.configure(state: state, section: "Capítulo I", followsNarration: false)
                    try withWindow(root, width: width) {
                        let title = try XCTUnwrap(element("reader.folio.title", in: folio.view) as? UILabel)
                        let source = try XCTUnwrap(element("reader.folio.source", in: folio.view) as? UILabel)
                        let scroll = try XCTUnwrap(element("reader.folio.scroll", in: folio.view) as? UIScrollView)
                        XCTAssertEqual(title.text, document.title)
                        XCTAssertEqual(title.numberOfLines, 0)
                        XCTAssertEqual(source.text, "Capítulo I · Voz del iPhone")
                        XCTAssertGreaterThanOrEqual(title.convert(title.bounds, to: folio.view).minY + 1, folio.view.safeAreaInsets.top)
                        let needed = title.sizeThatFits(CGSize(width: title.bounds.width, height: .greatestFiniteMagnitude))
                        XCTAssertGreaterThanOrEqual(title.bounds.height + 1, needed.height)
                        XCTAssertEqual(scroll.contentSize.width, scroll.bounds.width, accuracy: 1)
                        let toggle = try XCTUnwrap(element("reader.folio.follow", in: folio.view) as? UISwitch)
                        toggle.isOn = true
                        toggle.sendActions(for: .valueChanged)
                        XCTAssertTrue(follows)
                        let returnButton = try XCTUnwrap(element("reader.folio.return", in: folio.view) as? UIButton)
                        returnButton.sendActions(for: .primaryActionTriggered)
                        XCTAssertTrue(closed)
                        XCTAssertEqual(document.lastParagraphID, savedPosition)
                    }
                }
            }
        }
    }

    private func playback() -> ReaderBottomBarState.PlayerState {
        .init(
            speed: 1, speedOptions: [0.75, 1, 1.25, 1.5], elapsed: 16, remaining: nil,
            isLoading: false, isPlaying: true, isFinished: false, canSkipBack: false, canSkipForward: false,
            onSpeed: { _ in }, onSkipBack: {}, onPlayPause: {}, onSkipForward: {}, onStop: {},
            supportsSeeking: false, sourceLabel: "Voz del iPhone", isNarrating: true
        )
    }

    private func withWindow(_ root: UIViewController, width: CGFloat, _ body: () throws -> Void) rethrows {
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
        try body()
    }

    private func element(_ id: String, in root: UIView) -> UIView? {
        descendants(of: root).first { $0.accessibilityIdentifier == id }
    }

    private func descendants(of root: UIView) -> [UIView] {
        root.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
