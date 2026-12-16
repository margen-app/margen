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
    private var didCallOnDisappearCallback = false

    // Views
    @IBOutlet private var scrollView: UIScrollView!
    @IBOutlet private var contentStack: UIStackView!
    @IBOutlet private var fragmentTextLabel: UITextView!
    @IBOutlet private var toolScene: MargiSectionScene!
    @IBOutlet private var toolRow: UIStackView!
    @IBOutlet private var toggleFragmentButton: UIButton!
    @IBOutlet private var hintActionButton: UIButton!
    @IBOutlet private var claroActionButton: UIButton!
    @IBOutlet private var explainActionButton: UIButton!
    @IBOutlet private var hintSection: HelpSectionView!
    @IBOutlet private var claroSection: HelpSectionView!
    @IBOutlet private var explainSection: HelpSectionView!
    @IBOutlet private var editorContainer: UIView!
    @IBOutlet private var explanationEditor: UITextView!
    @IBOutlet private var explanationPlaceholder: UILabel!
    @IBOutlet private var consentToggle: ExplanationConsentSwitch!
    @IBOutlet private var consentTarget: UIControl!
    @IBOutlet private var consentTargetWidth: NSLayoutConstraint!
    @IBOutlet private var consentTargetHeight: NSLayoutConstraint!
    @IBOutlet private var consentLabel: UILabel!
    @IBOutlet private var explanationConsentRow: UIStackView!
    private lazy var stackedConsentCopyWidth = consentLabel.widthAnchor.constraint(
        equalTo: explanationConsentRow.widthAnchor
    )
    @IBOutlet private var submitButton: UIButton!
    @IBOutlet private var tooLongLabel: UILabel!
    @IBOutlet private var claroPicker: UISegmentedControl!

    @IBOutlet private var fragmentCaption: UILabel!
    @IBOutlet private var fragmentIcon: UIImageView!
    @IBOutlet private var fragmentAccentRule: UIView!
    @IBOutlet private var quoteStack: UIStackView!
    @IBOutlet private var toolDivider: UIView!
    @IBOutlet private var hintRequestButton: UIButton!
    @IBOutlet private var claroRequestButton: UIButton!
    @IBOutlet private var explanationEditorHeight: NSLayoutConstraint!
    @IBOutlet private var viewportBottomConstraint: NSLayoutConstraint!
    private var lastViewportHeight: CGFloat = 0

    static func instantiate(
        paragraph: String,
        client: ReaderAPI,
        results: Results? = nil,
        analytics: AnalyticsService? = nil,
        reduceMotionEnabled: @escaping @MainActor () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    ) -> ParagraphHelpViewController {
        let storyboard = UIStoryboard(name: "AyudaIA", bundle: .main)
        return storyboard.instantiateViewController(identifier: "ParagraphHelpViewController") { coder in
            ParagraphHelpViewController(
                coder: coder, paragraph: paragraph, client: client, results: results,
                analytics: analytics, reduceMotionEnabled: reduceMotionEnabled
            )
        }
    }

    private init?(coder: NSCoder, paragraph: String, client: ReaderAPI, results: Results?, analytics: AnalyticsService?, reduceMotionEnabled: @escaping @MainActor () -> Bool) {
        self.paragraph = paragraph
        self.client = client
        self.analytics = analytics
        self.reduceMotionEnabled = reduceMotionEnabled
        hint = results?.hint
        claro = results?.claro
        explanation = results?.explanation ?? ""
        feedback = results?.feedback
        if results?.feedback != nil { selectedTool = .explain }
        else if results?.claro != nil { selectedTool = .claro }
        else if results?.hint != nil { selectedTool = .hint }
        super.init(coder: coder)
        title = "Entender"
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        activeRequest?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Style.styleNavigation(navigationItem)
        configureStoryboardLayout()
        renderSectionContent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        toolScene.artwork.stopGesture()
        if isBeingDismissed || isMovingFromParent || navigationController?.isBeingDismissed == true {
            activeRequest?.cancel()
            activeRequest = nil
            if !didCallOnDisappearCallback {
                didCallOnDisappearCallback = true
                onDisappearCallback?()
            }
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

    private func configureStoryboardLayout() {
        view.backgroundColor = Style.canvas
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .onDrag
        viewportBottomConstraint.isActive = false
        scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor).isActive = true
        toolDivider.backgroundColor = Style.rule
        fragmentIcon.image = UIImage(systemName: "text.quote", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12))
        fragmentIcon.tintColor = Style.muted
        fragmentIcon.accessibilityElementsHidden = true
        fragmentCaption.font = MargenTheme.TabContent.font(.caption1, weight: .semibold)
        fragmentCaption.textColor = Style.muted
        fragmentCaption.accessibilityTraits = .header
        fragmentAccentRule.backgroundColor = Style.marginal
        quoteStack.isLayoutMarginsRelativeArrangement = true
        quoteStack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 2, leading: 14, bottom: 4, trailing: 4)
        configureStoryboardToolRow()
        configureFragmentContent()
        claroPicker.selectedSegmentTintColor = Style.selection
        claroPicker.selectedSegmentIndex = 1
        configureStoryboardExplanationForm()
    }

    private func configureStoryboardToolRow() {
        let tools: [(Mode, UIButton, String)] = [
            (.hint, hintActionButton, "paragraphHelp.hint"),
            (.claro, claroActionButton, "paragraphHelp.claro"),
            (.explain, explainActionButton, "paragraphHelp.explain"),
        ]
        for (mode, button, id) in tools {
            button.contentHorizontalAlignment = .fill
            button.accessibilityIdentifier = id
            button.registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitPreferredContentSizeCategory.self]) { [weak self] (button: UIButton, _) in
                self?.configureToolButton(button, for: mode)
            }
        }
    }

    private func configureFragmentContent() {
        fragmentTextLabel.isEditable = false
        fragmentTextLabel.isScrollEnabled = false
        fragmentTextLabel.backgroundColor = .clear
        fragmentTextLabel.textContainerInset = .zero
        fragmentTextLabel.textContainer.lineFragmentPadding = 0
        fragmentTextLabel.accessibilityIdentifier = "paragraphHelp.original"
        fragmentTextLabel.isAccessibilityElement = true
        fragmentTextLabel.accessibilityLabel = "Fragmento original. " + paragraph
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 4
        fragmentTextLabel.attributedText = NSAttributedString(string: paragraph, attributes: [
            .font: MargenTheme.serif(.body), .paragraphStyle: paragraphStyle, .foregroundColor: Style.text,
        ])
        fragmentTextLabel.textContainer.lineBreakMode = .byTruncatingTail
        toggleFragmentButton.accessibilityIdentifier = "paragraphHelp.toggleFragment"
        toggleFragmentButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        toggleFragmentButton.titleLabel?.adjustsFontForContentSizeCategory = true
        toggleFragmentButton.titleLabel?.numberOfLines = 0
        toggleFragmentButton.setTitleColor(Style.marginal, for: .normal)
        toggleFragmentButton.contentHorizontalAlignment = .left
    }

    private func configureStoryboardExplanationForm() {
        explanationEditor.font = MargenTheme.TabContent.font(.body)
        explanationEditor.adjustsFontForContentSizeCategory = true
        MargenTheme.Interface.card(explanationEditor, fill: Style.inset, radius: 14)
        explanationEditor.accessibilityIdentifier = "paragraphHelp.explanation"
        explanationEditor.accessibilityLabel = "Tu explicación"
        explanationEditor.tintColor = Style.marginal
        explanationEditor.textColor = Style.text
        explanationEditor.delegate = self
        explanationEditor.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        explanationPlaceholder.text = "Tu explicación…"
        explanationPlaceholder.font = MargenTheme.TabContent.font(.body)
        explanationPlaceholder.textColor = Style.muted
        explanationPlaceholder.isAccessibilityElement = false
        explanationPlaceholder.adjustsFontForContentSizeCategory = true
        explanationPlaceholder.isUserInteractionEnabled = false
        explainSection.accessibilityIdentifier = "paragraphHelp.explanationSection"
        explanationConsentRow.spacing = 8
        explanationConsentRow.alignment = .center
        consentTarget.isAccessibilityElement = false
        consentTarget.accessibilityIdentifier = "paragraphHelp.consentTarget"
        consentToggle.onTintColor = Style.marginal
        consentToggle.accessibilityIdentifier = "paragraphHelp.consent"
        consentToggle.isAccessibilityElement = true
        consentToggle.accessibilityLabel = "Acepto enviar este fragmento y mi explicación a un servicio externo de IA."
        consentToggle.accessibilityTraits.formUnion([.button, .toggleButton])
        consentTarget.addAction(UIAction { [weak self] _ in self?.consentToggle.toggleFromUser() }, for: .touchUpInside)
        let elements: [UIView] = [consentToggle]
        explanationConsentRow.accessibilityElements = elements
        consentLabel.text = consentToggle.accessibilityLabel
        Style.Typography.style(consentLabel, as: .footnote)
        consentLabel.textColor = Style.text
        consentLabel.isAccessibilityElement = false
        submitButton.setTitle(nil, for: .normal)
        submitButton.accessibilityIdentifier = "paragraphHelp.submit"
        tooLongLabel.text = "La explicación es demasiado larga."
        tooLongLabel.font = MargenTheme.TabContent.font(.footnote)
        tooLongLabel.textColor = Style.destructiveText
        tooLongLabel.numberOfLines = 0
        tooLongLabel.adjustsFontForContentSizeCategory = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ParagraphHelpViewController, _) in
            controller.layoutExplanationConsent()
            controller.updateStoryboardEditorHeight()
        }
        updateStoryboardEditorHeight()
        layoutExplanationConsent()
    }

    private func updateStoryboardEditorHeight() {
        let height = UIFontMetrics(forTextStyle: .body).scaledValue(for: 144)
        if explanationEditorHeight.constant != height { explanationEditorHeight.constant = height }
    }

    @IBAction private func closeHelp() { dismiss(animated: true) }

    @IBAction private func selectHint() { selectTool(.hint) }
    @IBAction private func selectClaro() { selectTool(.claro) }
    @IBAction private func selectExplanation() { selectTool(.explain) }
    @IBAction private func toggleFragment() {
        showsFullFragment.toggle()
        renderSectionContent()
    }
    @IBAction private func requestHint() { requestWithConsent(.hint) }
    @IBAction private func requestClaro() { requestWithConsent(.claro) }
    @IBAction private func chooseClaroVersion() {
        showsOriginal = claroPicker.selectedSegmentIndex == 0
        renderClaroContent()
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
        let button: UIButton = mode == .hint ? hintRequestButton : claroRequestButton
        button.setTitle(nil, for: .normal)
        button.configuration = Style.action(title, symbol: symbol, fill: fill, foreground: foreground)
        button.isEnabled = activeRequest == nil
        button.accessibilityIdentifier = mode == .hint ? "paragraphHelp.requestHint" : "paragraphHelp.requestClaro"
        return button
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
        button.setTitle(nil, for: .normal)
        button.backgroundColor = .clear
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
            let source: UIButton = mode == .hint ? hintActionButton : claroActionButton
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

    @IBAction private func consentChanged() {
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

    @IBAction private func submitExplanation() {
        guard canSubmitExplanation else { return }
        perform(.explain)
    }
}

final class ExplanationConsentSwitch: UISwitch {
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
    @IBOutlet private var sectionStack: UIStackView!
    @IBOutlet var contentStack: UIStackView!
    @IBOutlet private var headline: UILabel!
    @IBOutlet private var rule: UIView!

    init(title: String) {
        super.init(frame: .zero)
        buildProgrammatic(title: title)
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    private func buildProgrammatic(title: String) {
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = MargenTheme.TabContent.font(.title3, weight: .bold)
        titleLabel.textColor = MargenTheme.Companion.text
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.accessibilityTraits = .header
        titleLabel.numberOfLines = 0
        let rows = UIStackView()
        rows.axis = .vertical
        rows.alignment = .fill
        rows.spacing = 10
        rows.translatesAutoresizingMaskIntoConstraints = false
        let divider = MargenTheme.Companion.divider()
        let stack = UIStackView(arrangedSubviews: [divider, titleLabel, rows])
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
        sectionStack = stack
        contentStack = rows
        headline = titleLabel
        rule = divider
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 10
        headline.font = MargenTheme.TabContent.font(.title3, weight: .bold)
        headline.textColor = MargenTheme.Companion.text
        headline.adjustsFontForContentSizeCategory = true
        headline.accessibilityTraits = .header
        headline.numberOfLines = 0
        rule.backgroundColor = MargenTheme.Companion.rule
    }

    func replaceContent(_ rows: [UIView]) {
        for oldRow in contentStack.arrangedSubviews where !rows.contains(where: { $0 === oldRow }) {
            contentStack.removeArrangedSubview(oldRow)
            oldRow.removeFromSuperview()
        }
        for (index, row) in rows.enumerated() {
            if contentStack.arrangedSubviews.contains(where: { $0 === row }) { continue }
            contentStack.insertArrangedSubview(row, at: min(index, contentStack.arrangedSubviews.count))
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
    @IBOutlet private var heading: UILabel!
    @IBOutlet private var subtitle: UILabel!
    @IBOutlet private var copyStack: UIStackView!
    @IBOutlet private var layout: UIStackView!
    @IBOutlet private var previewArt: UIView!
    private(set) var artwork: MargiView!
    private var artSize: CGFloat = 104
    private var illustrationFirst = false
    private var isStoryboardScene = false

    init(context: MargiContext, artSize: CGFloat = 104) {
        self.artSize = artSize
        super.init(frame: .zero)
        heading = UILabel()
        subtitle = UILabel()
        copyStack = UIStackView(arrangedSubviews: [heading, subtitle])
        artwork = MargiView(context: context)
        previewArt = artwork
        layout = UIStackView(arrangedSubviews: [copyStack, artwork])
        buildProgrammaticScene()
    }

    required init?(coder: NSCoder) {
        isStoryboardScene = true
        super.init(coder: coder)
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        if isStoryboardScene {
            (previewArt as? UIImageView)?.image = nil
            artwork = MargiView(context: .resting)
            artwork.translatesAutoresizingMaskIntoConstraints = false
            previewArt.addSubview(artwork)
            NSLayoutConstraint.activate([
                artwork.centerXAnchor.constraint(equalTo: previewArt.centerXAnchor),
                artwork.centerYAnchor.constraint(equalTo: previewArt.centerYAnchor),
                artwork.widthAnchor.constraint(equalTo: previewArt.widthAnchor),
                artwork.heightAnchor.constraint(equalTo: previewArt.heightAnchor),
            ])
            configureScene()
        }
    }

    private func buildProgrammaticScene() {
        artwork.translatesAutoresizingMaskIntoConstraints = false
        artwork.accessibilityIdentifier = "Margi.Escena"
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: artSize),
            artwork.heightAnchor.constraint(equalToConstant: artSize),
        ])
        layout.translatesAutoresizingMaskIntoConstraints = false
        addSubview(layout)
        NSLayoutConstraint.activate([
            layout.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            layout.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            layout.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            layout.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12).withFallbackPriority(),
        ])
        configureScene()
    }

    private func configureScene() {
        artwork.accessibilityIdentifier = "Margi.Escena"
        artwork.isAccessibilityElement = false
        artwork.accessibilityElementsHidden = true
        MargenTheme.Companion.Typography.style(heading, as: .title2, weight: .bold)
        heading.accessibilityTraits = .header
        MargenTheme.Companion.Typography.style(subtitle, as: .footnote)
        subtitle.textColor = MargenTheme.Companion.muted
        copyStack.axis = .vertical
        copyStack.spacing = MargenTheme.Spacing.xs
        layout.spacing = MargenTheme.Spacing.s
        layer.cornerRadius = MargenTheme.TabContent.rowRadius
        layer.cornerCurve = .continuous
        establishAxis()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (scene: MargiSectionScene, _) in
            scene.establishAxis()
        }
    }

    override func layoutSubviews() {
        establishAxis()
        super.layoutSubviews()
    }

    func update(
        title: String, detail: String?, context: MargiContext, fill: UIColor,
        accent: UIColor? = nil, artworkFirst: Bool = false,
        detailStyle: UIFont.TextStyle = .footnote
    ) {
        heading.text = title
        heading.textColor = accent ?? MargenTheme.Companion.text
        subtitle.text = detail
        MargenTheme.Companion.Typography.style(subtitle, as: detailStyle, weight: detailStyle == .footnote ? .regular : .bold)
        subtitle.textColor = detailStyle == .footnote ? MargenTheme.Companion.muted : (accent ?? MargenTheme.Companion.text)
        subtitle.isHidden = detail == nil
        backgroundColor = fill
        artwork.setContext(context)
        if illustrationFirst != artworkFirst {
            illustrationFirst = artworkFirst
            layout.removeArrangedSubview(previewArt)
            layout.insertArrangedSubview(previewArt, at: artworkFirst ? 0 : layout.arrangedSubviews.count)
        }
    }

    private func establishAxis() {
        guard let layout else { return }
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (bounds.width > 0 && bounds.width < artSize + 160)
        let axis: NSLayoutConstraint.Axis = vertical ? .vertical : .horizontal
        let alignment: UIStackView.Alignment = vertical ? .leading : .center
        if layout.axis != axis { layout.axis = axis }
        if layout.alignment != alignment { layout.alignment = alignment }
    }
}
