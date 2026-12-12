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

        var title: String {
            switch self {
            case .hint: "Pista"
            case .claro: "Claro"
            case .explain: "Explícalo tú"
            }
        }

        @MainActor var accent: UIColor {
            switch self {
            case .hint: Style.olive
            case .claro: Style.marginal
            case .explain: Style.warningText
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
    private var selectedTool: Mode?

    // Views
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let fragmentTextLabel = UITextView()
    private let toolCompanion = MargiView(context: .hint)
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
    private let consentToggle = UISwitch()
    private let consentLabel = UILabel()
    private let explanationConsentRow = UIStackView()
    private lazy var stackedConsentCopyWidth = consentLabel.widthAnchor.constraint(
        equalTo: explanationConsentRow.layoutMarginsGuide.widthAnchor
    )
    private let submitButton = UIButton(type: .system)
    private let tooLongLabel = UILabel()
    private let claroPicker = UISegmentedControl(items: ["Original", "Claro"])

    private var lastViewportHeight: CGFloat = 0

    init(paragraph: String, client: ReaderAPI, results: Results? = nil) {
        self.paragraph = paragraph
        self.client = client
        hint = results?.hint
        claro = results?.claro
        explanation = results?.explanation ?? ""
        feedback = results?.feedback
        super.init(nibName: nil, bundle: nil)
        title = "Ayuda del fragmento"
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

        // Prefer the expanded sheet when the text needs the room.
        if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
            sheetPresentationController?.selectedDetentIdentifier = .large
        }
        renderSectionContent()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed {
            activeRequest?.cancel()
            activeRequest = nil
            onDisappearCallback?()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutExplanationConsent()
        let height = scrollView.bounds.height
        if height < lastViewportHeight, explanationEditor.isFirstResponder {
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

        buildFragmentHeader()
        buildActionRow()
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

        sheetPresentationController?.prefersScrollingExpandsWhenScrolledToEdge = true
    }

    private func buildFragmentHeader() {
        let kicker = UIStackView(arrangedSubviews: [
            icon("text.quote", 12, Style.muted),
            headerLabel("Fragmento seleccionado", style: .caption1, weight: .semibold, color: Style.muted),
            toolCompanion,
        ])
        kicker.axis = .horizontal
        kicker.spacing = 6
        kicker.alignment = .center
        toolCompanion.widthAnchor.constraint(equalToConstant: 42).withFallbackPriority().isActive = true
        toolCompanion.heightAnchor.constraint(equalToConstant: 42).withFallbackPriority().isActive = true

        fragmentTextLabel.isEditable = false
        fragmentTextLabel.isScrollEnabled = false
        fragmentTextLabel.backgroundColor = .clear
        fragmentTextLabel.textContainerInset = .zero
        fragmentTextLabel.textContainer.lineFragmentPadding = 0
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
        func tool(_ mode: Mode, _ detail: String, symbol: String, button: UIButton, id: String) {
            var appearance = Style.action(mode.title, symbol: symbol, fill: .clear, foreground: Style.text)
            appearance.subtitle = detail
            appearance.subtitleLineBreakMode = .byWordWrapping
            appearance.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = Style.Typography.font(.footnote)
                attributes.foregroundColor = Style.muted
                return attributes
            }
            let accent = mode.accent
            appearance.imageColorTransformer = UIConfigurationColorTransformer { _ in accent }
            appearance.titleAlignment = .leading
            appearance.cornerStyle = .fixed
            appearance.background.cornerRadius = 7
            appearance.imagePadding = 12
            appearance.titlePadding = 3
            appearance.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 9, bottom: 9, trailing: 9)
            button.configuration = appearance
            button.contentHorizontalAlignment = .fill
            button.accessibilityIdentifier = id
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        }
        tool(.hint, "Encuentra una idea para volver al texto.", symbol: "lightbulb",
             button: hintActionButton, id: "paragraphHelp.hint")
        tool(.claro, "Compara el original con una versión más sencilla.", symbol: "text.alignleft",
             button: claroActionButton, id: "paragraphHelp.claro")
        tool(.explain, "Escribe tu interpretación y contrástala con el original.", symbol: "square.and.pencil",
             button: explainActionButton, id: "paragraphHelp.explain")

        hintActionButton.addAction(UIAction { [weak self] _ in self?.requestWithConsent(.hint) }, for: .primaryActionTriggered)
        claroActionButton.addAction(UIAction { [weak self] _ in self?.requestWithConsent(.claro) }, for: .primaryActionTriggered)
        explainActionButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.selectedTool = .explain
            self.renderActionRow()
            self.expandForEditor()
            self.scrollToSection(self.explainSection)
        }, for: .primaryActionTriggered)

        let actions = UIStackView(arrangedSubviews: [
            hintActionButton, Style.divider(), claroActionButton, Style.divider(), explainActionButton,
        ])
        actions.axis = .vertical
        actions.spacing = 3
        contentStack.addArrangedSubview(actions)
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
        consentToggle.onTintColor = Style.marginal
        consentToggle.accessibilityIdentifier = "paragraphHelp.consent"
        consentToggle.accessibilityLabel = "Acepto enviar este fragmento y mi explicación a un servicio externo de IA."
        consentToggle.addTarget(self, action: #selector(consentChanged), for: .valueChanged)
        consentToggle.setContentHuggingPriority(.required, for: .horizontal)
        consentToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        consentLabel.text = consentToggle.accessibilityLabel
        Style.Typography.style(consentLabel, as: .footnote)
        consentLabel.textColor = Style.text
        consentLabel.isAccessibilityElement = false
        explanationConsentRow.spacing = 8
        explanationConsentRow.alignment = .center
        explanationConsentRow.insetsLayoutMarginsFromSafeArea = false
        explanationConsentRow.isLayoutMarginsRelativeArrangement = true
        explanationConsentRow.addArrangedSubview(consentLabel)
        explanationConsentRow.addArrangedSubview(consentToggle)
        layoutExplanationConsent()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ParagraphHelpViewController, _) in
            controller.layoutExplanationConsent()
        }
        submitButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        submitButton.accessibilityIdentifier = "paragraphHelp.submit"
        submitButton.addTarget(self, action: #selector(submitExplanation), for: .primaryActionTriggered)
        contentStack.addArrangedSubview(explainSection)
        renderExplainContent()
    }

    private func layoutExplanationConsent() {
        // UIKit positions the switch by its alignment rect. Keep its full
        // frame inside the row, as on the separate Repaso consent screen.
        let alignment = CGRect(origin: .zero, size: consentToggle.intrinsicContentSize)
        let frame = consentToggle.frame(forAlignmentRect: alignment)
        let horizontal = max(0, alignment.minX - frame.minX, frame.maxX - alignment.maxX)
        let vertical = max(0, alignment.minY - frame.minY, frame.maxY - alignment.maxY)
        let margins = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if explanationConsentRow.layoutMargins != margins {
            explanationConsentRow.layoutMargins = margins
        }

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
        let busy = activeRequest != nil
        hintActionButton.configuration?.title = hint == nil ? "Pista" : "Otra pista"
        claroActionButton.configuration?.title = claro == nil ? "Claro" : "Otro Claro"
        hintActionButton.isEnabled = !busy
        claroActionButton.isEnabled = !busy
        for (mode, button) in [(Mode.hint, hintActionButton), (.claro, claroActionButton), (.explain, explainActionButton)] {
            let selected = mode == selectedTool
            button.configuration?.baseBackgroundColor = selected ? Style.inset : .clear
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
        let mode = loadingMode ?? selectedTool ?? .hint
        let showsResponse = switch mode {
        case .hint: hint != nil
        case .claro: claro != nil
        case .explain: feedback != nil
        }
        toolCompanion.isHidden = showsResponse && loadingMode == nil
        if !toolCompanion.isHidden {
            toolCompanion.setContext(mode.companion, animated: view.window != nil)
        }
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
        hintSection.replaceContent(rows)
        hintSection.isHidden = rows.isEmpty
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
        claroSection.replaceContent(rows)
        claroSection.isHidden = rows.isEmpty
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
                symbol: "checkmark"
            )
            let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
            submitButton.isEnabled = !trimmed.isEmpty && consentsToExplanation && activeRequest == nil
            rows.append(submitButton)
            if explanation.count > ReaderAPI.maxExplanationCharacters {
                tooLongLabel.text = "La explicación es demasiado larga."
                tooLongLabel.font = MargenTheme.TabContent.font(.footnote)
                tooLongLabel.textColor = Style.destructiveText
                tooLongLabel.numberOfLines = 0
                tooLongLabel.adjustsFontForContentSizeCategory = true
                rows.append(tooLongLabel)
            }
        }

        if loadingMode == .explain {
            rows.append(loadingRow("Comparando tu explicación…"))
        }
        if errorMode == .explain {
            rows.append(errorRow(nil))
        }
        explainSection.replaceContent(rows)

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
        renderActionRow()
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
        activeRequest = Task { [weak self] in
            guard let self else { return }
            do {
                switch mode {
                case .claro:
                    let result = try await self.client.clarify(self.paragraph)
                    try Task.checkCancellation()
                    self.claro = result
                    self.showsOriginal = false
                case .hint:
                    let result = try await self.client.hint(self.paragraph)
                    try Task.checkCancellation()
                    self.hint = result
                case .explain:
                    let result = try await self.client.explain(
                        paragraph: self.paragraph,
                        explanation: self.explanation
                    )
                    try Task.checkCancellation()
                    self.feedback = result
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.errorMode = mode
            }
            guard !Task.isCancelled else { return }
            self.activeRequest = nil
            self.loadingMode = nil
            self.renderSectionContent()
        }
        renderSectionContent()
        if mode == .hint { scrollToSection(hintSection) }
        if mode == .claro { scrollToSection(claroSection) }
    }

    private func expandForEditor() {
        guard let sheet = navigationController?.sheetPresentationController ?? sheetPresentationController else { return }
        if UIAccessibility.isReduceMotionEnabled {
            sheet.selectedDetentIdentifier = .large
        } else {
            sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
        }
    }

    private func scrollToSection(_ section: UIView?) {
        guard let section else { return }
        view.layoutIfNeeded()
        let frame = section.convert(CGRect(x: 0, y: 0, width: section.bounds.width, height: 64), to: scrollView)
        scrollView.scrollRectToVisible(
            frame.insetBy(dx: 0, dy: -12), animated: !UIAccessibility.isReduceMotionEnabled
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
        renderSectionContent()
    }

    @objc private func submitExplanation() {
        guard consentsToExplanation, activeRequest == nil else { return }
        perform(.explain)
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
        let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        submitButton.isEnabled = !trimmed.isEmpty && consentsToExplanation && activeRequest == nil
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
