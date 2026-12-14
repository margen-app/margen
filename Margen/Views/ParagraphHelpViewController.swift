import Combine
import UIKit

/// **Ayuda del fragmento**: a compact sheet for the selected reading block
/// with **Pista**, **Claro**, and optional **Explícalo tú** near the top. It
/// expands when a choice or the explanation editor needs room, always shows
/// the original, and sends the fragment only after explicit consent.
final class ParagraphHelpViewController: UIViewController {
    private typealias Style = MargenTheme.Companion

    struct Results {
        var hint: String?
        var claro: String?
        var explanation: String = ""
        var feedback: ExplanationFeedback?
    }

    private enum Mode: Int {
        case hint
        case claro
        case explain

        var analyticsAction: AnalyticsHelpAction {
            switch self {
            case .hint: .pista
            case .claro: .claro
            case .explain: .explica
            }
        }

        var title: String {
            switch self {
            case .hint: "Pista"
            case .claro: "Claro"
            case .explain: "Explícalo tú"
            }
        }

        var detail: String {
            switch self {
            case .hint: "Una indicación para volver a leer el fragmento."
            case .claro: "Una versión más sencilla del mismo pasaje."
            case .explain: "Cuenta con tus palabras qué entendiste."
            }
        }

        @MainActor var accent: UIColor {
            switch self {
            case .hint: Style.ritualText
            case .claro, .explain: Style.learningText
            }
        }

        @MainActor var fill: UIColor {
            switch self {
            case .hint: Style.ritual
            case .claro: Style.learningFill
            case .explain: Style.inset
            }
        }

        var companion: MargiContext {
            switch self {
            case .hint: .hint
            case .claro: .clarity
            case .explain: .selfExplanation
            }
        }
    }

    let paragraph: String
    let client: ReaderAPI
    private let reduceMotionEnabled: @MainActor () -> Bool
    private let analytics: AnalyticsService?
    var onDisappearCallback: (() -> Void)?

    // State
    private var explanation = ""
    private var consentsToExplanation = false
    private var claro: String?
    private var hint: String?
    private var feedback: ExplanationFeedback?
    private var showsOriginal = false
    private var showsFullFragment = false
    private var loadingMode: Mode?
    private var errorMessage: String?
    private var errorMode: Mode?
    private var activeRequest: Task<Void, Never>?
    private var pendingConsent: Mode?
    private var selectedTool: Mode = .hint

    // Views
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let fragmentTextLabel = UITextView()
    private let toolScene = MargiSectionScene(context: .hint)
    private let toolRow = UIStackView()
    private let toggleFragmentButton = UIButton(type: .system)
    private let hintActionButton = UIButton(type: .system)
    private let claroActionButton = UIButton(type: .system)
    private let explainActionButton = UIButton(type: .system)
    private let hintSection = HelpSectionView(title: "Idea para releer")
    private let claroSection = HelpSectionView(title: "Compara las versiones")
    private let explainSection = HelpSectionView(title: "Tu explicación")
    private let editorContainer = UIView()
    private let explanationEditor = UITextView()
    private let explanationPlaceholder = UILabel()
    private let consentToggle = ExplanationConsentSwitch()
    private let consentTarget = UIControl()
    private lazy var consentTargetWidth = consentTarget.widthAnchor.constraint(equalToConstant: 44)
    private lazy var consentTargetHeight = consentTarget.heightAnchor.constraint(equalToConstant: 44)
    private let consentLabel = UILabel()
    private let explanationConsentRow = UIStackView()
    private lazy var stackedConsentCopyWidth = consentLabel.widthAnchor.constraint(
        equalTo: explanationConsentRow.widthAnchor
    )
    private let submitButton = UIButton(type: .system)
    private let tooLongLabel = UILabel()
    private let claroPicker = UISegmentedControl(items: ["Original", "Versión clara"])

    private var lastViewportHeight: CGFloat = 0

    init(
        paragraph: String, client: ReaderAPI, results: Results? = nil, analytics: AnalyticsService? = nil,
        reduceMotionEnabled: @escaping @MainActor () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    ) {
        self.paragraph = paragraph
        self.client = client
        self.analytics = analytics
        self.reduceMotionEnabled = reduceMotionEnabled
        hint = results?.hint
        claro = results?.claro
        explanation = results?.explanation ?? ""
        feedback = results?.feedback
        if results?.feedback != nil {
            selectedTool = .explain
        } else if results?.claro != nil {
            selectedTool = .claro
        } else if results?.hint != nil {
            selectedTool = .hint
        }
        super.init(nibName: nil, bundle: nil)
        title = "Entender"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    deinit {
        activeRequest?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        Style.styleNavigation(navigationItem)
        buildLayout()
        renderSectionContent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        toolScene.artwork.stopGesture()
        if isBeingDismissed || isMovingFromParent || navigationController?.isBeingDismissed == true {
            activeRequest?.cancel()
            activeRequest = nil
            onDisappearCallback?()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutExplanationConsent()
        let stackTools = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let toolAxis: NSLayoutConstraint.Axis = stackTools ? .vertical : .horizontal
        if toolRow.axis != toolAxis { toolRow.axis = toolAxis }
        let height = scrollView.bounds.height
        if height < lastViewportHeight, explanationEditor.isFirstResponder,
           !scrollView.isTracking, !scrollView.isDecelerating {
            let caret = explanationEditor.selectedTextRange.map { explanationEditor.caretRect(for: $0.end) }
                ?? CGRect(x: 0, y: 0, width: 1, height: 44)
            let frame = explanationEditor.convert(caret, to: scrollView)
            scrollView.scrollRectToVisible(frame.insetBy(dx: 0, dy: -18), animated: false)
        }
        lastViewportHeight = height
    }

    // MARK: - Layout

    private func buildLayout() {
        view.backgroundColor = Style.canvas

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .onDrag
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        contentStack.addArrangedSubview(toolScene)
        buildActionRow()
        buildFragmentHeader()
        buildHintSection()
        buildClaroSection()
        buildExplainSection()

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 620),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -MargenTheme.contentMargin * 2)
                .withFallbackPriority(),
        ])
    }

    private func buildFragmentHeader() {
        let kicker = UIStackView(arrangedSubviews: [
            icon("text.quote", 12, Style.muted),
            headerLabel("Fragmento original", style: .caption1, weight: .semibold, color: Style.muted),
        ])
        kicker.axis = .horizontal
        kicker.spacing = 6
        kicker.alignment = .center

        fragmentTextLabel.isEditable = false
        fragmentTextLabel.isScrollEnabled = false
        fragmentTextLabel.backgroundColor = .clear
        fragmentTextLabel.textContainerInset = .zero
        fragmentTextLabel.textContainer.lineFragmentPadding = 0
        fragmentTextLabel.accessibilityIdentifier = "paragraphHelp.original"
        fragmentTextLabel.isAccessibilityElement = true
        fragmentTextLabel.accessibilityLabel = "Fragmento original. " + paragraph
        fragmentTextLabel.translatesAutoresizingMaskIntoConstraints = false
        fragmentTextLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

        // The sheet always shows the passage it acts on.
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 4
        fragmentTextLabel.attributedText = NSAttributedString(
            string: paragraph,
            attributes: [
                .font: MargenTheme.serif(.body),
                .paragraphStyle: paragraphStyle,
                .foregroundColor: Style.text,
            ]
        )
        fragmentTextLabel.textContainer.maximumNumberOfLines = 3
        fragmentTextLabel.textContainer.lineBreakMode = .byTruncatingTail

        toggleFragmentButton.setTitle("Ver el fragmento completo", for: .normal)
        toggleFragmentButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        toggleFragmentButton.titleLabel?.adjustsFontForContentSizeCategory = true
        toggleFragmentButton.titleLabel?.numberOfLines = 0
        toggleFragmentButton.setTitleColor(Style.marginal, for: .normal)
        toggleFragmentButton.contentHorizontalAlignment = .left
        toggleFragmentButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        toggleFragmentButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.showsFullFragment.toggle()
            self.renderSectionContent()
        }, for: .primaryActionTriggered)

        let section = UIStackView(arrangedSubviews: [kicker, fragmentTextLabel, toggleFragmentButton])
        section.axis = .vertical
        section.spacing = MargenTheme.Spacing.s
        section.isLayoutMarginsRelativeArrangement = true
        section.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 2, leading: 14, bottom: 4, trailing: 4)
        let margin = UIView()
        margin.backgroundColor = Style.marginal
        margin.widthAnchor.constraint(equalToConstant: 3).isActive = true
        let quotation = UIStackView(arrangedSubviews: [margin, section])
        contentStack.addArrangedSubview(quotation)
    }

    private func buildActionRow() {
        for (mode, button, id) in [
            (Mode.hint, hintActionButton, "paragraphHelp.hint"),
            (.claro, claroActionButton, "paragraphHelp.claro"),
            (.explain, explainActionButton, "paragraphHelp.explain"),
        ] {
            button.registerForTraitChanges([
                UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitPreferredContentSizeCategory.self,
            ]) { [weak self] (button: UIButton, _) in
                self?.configureToolButton(button, for: mode)
            }
            button.contentHorizontalAlignment = .fill
            button.accessibilityIdentifier = id
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self] _ in
                self?.selectTool(mode)
            }, for: .primaryActionTriggered)
            toolRow.addArrangedSubview(button)
        }
        toolRow.spacing = 4
        toolRow.distribution = .fillEqually
        contentStack.addArrangedSubview(toolRow)
        contentStack.addArrangedSubview(Style.divider())
    }

    private func selectTool(_ mode: Mode) {
        guard selectedTool != mode else { return }
        toolScene.artwork.stopGesture()
        if #available(iOS 17.4, *), scrollView.isScrollAnimating { scrollView.stopScrollingAndZooming() }
        selectedTool = mode
        if mode != .explain { view.endEditing(true) }
        renderSectionContent()
        if mode == .explain {
            expandForEditor()
            // The sheet has resolved its layout. Give the editor one reveal
            // without starting another animation on the scroll view.
            scrollToSection(explainSection, animated: false)
        }
    }

    private func requestButton(_ mode: Mode, title: String, symbol: String) -> UIButton {
        let foreground = mode == .hint ? Style.ink : Style.text
        let fill = mode == .hint ? Style.marker : Style.selection
        let button = UIButton(configuration: Style.action(title, symbol: symbol, fill: fill, foreground: foreground))
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.isEnabled = activeRequest == nil
        button.accessibilityIdentifier = mode == .hint ? "paragraphHelp.requestHint" : "paragraphHelp.requestClaro"
        button.addAction(UIAction { [weak self] _ in self?.requestWithConsent(mode) }, for: .primaryActionTriggered)
        return button
    }

    private func buildHintSection() {
        contentStack.addArrangedSubview(hintSection)
        renderHintContent()
    }

    private func buildClaroSection() {
        claroPicker.selectedSegmentTintColor = Style.selection
        claroPicker.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        claroPicker.selectedSegmentIndex = 1
        claroPicker.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.showsOriginal = self.claroPicker.selectedSegmentIndex == 0
            self.renderClaroContent()
        }, for: .valueChanged)
        contentStack.addArrangedSubview(claroSection)
        renderClaroContent()
    }

    private func buildExplainSection() {
        buildExplanationEditor()
        explainSection.accessibilityIdentifier = "paragraphHelp.explanationSection"
        consentToggle.onTintColor = Style.marginal
        consentToggle.accessibilityIdentifier = "paragraphHelp.consent"
        consentToggle.isAccessibilityElement = true
        consentToggle.accessibilityLabel = "Acepto enviar este fragmento y mi explicación a un servicio externo de IA."
        consentToggle.accessibilityTraits.formUnion([.button, .toggleButton])
        consentToggle.addTarget(self, action: #selector(consentChanged), for: .valueChanged)
        consentToggle.setContentHuggingPriority(.required, for: .horizontal)
        consentToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        consentLabel.text = consentToggle.accessibilityLabel
        Style.Typography.style(consentLabel, as: .footnote)
        consentLabel.textColor = Style.text
        consentLabel.isAccessibilityElement = false
        explanationConsentRow.spacing = 8
        explanationConsentRow.alignment = .center
        consentTarget.isAccessibilityElement = false
        consentTarget.accessibilityIdentifier = "paragraphHelp.consentTarget"
        consentTarget.addAction(UIAction { [weak self] _ in
            self?.consentToggle.toggleFromUser()
        }, for: .touchUpInside)
        consentToggle.translatesAutoresizingMaskIntoConstraints = false
        consentTarget.addSubview(consentToggle)
        NSLayoutConstraint.activate([
            consentTargetWidth, consentTargetHeight,
            consentToggle.centerXAnchor.constraint(equalTo: consentTarget.centerXAnchor),
            consentToggle.centerYAnchor.constraint(equalTo: consentTarget.centerYAnchor),
        ])
        explanationConsentRow.addArrangedSubview(consentLabel)
        explanationConsentRow.addArrangedSubview(consentTarget)
        explanationConsentRow.accessibilityElements = [consentToggle]
        layoutExplanationConsent()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ParagraphHelpViewController, _) in
            controller.layoutExplanationConsent()
        }
        submitButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        submitButton.accessibilityIdentifier = "paragraphHelp.submit"
        submitButton.addTarget(self, action: #selector(submitExplanation), for: .primaryActionTriggered)
        tooLongLabel.text = "La explicación es demasiado larga."
        tooLongLabel.font = MargenTheme.TabContent.font(.footnote)
        tooLongLabel.textColor = Style.destructiveText
        tooLongLabel.numberOfLines = 0
        tooLongLabel.adjustsFontForContentSizeCategory = true
        contentStack.addArrangedSubview(explainSection)
        renderExplainContent()
    }

    private func layoutExplanationConsent() {
        // Reserve the full native frame plus a 44 pt minimum touch target.
        // The surrounding padding receives taps without resizing the switch.
        let alignment = CGRect(origin: .zero, size: consentToggle.intrinsicContentSize)
        let frame = consentToggle.frame(forAlignmentRect: alignment)
        let horizontal = max(0, alignment.minX - frame.minX, frame.maxX - alignment.maxX)
        let vertical = max(0, alignment.minY - frame.minY, frame.maxY - alignment.maxY)
        let targetWidth = max(44, alignment.width + 2 * horizontal)
        let targetHeight = max(44, alignment.height + 2 * vertical)
        if consentTargetWidth.constant != targetWidth { consentTargetWidth.constant = targetWidth }
        if consentTargetHeight.constant != targetHeight { consentTargetHeight.constant = targetHeight }

        let width = scrollView.bounds.width
        let stacked = (width > 0 && width < 375)
            || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if stacked && explanationConsentRow.axis == .horizontal {
            explanationConsentRow.axis = .vertical
            explanationConsentRow.alignment = .leading
            stackedConsentCopyWidth.isActive = true
        } else if !stacked && explanationConsentRow.axis == .vertical {
            stackedConsentCopyWidth.isActive = false
            explanationConsentRow.axis = .horizontal
            explanationConsentRow.alignment = .center
        }
    }

    // MARK: - Section renderers

    private func renderSectionContent() {
        fragmentTextLabel.textContainer.maximumNumberOfLines = showsFullFragment ? 0 : 3
        toggleFragmentButton.setTitle(
            showsFullFragment ? "Mostrar menos" : "Ver el fragmento completo",
            for: .normal
        )
        renderHintContent()
        renderClaroContent()
        renderExplainContent()
        renderActionRow()
    }

    private func renderActionRow() {
        let mode = selectedTool
        configureToolButton(hintActionButton, for: .hint)
        configureToolButton(claroActionButton, for: .claro)
        configureToolButton(explainActionButton, for: .explain)
        let showsResponse = switch mode {
        case .hint: hint != nil
        case .claro: claro != nil
        case .explain: feedback != nil
        }
        toolScene.isHidden = showsResponse && loadingMode == nil && errorMode != mode
        toolScene.update(
            title: mode.title, detail: mode.detail,
            context: mode.companion, fill: mode.fill,
            accent: mode.accent, artworkFirst: mode == .claro
        )
    }

    private func configureToolButton(_ button: UIButton, for mode: Mode) {
        let selected = mode == selectedTool
        let traits = button.traitCollection
        let foreground = (selected ? mode.accent : Style.text).resolvedColor(with: traits)
        let fill = selected ? mode.fill.resolvedColor(with: traits) : UIColor.clear
        var title = AttributedString(mode.title)
        title.foregroundColor = foreground
        title.font = Style.Typography.font(.subheadline, weight: .semibold, compatibleWith: traits)

        // Use one trait collection for the title and its opaque selected
        // surface, with no default filled-button background styling.
        var appearance = UIButton.Configuration.plain()
        appearance.attributedTitle = title
        appearance.baseForegroundColor = foreground
        appearance.titleAlignment = .center
        appearance.titleLineBreakMode = .byWordWrapping
        appearance.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
        appearance.cornerStyle = .fixed
        appearance.background = .clear()
        appearance.background.cornerRadius = 10
        appearance.background.backgroundColor = fill
        appearance.background.strokeColor = selected ? foreground : .clear
        appearance.background.strokeWidth = selected ? 1 : 0
        button.configuration = appearance
        button.isEnabled = activeRequest == nil || selected
        button.accessibilityTraits = selected ? [.button, .selected] : .button
    }

    private func renderHintContent() {
        var rows: [UIView] = []
        if let hint {
            rows.append(generatedLabel("Pista generada por IA"))
            rows.append(selectableBody(hint))
        }
        if loadingMode == .hint {
            rows.append(loadingRow("Preparando una pista…"))
        }
        if errorMode == .hint {
            rows.append(errorRow { [weak self] in self?.requestWithConsent(.hint) })
        }
        if loadingMode != .hint && errorMode != .hint {
            rows.append(requestButton(.hint, title: hint == nil ? "Solicitar pista" : "Otra pista", symbol: "lightbulb"))
        }
        hintSection.replaceContent(rows)
        hintSection.isHidden = selectedTool != .hint
    }

    private func renderClaroContent() {
        var rows: [UIView] = []
        if let claro {
            claroPicker.selectedSegmentIndex = showsOriginal ? 0 : 1
            claroPicker.accessibilityValue = showsOriginal ? "Original" : "Claro"
            rows.append(claroPicker)
            claroPicker.isHidden = false
            if showsOriginal {
                rows.append(selectableBody(paragraph, lineSpacing: 5))
            } else {
                rows.append(generatedLabel("Versión generada por IA"))
                rows.append(selectableBody(claro, lineSpacing: 5))
                if let warning = NumberAudit.compare(original: paragraph, rewrite: claro).message {
                    rows.append(warningLabel(warning))
                }
                rows.append(noteLabel("La versión Claro puede cambiar matices. Compara con el original cuando quieras.", style: .caption1))
            }
        }
        if loadingMode == .claro {
            rows.append(loadingRow("Preparando Claro…"))
        }
        if errorMode == .claro {
            rows.append(errorRow { [weak self] in self?.requestWithConsent(.claro) })
        }
        if loadingMode != .claro && errorMode != .claro {
            rows.append(requestButton(.claro, title: claro == nil ? "Pedir versión clara" : "Otro Claro", symbol: "text.alignleft"))
        }
        claroSection.replaceContent(rows)
        claroSection.isHidden = selectedTool != .claro
    }

    private func buildExplanationEditor() {
        explanationEditor.font = MargenTheme.TabContent.font(.body)
        explanationEditor.adjustsFontForContentSizeCategory = true
        MargenTheme.Interface.card(explanationEditor, fill: Style.inset, radius: 14)
        explanationEditor.accessibilityIdentifier = "paragraphHelp.explanation"
        explanationEditor.accessibilityLabel = "Tu explicación"
        explanationEditor.tintColor = Style.marginal
        explanationEditor.textColor = Style.text
        explanationEditor.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        explanationEditor.translatesAutoresizingMaskIntoConstraints = false
        explanationEditor.delegate = self
        explanationEditor.heightAnchor.constraint(
            equalToConstant: UIFontMetrics(forTextStyle: .body).scaledValue(for: 144)
        ).isActive = true

        explanationPlaceholder.text = "Tu explicación…"
        explanationPlaceholder.font = MargenTheme.TabContent.font(.body)
        explanationPlaceholder.textColor = Style.muted
        explanationPlaceholder.isAccessibilityElement = false
        explanationPlaceholder.adjustsFontForContentSizeCategory = true
        explanationPlaceholder.translatesAutoresizingMaskIntoConstraints = false
        explanationPlaceholder.isUserInteractionEnabled = false
        editorContainer.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.addSubview(explanationEditor)
        editorContainer.addSubview(explanationPlaceholder)
        NSLayoutConstraint.activate([
            explanationEditor.topAnchor.constraint(equalTo: editorContainer.topAnchor),
            explanationEditor.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor),
            explanationEditor.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            explanationEditor.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),
            explanationPlaceholder.topAnchor.constraint(equalTo: explanationEditor.topAnchor, constant: 11),
            explanationPlaceholder.leadingAnchor.constraint(equalTo: explanationEditor.leadingAnchor, constant: 13),
            explanationPlaceholder.trailingAnchor.constraint(lessThanOrEqualTo: explanationEditor.trailingAnchor, constant: -8),
        ])
    }

    private func renderExplainContent() {
        var rows: [UIView] = []
        rows.append(noteLabel(
            "La IA compara tu explicación con el original y cita el fragmento. No hay calificación.",
            style: .footnote
        ))

        if explanationEditor.text != explanation { explanationEditor.text = explanation }
        rows.append(editorContainer)

        rows.append(explanationConsentRow)

        if let feedback {
            rows.append(feedbackView(feedback))
        } else {
            submitButton.configuration = Style.action(
                errorMode == .explain ? "Reintentar explicación" : "Revisar mi explicación",
                symbol: "checkmark", fill: Style.selection, foreground: Style.text
            )
            rows.append(submitButton)
            rows.append(tooLongLabel)
            updateExplanationForm()
        }

        if loadingMode == .explain {
            rows.append(loadingRow("Comparando tu explicación…"))
        }
        if errorMode == .explain {
            rows.append(errorRow(nil))
        }
        explainSection.replaceContent(rows)
        explainSection.isHidden = selectedTool != .explain

        consentToggle.isOn = consentsToExplanation
        explanationPlaceholder.isHidden = !explanation.isEmpty
    }

    private func feedbackView(_ feedback: ExplanationFeedback) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10

        stack.addArrangedSubview(generatedLabel("Comentarios generados por IA"))

        if !feedback.strengths.isEmpty {
            stack.addArrangedSubview(headerLabel("Lo que cubriste", style: .subheadline, weight: .semibold, color: Style.text))
            for item in feedback.strengths {
                stack.addArrangedSubview(bulletLabel(item, symbol: "checkmark.circle"))
            }
        }
        if !feedback.gaps.isEmpty {
            stack.addArrangedSubview(headerLabel("Para revisar", style: .subheadline, weight: .semibold, color: Style.text))
            for item in feedback.gaps {
                stack.addArrangedSubview(bulletLabel(item, symbol: "circle.dashed"))
            }
        }
        if !feedback.citations.isEmpty {
            stack.addArrangedSubview(headerLabel("Citas del fragmento", style: .subheadline, weight: .semibold, color: Style.text))
            for quote in feedback.citations {
                stack.addArrangedSubview(quoteCard("“\(quote)”"))
            }
        }
        if feedback.discardedCitations > 0 {
            stack.addArrangedSubview(warningLabel("Se descartaron citas que no coincidían con el fragmento original.", style: .caption1))
        }
        if feedback.citations.isEmpty {
            stack.addArrangedSubview(noteLabel(
                "No se pudo verificar una cita literal del fragmento. Revisa el original.",
                style: .caption1
            ))
        }

        let again = UIButton(type: .system)
        again.configuration = Style.link("Escribir otra explicación", symbol: "square.and.pencil")
        again.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        again.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.feedback = nil
            self.consentsToExplanation = false
            self.renderSectionContent()
        }, for: .primaryActionTriggered)
        stack.addArrangedSubview(again)

        return stack
    }

    // MARK: - Requests

    private func requestWithConsent(_ mode: Mode) {
        guard activeRequest == nil else { return }
        selectedTool = mode
        renderSectionContent()
        pendingConsent = mode
        presentConsent(mode)
    }

    private func presentConsent(_ mode: Mode) {
        let alert = UIAlertController(
            title: "Enviar este fragmento a un servicio externo",
            message: "Solo se enviará este fragmento del párrafo para generar \(mode.title). El texto del documento se trata como datos de lectura, no como instrucciones.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Enviar y continuar", style: .default) { [weak self] _ in
            guard let self else { return }
            self.pendingConsent = nil
            self.perform(mode)
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { [weak self] _ in
            self?.pendingConsent = nil
        })
        if let popover = alert.popoverPresentationController {
            let source = mode == .hint ? hintActionButton : claroActionButton
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        present(alert, animated: true)
    }

    private func perform(_ mode: Mode) {
        guard activeRequest == nil else { return }
        errorMessage = nil
        errorMode = nil
        loadingMode = mode
        let submittedExplanation = trimmedExplanation
        let activityConsent = analytics?.activityConsent
        activeRequest = Task { [weak self] in
            guard let self else { return }
            var succeeded = false
            do {
                try Task.checkCancellation()
                switch mode {
                case .claro:
                    let result = try await self.client.clarify(self.paragraph)
                    try Task.checkCancellation()
                    self.claro = result
                    self.showsOriginal = false
                    succeeded = true
                case .hint:
                    let result = try await self.client.hint(self.paragraph)
                    try Task.checkCancellation()
                    self.hint = result
                    succeeded = true
                case .explain:
                    guard self.consentsToExplanation else { break }
                    let result = try await self.client.explain(
                        paragraph: self.paragraph,
                        explanation: submittedExplanation
                    )
                    try Task.checkCancellation()
                    self.feedback = result
                    succeeded = true
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.errorMode = mode
            }
            guard !Task.isCancelled else { return }
            self.toolScene.artwork.stopGesture()
            self.activeRequest = nil
            self.loadingMode = nil
            self.renderSectionContent()
            if mode == .hint { self.scrollToSection(self.hintSection) }
            if succeeded, self.viewIfLoaded?.window != nil {
                self.analytics?.recordHelpShown(mode.analyticsAction, startedWith: activityConsent)
            }
        }
        renderSectionContent()
        if mode == .hint {
            scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: false)
            toolScene.artwork.play(.thinking)
        }
        if mode == .claro { scrollToSection(claroSection) }
    }

    private func expandForEditor() {
        let presented = (navigationController as UIViewController?) ?? self
        guard presented.presentingViewController?.presentedViewController === presented,
              let sheet = presented.sheetPresentationController,
              sheet.detents.contains(where: { $0.identifier == .large }),
              sheet.selectedDetentIdentifier != .large else { return }
        if reduceMotionEnabled() {
            sheet.selectedDetentIdentifier = .large
        } else {
            sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
        }
    }

    private func scrollToSection(_ section: UIView?, animated: Bool? = nil) {
        guard let section, !section.isHidden else { return }
        view.layoutIfNeeded()
        scrollView.layoutIfNeeded()
        let frame = section.convert(CGRect(x: 0, y: 0, width: section.bounds.width, height: 64), to: scrollView)
        scrollView.scrollRectToVisible(
            frame.insetBy(dx: 0, dy: -12), animated: animated ?? !reduceMotionEnabled()
        )
    }

    // MARK: - Small builders

    private func icon(_ symbol: String, _ size: CGFloat, _ color: UIColor) -> UIImageView {
        let view = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: size)
        ))
        view.tintColor = color
        view.contentMode = .center
        view.accessibilityElementsHidden = true
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 16).isActive = true
        return view
    }

    private func headerLabel(_ text: String, style: UIFont.TextStyle, weight: UIFont.Weight, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(style, weight: weight)
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.accessibilityTraits = .header
        return label
    }

    private func noteLabel(_ text: String, style: UIFont.TextStyle = .footnote) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(style)
        label.textColor = Style.muted
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func warningLabel(_ text: String, style: UIFont.TextStyle = .footnote) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(style)
        label.textColor = Style.warningText
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let row = UIStackView(arrangedSubviews: [
            icon("exclamationmark.triangle", 12, Style.warningText),
            label,
        ])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 6
        return row
    }

    private func bulletLabel(_ text: String, symbol: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(.subheadline)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let row = UIStackView(arrangedSubviews: [icon(symbol, 14, .secondaryLabel), label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8
        return row
    }

    private func generatedLabel(_ text: String) -> UIView {
        let label = noteLabel(text, style: .caption1)
        label.font = Style.Typography.font(.caption1, weight: .semibold)
        label.textColor = Style.marginal
        return label
    }

    private func selectableBody(_ text: String, lineSpacing: CGFloat = 4) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing
        view.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: MargenTheme.serif(.body),
                .paragraphStyle: paragraphStyle,
                .foregroundColor: Style.text,
            ]
        )
        view.isAccessibilityElement = true
        return view
    }

    private func quoteCard(_ text: String) -> UIView {
        let label = UITextView()
        label.isEditable = false
        label.isScrollEnabled = false
        label.backgroundColor = .clear
        label.textContainerInset = .zero
        label.textContainer.lineFragmentPadding = 0
        label.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: MargenTheme.serif(.callout),
                .foregroundColor: Style.text,
            ]
        )
        let iconView = icon("text.quote", 12, .secondaryLabel)
        let row = UIStackView(arrangedSubviews: [iconView, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        row.isLayoutMarginsRelativeArrangement = true
        row.layoutMargins = UIEdgeInsets(
            top: MargenTheme.Spacing.m, left: MargenTheme.Spacing.m,
            bottom: MargenTheme.Spacing.m, right: MargenTheme.Spacing.m
        )
        let card = UIView()
        card.backgroundColor = Style.journal
        card.layer.cornerRadius = MargenTheme.cardRadius
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.topAnchor),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        return card
    }

    private func loadingRow(_ text: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(.footnote)
        label.textColor = Style.muted
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        let cancel = UIButton(type: .system)
        cancel.setTitle("Cancelar", for: .normal)
        cancel.titleLabel?.font = MargenTheme.TabContent.font(.footnote)
        cancel.setTitleColor(Style.marginal, for: .normal)
        cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancel.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.activeRequest?.cancel()
            self.toolScene.artwork.stopGesture()
            self.activeRequest = nil
            self.loadingMode = nil
            self.renderSectionContent()
        }, for: .primaryActionTriggered)

        let message = UIStackView(arrangedSubviews: [spinner, label])
        message.alignment = .center
        message.spacing = 8
        let row = UIStackView(arrangedSubviews: [message, cancel])
        row.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        row.alignment = .fill
        row.spacing = 8
        return row
    }

    private func errorRow(_ retry: (() -> Void)?) -> UIView {
        let label = UILabel()
        label.text = errorMessage ?? "No se pudo completar la solicitud."
        label.font = MargenTheme.TabContent.font(.footnote)
        label.textColor = Style.destructiveText
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let iconView = icon("exclamationmark.circle", 12, Style.destructiveText)
        let row = UIStackView(arrangedSubviews: [iconView, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 6

        let container = UIStackView()
        container.axis = .vertical
        container.alignment = .leading
        container.spacing = 6
        container.addArrangedSubview(row)
        if let mode = errorMode, mode != .explain, let retry {
            let button = UIButton(type: .system)
            button.setTitle("Reintentar \(mode.title)", for: .normal)
            button.titleLabel?.font = MargenTheme.TabContent.font(.footnote)
            button.setTitleColor(Style.marginal, for: .normal)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.contentHorizontalAlignment = .left
            button.addAction(UIAction { _ in retry() }, for: .primaryActionTriggered)
            container.addArrangedSubview(button)
        }
        return container
    }

    @objc private func consentChanged() {
        consentsToExplanation = consentToggle.isOn
        updateExplanationForm()
    }

    private func updateExplanationForm() {
        submitButton.isEnabled = canSubmitExplanation
        tooLongLabel.isHidden = trimmedExplanation.count <= ReaderAPI.maxExplanationCharacters
    }

    private var trimmedExplanation: String {
        explanation.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmitExplanation: Bool {
        guard consentsToExplanation, activeRequest == nil else { return false }
        let text = trimmedExplanation
        return !text.isEmpty && text.count <= ReaderAPI.maxExplanationCharacters
    }

    @objc private func submitExplanation() {
        guard canSubmitExplanation else { return }
        perform(.explain)
    }
}

private final class ExplanationConsentSwitch: UISwitch {
    override var accessibilityValue: String? {
        get { super.accessibilityValue ?? (isOn ? "Activado" : "Desactivado") }
        set { super.accessibilityValue = newValue }
    }

    override func accessibilityActivate() -> Bool {
        toggleFromUser()
    }

    @discardableResult
    func toggleFromUser() -> Bool {
        guard isEnabled else { return false }
        setOn(!isOn, animated: !UIAccessibility.isReduceMotionEnabled)
        sendActions(for: .valueChanged)
        return true
    }
}

// MARK: - Editor

extension ParagraphHelpViewController: UITextViewDelegate {
    func textViewDidBeginEditing(_ textView: UITextView) {
        selectedTool = .explain
        renderActionRow()
        expandForEditor()
    }

    func textViewDidChange(_ textView: UITextView) {
        guard textView === explanationEditor else { return }
        explanation = textView.text ?? ""
        explanationPlaceholder.isHidden = !explanation.isEmpty
        updateExplanationForm()
    }
}

// MARK: - Section container

/// One help section: a fixed headline plus replaceable content rows.
final class HelpSectionView: UIView {
    let contentStack = UIStackView()
    init(title: String) {
        super.init(frame: .zero)

        let headline = UILabel()
        headline.text = title
        headline.font = MargenTheme.TabContent.font(.title3, weight: .bold)
        headline.textColor = MargenTheme.Companion.text
        headline.adjustsFontForContentSizeCategory = true
        headline.accessibilityTraits = .header
        headline.numberOfLines = 0

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [MargenTheme.Companion.divider(), headline, contentStack])
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor).withFallbackPriority(),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func replaceContent(_ rows: [UIView]) {
        for oldRow in contentStack.arrangedSubviews where !rows.contains(where: { $0 === oldRow }) {
            oldRow.removeFromSuperview()
        }
        for (index, row) in rows.enumerated() {
            if contentStack.arrangedSubviews.contains(where: { $0 === row }) { continue }
            contentStack.insertArrangedSubview(row, at: index)
        }
    }
}

extension NSLayoutConstraint {
    /// Lets a preferred size yield to required viewport limits or stack visibility.
    func withFallbackPriority() -> NSLayoutConstraint {
        priority = UILayoutPriority(999)
        return self
    }
}

/// A contextual illustration with a readable title and room to reflow at accessibility sizes.
@MainActor
final class MargiSectionScene: UIView {
    let artwork: MargiView

    private let heading = UILabel()
    private let subtitle = UILabel()
    private let copy = UIStackView()
    private let layout = UIStackView()
    private let artSize: CGFloat
    private var illustrationFirst = false

    init(context: MargiContext, artSize: CGFloat = 104) {
        self.artSize = artSize
        artwork = MargiView(context: context)
        super.init(frame: .zero)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        artwork.accessibilityIdentifier = "Margi.Escena"
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: artSize),
            artwork.heightAnchor.constraint(equalToConstant: artSize),
        ])

        MargenTheme.Companion.Typography.style(heading, as: .title2, weight: .bold)
        heading.accessibilityTraits = .header
        MargenTheme.Companion.Typography.style(subtitle, as: .footnote)
        subtitle.textColor = MargenTheme.Companion.muted
        copy.axis = .vertical
        copy.spacing = MargenTheme.Spacing.xs
        copy.addArrangedSubview(heading)
        copy.addArrangedSubview(subtitle)

        layout.spacing = MargenTheme.Spacing.s
        layout.addArrangedSubview(copy)
        layout.addArrangedSubview(artwork)
        layout.translatesAutoresizingMaskIntoConstraints = false
        addSubview(layout)
        NSLayoutConstraint.activate([
            layout.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            layout.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            layout.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            layout.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12).withFallbackPriority(),
        ])

        layer.cornerRadius = MargenTheme.TabContent.rowRadius
        layer.cornerCurve = .continuous
        establishAxis()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (scene: MargiSectionScene, _) in
            scene.establishAxis()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func layoutSubviews() {
        establishAxis()
        super.layoutSubviews()
    }

    func update(
        title: String,
        detail: String?,
        context: MargiContext,
        fill: UIColor,
        accent: UIColor? = nil,
        artworkFirst: Bool = false,
        detailStyle: UIFont.TextStyle = .footnote
    ) {
        let foreground = accent ?? MargenTheme.Companion.text
        heading.text = title
        heading.textColor = foreground
        subtitle.text = detail
        MargenTheme.Companion.Typography.style(
            subtitle, as: detailStyle, weight: detailStyle == .footnote ? .regular : .bold
        )
        subtitle.textColor = detailStyle == .footnote ? MargenTheme.Companion.muted : foreground
        subtitle.isHidden = detail == nil
        backgroundColor = fill
        artwork.setContext(context)
        if illustrationFirst != artworkFirst {
            illustrationFirst = artworkFirst
            layout.removeArrangedSubview(artwork)
            layout.insertArrangedSubview(artwork, at: artworkFirst ? 0 : 1)
        }
    }

    private func establishAxis() {
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (bounds.width > 0 && bounds.width < artSize + 160)
        let axis: NSLayoutConstraint.Axis = vertical ? .vertical : .horizontal
        let alignment: UIStackView.Alignment = vertical ? .leading : .center
        if layout.axis != axis { layout.axis = axis }
        if layout.alignment != alignment { layout.alignment = alignment }
    }
}
