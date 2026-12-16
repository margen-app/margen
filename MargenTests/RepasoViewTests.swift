import Combine
import CoreData
import UIKit
import XCTest
@testable import Margen

/// Regressions for the Repaso width recovery and the result→citation→same
/// result loop. The column width is checked against the real viewport at
/// narrow, standard, and wide window sizes, on the tab home and on every
/// scrollable sheet screen (chooser, consent, quiz, results), with long
/// titles, prompts, and options.
@MainActor
final class RepasoViewTests: XCTestCase {
    private var windows: [UIWindow] = []

    override func tearDownWithError() throws {
        for window in windows {
            window.isHidden = true
            window.rootViewController = nil
        }
        windows = []
        try super.tearDownWithError()
    }

    // MARK: - Tab home (pestaña)

    func testRepasoHomeColumnTracksViewportOnNarrowStandardAndWideWidths() async throws {
        let container = try await makeStore()
        let context = container.viewContext

        for (width, name) in [(320.0, "estrecho"), (402.0, "estándar"), (700.0, "ancho")] {
            var openedLibrary = false
            let home = RepasoHomeViewController.instantiate(
                context: context,
                onOpenLibrary: { openedLibrary = true },
                onOpenRepaso: { _ in },
                onOpenReader: { _, _ in }
            )
            let window = try makeWindow(width: width, root: UINavigationController(rootViewController: home))
            await settle(seconds: 0.3)

            let scroll = try XCTUnwrap(
                findView(ofType: UIScrollView.self, in: home.view),
                "The Repaso home has no scroll surface at the \(name) width."
            )
            try assertColumnFitsViewport(
                scroll: scroll,
                inset: MargenTheme.contentMargin,
                name: "portada (\(name))"
            )
            XCTAssertEqual(scroll.contentOffset.x, 0, accuracy: 1, "The home scrolled sideways at \(width)pt.")

            if width == 320 {
                let libraryButton = try XCTUnwrap(allButtons(in: scroll).first)
                libraryButton.sendActions(for: .primaryActionTriggered)
                XCTAssertTrue(openedLibrary, "The empty storyboard's button must open Biblioteca.")
            }

            // With a real document the rows must wrap inside the column and
            // the last action must stay reachable by vertical scroll alone.
            let document = try makeReadDocument(in: context, title: makeLongTitle())
            try document.savePosition(document.orderedParagraphs[4].id)
            try context.save()
            await settle(seconds: 0.5)

            try assertColumnFitsViewport(
                scroll: scroll,
                inset: MargenTheme.contentMargin,
                name: "portada con documento (\(name))"
            )
            let buttons = allButtons(in: scroll)
            XCTAssertGreaterThanOrEqual(buttons.count, 2, "No actions on the home at \(width)pt.")
            scroll.contentOffset = CGPoint(
                x: 0,
                y: max(0, scroll.contentSize.height - scroll.bounds.height)
            )
            window.layoutIfNeeded()
            await settle(seconds: 0.2)
            let lastButton = try XCTUnwrap(buttons.last, "The last action disappeared at \(width)pt.")
            let lastFrame = lastButton.convert(lastButton.bounds, to: home.view)
            XCTAssertTrue(
                lastFrame.intersects(home.view.bounds),
                "The last action is unreachable by vertical scroll at \(width)pt: \(lastFrame)"
            )

            window.isHidden = true
        }
    }

    // MARK: - Sheet screens (hoja del lector) through every phase

    func testRepasoSheetScreensTrackViewportThroughEveryPhase() async throws {
        for (width, name) in [(320.0, "estrecho"), (402.0, "estándar")] {
            let flow = try await driveToResults(width: width, title: makeLongTitle())
            defer { flow.window.isHidden = true }

            // Quiz phase: reach the submit button by vertical scroll only.
            let quizScroll = try XCTUnwrap(
                findScroll(in: flow.repaso),
                "No quiz scroll surface at the \(name) width."
            )
            try assertColumnFitsViewport(scroll: quizScroll, inset: MargenTheme.contentMargin, name: "quiz (\(name))")
            try assertQuizOptionsStayBesideTheirIndicators(in: quizScroll)
            try assertLastActionReachable(scroll: quizScroll, root: flow.repaso.view, name: "quiz (\(name))")
            flow.repaso.traitOverrides.preferredContentSizeCategory = .accessibilityMedium
            await settle(seconds: 0.2)
            XCTAssertEqual(quizScroll.traitCollection.preferredContentSizeCategory, .accessibilityMedium)
            try assertQuizOptionsStayBesideTheirIndicators(in: quizScroll)
            flow.repaso.traitOverrides.preferredContentSizeCategory = .large
            await settle(seconds: 0.2)

            // Results phase keeps the same discipline.
            try submitQuiz(flow)
            await settle(seconds: 0.5)

            let resultsScroll = try XCTUnwrap(findScroll(in: flow.repaso), "No results scroll at \(name).")
            try assertColumnFitsViewport(scroll: resultsScroll, inset: MargenTheme.contentMargin, name: "resultados (\(name))")
            try assertLastActionReachable(scroll: resultsScroll, root: flow.repaso.view, name: "resultados (\(name))")
            XCTAssertTrue(
                allLabels(in: resultsScroll).contains { $0.contains("3 de 3") },
                "The deterministic answers never scored 3 de 3 at \(name)."
            )
        }
    }

    func testRepasoPresentsOneQuestionAndKeepsDraftAnswers() async throws {
        let flow = try await driveToResults(width: 320, title: makeLongTitle(), answerAll: false)
        defer { flow.window.isHidden = true }
        let root = try XCTUnwrap(flow.repaso.view)
        @MainActor func view(_ identifier: String) throws -> UIView {
            try XCTUnwrap(allSubviews(of: root).first { $0.accessibilityIdentifier == identifier })
        }
        let first = try view("Repaso.Pregunta.0")
        let second = try view("Repaso.Pregunta.1")
        XCTAssertFalse(first.isHidden)
        XCTAssertTrue(second.isHidden)
        XCTAssertTrue(second.accessibilityElementsHidden)

        let answer = try XCTUnwrap(view("Repaso.Pregunta.0.Opción.0") as? UIButton)
        answer.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 0.2)
        let next = try XCTUnwrap(view("Repaso.Siguiente") as? UIButton)
        next.sendActions(for: .primaryActionTriggered)
        XCTAssertTrue(first.isHidden)
        XCTAssertTrue(first.accessibilityElementsHidden)
        XCTAssertFalse(second.isHidden)
        XCTAssertFalse(second.accessibilityElementsHidden)
        let previous = try XCTUnwrap(view("Repaso.Anterior") as? UIButton)
        previous.sendActions(for: .primaryActionTriggered)
        XCTAssertFalse(first.isHidden)
        XCTAssertTrue(answer.accessibilityTraits.contains(.selected))
        XCTAssertFalse(try XCTUnwrap(view("Repaso.Comprobar") as? UIButton).isEnabled)

        flow.repaso.viewDidDisappear(false)
        let drafts = try flow.context.fetch(NSFetchRequest<ReviewSession>(entityName: "ReviewSession"))
        XCTAssertEqual(drafts.count, 1)
        let saved = try XCTUnwrap(drafts.first)
        XCTAssertEqual(saved.answers, [0, nil, nil])
        XCTAssertNil(saved.completedAt)
    }

    func testRepasoChooserAndConsentTrackViewportWithLongTexts() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeReadDocument(in: context, title: makeLongTitle())
        let saved = document.orderedParagraphs[4].id

        let repaso = makeRepaso(
            context: context,
            documentID: document.id,
            client: makeStubbedClient { request in
                Self.reviewFailure(request, statusCode: 500, message: "No disponible")
            },
            currentParagraphID: saved
        )
        repaso.traitOverrides.preferredContentSizeCategory = .large
        let window = try makeWindow(width: 320, root: UINavigationController(rootViewController: repaso))
        await settle(seconds: 0.5)

        // The entry scene owns its chooser directly, without a child controller.
        XCTAssertNotNil(repaso.storyboard)
        let chooseScroll = try XCTUnwrap(findScroll(in: repaso) as? ChooseScreen, "No chooser scroll surface.")
        XCTAssertTrue(chooseScroll.superview === repaso.view)
        XCTAssertTrue(repaso.children.isEmpty)
        try assertColumnFitsViewport(scroll: chooseScroll, inset: 22, name: "elegir")
        try assertLastActionReachable(scroll: chooseScroll, root: repaso.view, name: "elegir")

        // Tap the section row to reach consent.
        let sectionRow = try XCTUnwrap(
            allButtons(in: chooseScroll).first { Self.title(of: $0) == document.title },
            "The section row for the document never appeared."
        )
        sectionRow.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 0.5)

        let consentScroll = try XCTUnwrap(findScroll(in: repaso) as? ConsentScreen, "No consent scroll surface.")
        XCTAssertNil(chooseScroll.superview)
        try assertColumnFitsViewport(scroll: consentScroll, inset: 22, name: "consentimiento")
        try assertLastActionReachable(scroll: consentScroll, root: repaso.view, name: "consentimiento")

        // The switch and the generate action must stay inside the column.
        let toggle = try XCTUnwrap(findView(ofType: UISwitch.self, in: repaso.view), "The consent switch is missing.")
        try assertConsentSwitchFits(toggle, in: consentScroll, stacked: true)
        let generate = try XCTUnwrap(
            allButtons(in: consentScroll).first { Self.title(of: $0) == "Generar 3 preguntas" },
            "The generate action disappeared on the narrow width."
        )
        XCTAssertFalse(toggle.isOn)
        XCTAssertFalse(generate.isEnabled, "Generating review questions must require consent.")
        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)
        await settle(seconds: 0.2)
        XCTAssertTrue(generate.isEnabled, "Consent did not enable the generate action.")

        let widths: [CGFloat] = [320, 375, 390, 393, 402, 430]
        for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            repaso.traitOverrides.preferredContentSizeCategory = category
            for width in widths {
                window.frame.size.width = width
                window.setNeedsLayout()
                window.layoutIfNeeded()
                await settle(seconds: 0.1)
                let name = "consentimiento (\(width), \(category.rawValue))"
                XCTAssertEqual(consentScroll.bounds.width, width, accuracy: 1, name)
                try assertColumnFitsViewport(scroll: consentScroll, inset: 22, name: name)
                try assertConsentSwitchFits(toggle, in: consentScroll, stacked: width < 375 || category.isAccessibilityCategory)
            }
        }

        // Resize the same consent screen to a landscape viewport and back.
        window.frame.size = CGSize(width: 760, height: 393)
        window.setNeedsLayout()
        window.layoutIfNeeded()
        await settle(seconds: 0.2)
        XCTAssertEqual(consentScroll.bounds.width, 760, accuracy: 1)
        try assertConsentSwitchFits(toggle, in: consentScroll, stacked: true)
        try assertLastActionReachable(scroll: consentScroll, root: repaso.view, name: "consentimiento horizontal")
        repaso.traitOverrides.preferredContentSizeCategory = .large
        await settle(seconds: 0.2)
        try assertConsentSwitchFits(toggle, in: consentScroll, stacked: false)
        window.frame.size = CGSize(width: 320, height: 760)
        window.setNeedsLayout()
        window.layoutIfNeeded()
        await settle(seconds: 0.2)
        try assertConsentSwitchFits(toggle, in: consentScroll, stacked: true)
        XCTAssertEqual(consentScroll.bounds.width, 320, accuracy: 1)
        try assertLastActionReachable(scroll: consentScroll, root: repaso.view, name: "consentimiento después del giro")
        XCTAssertTrue(toggle.isOn)
        XCTAssertTrue(generate.isEnabled)

        toggle.setOn(false, animated: false)
        toggle.sendActions(for: .valueChanged)
        await settle(seconds: 0.2)
        XCTAssertFalse(generate.isEnabled, "Revoking consent must disable generation.")
    }

    func testRepasoGenerationFailureLeavesARetryAction() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeReadDocument(in: context, title: "Fallo de red")
        let saved = document.orderedParagraphs[4].id

        let repaso = makeRepaso(
            context: context,
            documentID: document.id,
            client: makeStubbedClient { request in
                Self.reviewFailure(request, statusCode: 502, message: "Inténtalo de nuevo.")
            },
            currentParagraphID: saved
        )
        let window = try makeWindow(width: 320, root: UINavigationController(rootViewController: repaso))
        await settle(seconds: 0.5)

        let chooseScroll = try XCTUnwrap(findScroll(in: repaso))
        let sectionRow = try XCTUnwrap(
            allButtons(in: chooseScroll).first { Self.title(of: $0) == document.title }
        )
        sectionRow.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 0.4)

        let toggle = try XCTUnwrap(findView(ofType: UISwitch.self, in: repaso.view))
        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)
        await settle(seconds: 0.2)
        let consentScroll = try XCTUnwrap(findScroll(in: repaso))
        let generate = try XCTUnwrap(
            allButtons(in: consentScroll).first { Self.title(of: $0) == "Generar 3 preguntas" }
        )
        generate.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 1.0)

        // The failed request returns to the consent screen with a recovery
        // action, without losing the consent the reader already gave.
        let retry = try XCTUnwrap(
            allButtons(in: try XCTUnwrap(findScroll(in: repaso))).first {
                Self.title(of: $0) == "Reintentar generación"
            },
            "The failure never surfaced a retry action."
        )
        XCTAssertTrue(retry.isEnabled, "The retry action stayed disabled after consent.")
    }

    // MARK: - Result → citation → same result

    func testResultCitationRoundTripReopensTheSameResult() async throws {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeReadDocument(in: context, title: "Conversación citada")
        let previousContext = AppServices.context
        let previousMode = UserDefaults.standard.string(forKey: "readerDisplayMode")
        AppServices.context = context
        UserDefaults.standard.removeObject(forKey: "readerDisplayMode")
        defer {
            AppServices.context = previousContext
            UserDefaults.standard.set(previousMode, forKey: "readerDisplayMode")
        }
        let saved = document.orderedParagraphs[4].id
        var citedParagraph: UUID?
        let navigation = UINavigationController()
        let client = makeStubbedClient { request in
            Self.reviewSuccess(request)
        }

        let repaso = makeRepaso(
            context: context,
            documentID: document.id,
            client: client,
            currentParagraphID: saved,
            onOpenCitation: { [weak navigation] paragraphID in
                citedParagraph = paragraphID
                // The reader sheet pushes the citation reader on the same
                // navigation stack, exactly like the reader's Repaso shortcut.
                guard let navigation else { return }
                let reader = ReaderViewController.instantiate(
                    documentID: document.id,
                    initialParagraphID: paragraphID,
                    client: client,
                    showsRepasoShortcut: false
                )
                navigation.pushViewController(reader, animated: true)
            }
        )
        navigation.setViewControllers([repaso], animated: false)
        let window = try makeWindow(width: 402, root: navigation)
        await settle(seconds: 0.5)

        let chooseScroll = try XCTUnwrap(findScroll(in: repaso))
        let sectionRow = try XCTUnwrap(allButtons(in: chooseScroll).first { Self.title(of: $0) == document.title })
        sectionRow.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 0.4)

        let toggle = try XCTUnwrap(findView(ofType: UISwitch.self, in: repaso.view))
        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)
        await settle(seconds: 0.2)
        let consentScroll = try XCTUnwrap(findScroll(in: repaso))
        let generate = try XCTUnwrap(
            allButtons(in: consentScroll).first { Self.title(of: $0) == "Generar 3 preguntas" }
        )
        generate.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 1.0)

        try answerQuiz(in: repaso)
        await settle(seconds: 0.2)
        let flow = RepasoFlow(window: window, repaso: repaso, context: context)
        try submitQuiz(flow)
        await settle(seconds: 0.5)

        let resultsScroll = try XCTUnwrap(findScroll(in: repaso))
        let citationButton = try XCTUnwrap(
            allButtons(in: resultsScroll).first { Self.title(of: $0) == "Ver párrafo" },
            "The result never offered the citation action."
        )
        citationButton.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 1.0)

        let reader = try XCTUnwrap(navigation.topViewController as? ReaderViewController, "The citation never opened the reader.")
        XCTAssertEqual(citedParagraph, document.orderedParagraphs[0].id, "The citation pointed at the wrong paragraph.")
        await settle(seconds: 0.3)
        let table = try XCTUnwrap(findView(ofType: UITableView.self, in: reader.view))
        let visibleTexts = table.visibleCells.flatMap { cell in
            allSubviews(of: cell).compactMap { ($0 as? UITextView)?.text }.filter { !$0.isEmpty }
        }
        XCTAssertTrue(
            visibleTexts.contains { $0.contains("Párrafo número 0") },
            "The cited paragraph never became visible in the reader; got \(visibleTexts.prefix(2))"
        )

        // Back: the same result screen is still there with the same score.
        navigation.popViewController(animated: false)
        await settle(seconds: 0.6)
        XCTAssertEqual(navigation.topViewController, repaso, "Back did not return to Repaso.")
        let restoredScroll = try XCTUnwrap(findScroll(in: repaso))
        XCTAssertTrue(
            allLabels(in: restoredScroll).contains { $0.contains("3 de 3") },
            "Returning from the citation lost the previous result."
        )
        XCTAssertTrue(
            allButtons(in: restoredScroll).contains { Self.title(of: $0) == "Ver párrafo" },
            "Returning from the citation lost the per-question citations."
        )
    }

    // MARK: - Flow plumbing

    private struct RepasoFlow {
        let window: UIWindow
        let repaso: RepasoViewController
        let context: NSManagedObjectContext
    }

    /// Builds a ready document with one readable section and drives chooser →
    /// consent → generation → quiz with deterministic answers.
    private func driveToResults(
        width: Double, title: String, answerAll: Bool = true
    ) async throws -> RepasoFlow {
        let container = try await makeStore()
        let context = container.viewContext
        let document = try makeReadDocument(in: context, title: title)
        let saved = document.orderedParagraphs[4].id

        let repaso = makeRepaso(
            context: context,
            documentID: document.id,
            client: makeStubbedClient { request in
                Self.reviewSuccess(request)
            },
            currentParagraphID: saved
        )
        let window = try makeWindow(width: width, root: UINavigationController(rootViewController: repaso))
        await settle(seconds: 0.5)

        let chooseScroll = try XCTUnwrap(findScroll(in: repaso))
        let sectionRow = try XCTUnwrap(
            allButtons(in: chooseScroll).first { Self.title(of: $0) == document.title },
            "The chooser never listed the section at \(width)pt."
        )
        sectionRow.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 0.4)

        let toggle = try XCTUnwrap(findView(ofType: UISwitch.self, in: repaso.view))
        toggle.setOn(true, animated: false)
        toggle.sendActions(for: .valueChanged)
        await settle(seconds: 0.2)
        let consentScroll = try XCTUnwrap(findScroll(in: repaso))
        let generate = try XCTUnwrap(
            allButtons(in: consentScroll).first { Self.title(of: $0) == "Generar 3 preguntas" }
        )
        generate.sendActions(for: .primaryActionTriggered)
        await settle(seconds: 1.0)

        if answerAll {
            try answerQuiz(in: repaso)
            await settle(seconds: 0.2)
        }
        return RepasoFlow(window: window, repaso: repaso, context: context)
    }

    private func answerQuiz(in repaso: RepasoViewController) throws {
        let quizScroll = try XCTUnwrap(findScroll(in: repaso), "Generation never reached the quiz.")
        let correctOptions = allButtons(in: quizScroll).filter { Self.title(of: $0) == "Primera opción correcta" }
        XCTAssertEqual(correctOptions.count, 3, "The quiz did not render its three questions.")
        for option in correctOptions {
            option.sendActions(for: .primaryActionTriggered)
        }
    }

    private func submitQuiz(_ flow: RepasoFlow) throws {
        let submit = try XCTUnwrap(
            allButtons(in: flow.repaso.view).first { Self.title(of: $0) == "Comprobar respuestas" },
            "The submit action disappeared."
        )
        XCTAssertTrue(submit.isEnabled, "The submit action never enabled with complete answers.")
        submit.sendActions(for: .primaryActionTriggered)
    }

    private func makeRepaso(
        context: NSManagedObjectContext,
        documentID: UUID,
        client: ReaderAPI,
        currentParagraphID: UUID,
        onOpenCitation: @escaping (UUID) -> Void = { _ in }
    ) -> RepasoViewController {
        RepasoViewController.instantiate(
            context: context,
            documentID: documentID,
            client: client,
            currentParagraphID: currentParagraphID,
            initialSessionID: nil,
            showsCloseButton: true,
            onOpenCitation: onOpenCitation
        )
    }

    private func makeWindow(width: Double, root: UIViewController) throws -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 760))
        windows.forEach { $0.isHidden = true }
        window.rootViewController = root
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        windows.append(window)
        return window
    }

    private func makeStore() async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    /// Five ~130-character paragraphs; the first one carries the stub quote.
    @discardableResult
    private func makeReadDocument(in context: NSManagedObjectContext, title: String) throws -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = title
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        for index in 0..<5 {
            let paragraph = ReadingParagraph(context: context)
            paragraph.id = UUID()
            paragraph.position = Int64(index)
            paragraph.sectionIndex = 0
            paragraph.orderInSection = Int64(index)
            paragraph.sectionTitle = title
            paragraph.kindRaw = ParagraphKind.body.rawValue
            paragraph.text = index == 0
                ? "Párrafo número 0. La fotosíntesis convierte la luz en energía química, y este texto repite la idea con palabras distintas para llegar a un tamaño de sección repasable."
                : "Párrafo número \(index) del documento \(title). La lectura avanza por aquí con una oración de relleno lo bastante larga para el repaso."
            paragraph.document = document
        }
        document.paragraphCount = 5
        try context.save()
        return document
    }

    private func makeLongTitle() -> String {
        "Un título de documento extraordinariamente largo para comprobar que las filas hacen wrap sin romper el ancho de la columna"
    }

    // MARK: - Layout evidence

    private func findScroll(in controller: UIViewController) -> UIScrollView? {
        findView(ofType: UIScrollView.self, in: controller.view)
    }

    private func assertQuizOptionsStayBesideTheirIndicators(in scroll: UIScrollView) throws {
        let choices = allButtons(in: scroll)
        for title in ["Tercera opción", Self.longQuizOption] {
            let button = try XCTUnwrap(choices.first { Self.title(of: $0) == title })
            let indicator = try XCTUnwrap(button.imageView)
            let label = try XCTUnwrap(button.titleLabel)
            let indicatorFrame = indicator.convert(indicator.bounds, to: button)
            let labelFrame = label.convert(label.bounds, to: button)
            XCTAssertGreaterThan(indicatorFrame.width, 0)
            XCTAssertGreaterThan(labelFrame.width, 0)
            XCTAssertTrue(button.bounds.contains(indicatorFrame))
            XCTAssertTrue(button.bounds.contains(labelFrame))
            let gap = button.effectiveUserInterfaceLayoutDirection == .rightToLeft
                ? indicatorFrame.minX - labelFrame.maxX : labelFrame.minX - indicatorFrame.maxX
            XCTAssertGreaterThanOrEqual(gap, 0, "The option overlaps its selection indicator.")
            XCTAssertLessThanOrEqual(gap, 16, "The option is separated from its selection indicator.")
            if title == Self.longQuizOption {
                let attributedFont: UIFont?
                if let text = label.attributedText, text.length > 0 {
                    attributedFont = text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
                } else {
                    attributedFont = nil
                }
                let font = try XCTUnwrap(attributedFont ?? label.font)
                XCTAssertGreaterThan(labelFrame.height, font.lineHeight * 1.5, "The long answer did not wrap.")
            }
        }
    }

    private func assertConsentSwitchFits(_ toggle: UISwitch, in scroll: UIScrollView, stacked: Bool) throws {
        let row = try XCTUnwrap(toggle.superview as? UIStackView)
        let label = try XCTUnwrap(row.arrangedSubviews.first as? UILabel)
        let toggleFrame = toggle.convert(toggle.bounds, to: scroll)
        let labelFrame = label.convert(label.bounds, to: scroll)
        let rowFrame = row.convert(row.bounds, to: scroll)
        XCTAssertEqual(toggle.accessibilityIdentifier, "Repaso.Consentimiento.Control")
        XCTAssertEqual(toggle.accessibilityLabel, label.text)
        XCTAssertFalse(toggle.hasAmbiguousLayout)
        // UIKit uses the alignment rect for sizing. The full frame must fit below.
        let alignedWidth = toggle.alignmentRect(forFrame: toggle.frame).width
        XCTAssertEqual(alignedWidth, toggle.intrinsicContentSize.width, accuracy: 1)
        XCTAssertGreaterThan(toggleFrame.width, 0)
        XCTAssertGreaterThan(toggleFrame.height, 0)
        let controlInRow = toggle.convert(toggle.bounds, to: row)
        XCTAssertTrue(row.bounds.contains(controlInRow),
                      "Repaso consent switch \(controlInRow) extends beyond row \(row.bounds)")
        XCTAssertTrue(rowFrame.insetBy(dx: -1, dy: -1).contains(toggleFrame))
        XCTAssertTrue(rowFrame.insetBy(dx: -1, dy: -1).contains(labelFrame))
        let fittedLabel = label.sizeThatFits(CGSize(width: labelFrame.width, height: .greatestFiniteMagnitude))
        XCTAssertGreaterThanOrEqual(labelFrame.height + 1, fittedLabel.height)
        XCTAssertGreaterThanOrEqual(rowFrame.minX, scroll.bounds.minX - 1)
        XCTAssertLessThanOrEqual(rowFrame.maxX, scroll.bounds.maxX + 1)
        if stacked {
            XCTAssertGreaterThanOrEqual(toggleFrame.minY, labelFrame.maxY)
        } else {
            XCTAssertGreaterThanOrEqual(toggleFrame.minX, labelFrame.maxX)
            XCTAssertEqual(toggleFrame.midY, rowFrame.midY, accuracy: 1)
        }
        scroll.scrollRectToVisible(toggleFrame.insetBy(dx: 0, dy: -1), animated: false)
        XCTAssertTrue(scroll.bounds.insetBy(dx: -1, dy: -1).contains(toggleFrame))
        let hit = scroll.hitTest(CGPoint(x: toggleFrame.midX, y: toggleFrame.midY), with: nil)
        XCTAssertTrue(hit === toggle || hit?.isDescendant(of: toggle) == true)
    }

    /// The scrollable width must equal the viewport width and the column must
    /// match the viewport minus the screen's margins, capped at 620.
    private func assertColumnFitsViewport(
        scroll: UIScrollView,
        inset: CGFloat,
        name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let viewport = scroll.frame.width
        XCTAssertGreaterThan(viewport, 200, "The \(name) scroll never laid out.", file: file, line: line)
        XCTAssertLessThanOrEqual(
            scroll.contentSize.width, viewport + 0.5,
            "The \(name) content is wider than the viewport (horizontal scroll): \(scroll.contentSize.width) > \(viewport)",
            file: file, line: line
        )
        let stack = try XCTUnwrap(
            scroll.subviews.compactMap { $0 as? UIStackView }.first,
            "The \(name) scroll has no column.",
            file: file, line: line
        )
        let expected = min(620, viewport - 2 * inset)
        XCTAssertEqual(
            stack.frame.width, expected, accuracy: 1.5,
            "The \(name) column is \(stack.frame.width) wide; expected \(expected).",
            file: file, line: line
        )
        XCTAssertEqual(
            scroll.contentOffset.x, 0, accuracy: 1,
            "The \(name) screen rests scrolled sideways.",
            file: file, line: line
        )
    }

    private func assertLastActionReachable(
        scroll: UIScrollView,
        root: UIView,
        name: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let buttons = allButtons(in: scroll)
        XCTAssertGreaterThanOrEqual(buttons.count, 1, "No actions on the \(name) screen.", file: file, line: line)
        scroll.contentOffset = CGPoint(x: 0, y: max(0, scroll.contentSize.height - scroll.bounds.height))
        root.window?.layoutIfNeeded()
        let last = try XCTUnwrap(buttons.last, "The last action vanished on \(name).", file: file, line: line)
        let frame = last.convert(last.bounds, to: root)
        XCTAssertTrue(
            frame.intersects(root.bounds),
            "The last action of \(name) is unreachable by vertical scroll: \(frame)",
            file: file, line: line
        )
    }

    private func allSubviews(of root: UIView) -> [UIView] {
        root.subviews.flatMap { [$0] + allSubviews(of: $0) }
    }

    private func allButtons(in root: UIView) -> [UIButton] {
        allSubviews(of: root).compactMap { $0 as? UIButton }
    }

    private func allLabels(in root: UIView) -> [String] {
        allSubviews(of: root).compactMap { ($0 as? UILabel)?.text ?? ($0 as? UITextView)?.text }
    }

    private func findView<T: UIView>(ofType type: T.Type, in root: UIView) -> T? {
        if let match = root as? T { return match }
        for subview in root.subviews {
            if let match = findView(ofType: type, in: subview) { return match }
        }
        return nil
    }

    private static func title(of button: UIButton) -> String {
        if let title = button.configuration?.title, !title.isEmpty { return title }
        if let title = button.configuration?.attributedTitle { return String(title.characters) }
        return ""
    }

    private func settle(seconds: TimeInterval) async {
        let expectation = expectation(description: "settle")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { expectation.fulfill() }
        await fulfillment(of: [expectation], timeout: seconds + 5)
        windows.last?.layoutIfNeeded()
    }

    // MARK: - Review stub

    private struct StubbedRequest {
        let firstParagraphID: UUID
    }

    private func makeStubbedClient(
        handler: @escaping (StubbedRequest) -> (HTTPURLResponse, Data)
    ) -> ReaderAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RepasoStubProtocol.self]
        RepasoStubProtocol.reset { request in
            var firstID = UUID()
            if let body = request.httpBody ?? request.httpBodyStream.map(Self.drain),
               let payload = try? JSONDecoder().decode(ReviewPayloadShape.self, from: body),
               let first = payload.paragraphs.first,
               let parsed = UUID(uuidString: first.id) {
                firstID = parsed
            }
            return handler(StubbedRequest(firstParagraphID: firstID))
        }
        let session = URLSession(configuration: configuration)
        return ReaderAPI(configuredURL: "https://margen.example", session: session)
    }

    private static func drain(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1_024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            guard read > 0 else { break }
            data.append(contentsOf: buffer[0..<read])
        }
        return data
    }

    private struct ReviewPayloadShape: Decodable {
        struct Paragraph: Decodable {
            let id: String
        }
        let paragraphs: [Paragraph]
    }

    private static let longQuizOption = "Segunda opción igualmente larga para estresar el ancho de la fila"

    /// Three grounded questions whose correct answer is the first option.
    private static func reviewSuccess(_ request: StubbedRequest) -> (HTTPURLResponse, Data) {
        let body = try! JSONSerialization.data(withJSONObject: [
            "questions": (0..<3).map { index in
                [
                    "prompt": "Pregunta \(index + 1) muy larga para comprobar que el enunciado hace wrap dentro de la columna sin desbordar el ancho disponible en ninguna pantalla.",
                    "options": [
                        "Primera opción correcta",
                        Self.longQuizOption,
                        "Tercera opción",
                    ],
                    "correctIndex": 0,
                    "sourceParagraphId": request.firstParagraphID.uuidString.lowercased(),
                    "sourceQuote": "La fotosíntesis convierte la luz",
                    "explanation": "La cita está en el párrafo original.",
                ]
            },
        ])
        return (Self.response(statusCode: 200), body)
    }

    private static func reviewFailure(
        _ request: StubbedRequest,
        statusCode: Int,
        message: String
    ) -> (HTTPURLResponse, Data) {
        let body = try! JSONSerialization.data(withJSONObject: ["error": message])
        return (Self.response(statusCode: statusCode), body)
    }

    private static func response(statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://margen.example/v1/repaso")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json", "Cache-Control": "no-store"]
        )!
    }
}

/// One shared stub process for this file: handlers are installed per client
/// and the last one wins, so each test builds its own client before use.
private final class RepasoStubProtocol: URLProtocol {
    typealias Handler = (URLRequest) -> (HTTPURLResponse, Data)
    private static let lock = NSLock()
    private static var handler: Handler?

    static func reset(_ handler: @escaping Handler) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let handler = Self.handler
        Self.lock.unlock()
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
