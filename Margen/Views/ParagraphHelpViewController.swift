import Combine
import UIKit

/// **Ayuda del fragmento**: a compact sheet for the selected reading block
/// with **Pista**, **Claro**, and optional **Explícalo tú** near the top. It
/// expands when a choice or the explanation editor needs room, always shows
/// the original, and sends the fragment only after explicit consent.
final class ParagraphHelpViewController: UIViewController {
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

    // Views
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let fragmentTextLabel = UITextView()
    private let toggleFragmentButton = UIButton(type: .system)
    private let quickActions = UIStackView()
    private let hintActionButton = UIButton(type: .system)
    private let claroActionButton = UIButton(type: .system)
    private let explainActionButton = UIButton(type: .system)
    private let hintSection = HelpSectionView(title: "Pista")
    private let claroSection = HelpSectionView(title: "Claro")
    private let explainSection = HelpSectionView(title: "Explícalo tú")
    private let editorContainer = UIView()
    private let explanationEditor = UITextView()
    private let explanationPlaceholder = UILabel()
    private let consentToggle = UISwitch()
    private let consentLabel = UILabel()
    private let submitButton = UIButton(type: .system)
    private let tooLongLabel = UILabel()
    private let feedbackStack = UIStackView()
    private let claroPicker = UISegmentedControl(items: ["Original", "Claro"])

    private var lastViewportHeight: CGFloat = 0

    init(paragraph: String, client: ReaderAPI) {
        self.paragraph = paragraph
        self.client = client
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
        MargenTheme.Interface.styleNavigation(navigationItem)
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
        let available = quickActions.bounds.width
        let required = max(hintActionButton.intrinsicContentSize.width, claroActionButton.intrinsicContentSize.width)
        let stackActions = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (available > 0 && available < 2 * required + quickActions.spacing)
        let axis: NSLayoutConstraint.Axis = stackActions ? .vertical : .horizontal
        if quickActions.axis != axis {
            quickActions.axis = axis
            quickActions.distribution = stackActions ? .fill : .fillEqually
        }

        let height = scrollView.bounds.height
        if height < lastViewportHeight, explanationEditor.isFirstResponder {
            let frame = explanationEditor.convert(explanationEditor.bounds, to: scrollView)
            scrollView.scrollRectToVisible(frame.insetBy(dx: 0, dy: -8), animated: false)
        }
        lastViewportHeight = height
    }

    // MARK: - Layout

    private func buildLayout() {
        view.backgroundColor = MargenTheme.TabContent.canvas

        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .onDrag
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.l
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
            icon("text.quote", 12, .secondaryLabel),
            headerLabel("Fragmento seleccionado", style: .caption1, weight: .semibold, color: .secondaryLabel),
        ])
        kicker.axis = .horizontal
        kicker.spacing = 6
        kicker.alignment = .center

        fragmentTextLabel.isEditable = false
        fragmentTextLabel.isScrollEnabled = false
        fragmentTextLabel.backgroundColor = .clear
        fragmentTextLabel.textContainerInset = .zero
        fragmentTextLabel.textContainer.lineFragmentPadding = 0
        fragmentTextLabel.isAccessibilityElement = true
        fragmentTextLabel.accessibilityTraits = .header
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
                .foregroundColor: UIColor.label,
            ]
        )
        fragmentTextLabel.textContainer.maximumNumberOfLines = 3
        fragmentTextLabel.textContainer.lineBreakMode = .byTruncatingTail

        toggleFragmentButton.setTitle("Ver el fragmento completo", for: .normal)
        toggleFragmentButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote)
        toggleFragmentButton.setTitleColor(MargenTheme.TabContent.accentText, for: .normal)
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
        section.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 8, trailing: 16)
        MargenTheme.Interface.card(section, fill: MargenTheme.Interface.selection)
        contentStack.addArrangedSubview(section)
    }

    private func buildActionRow() {
        let palette = MargenTheme.TabContent.self
        hintActionButton.configuration = MargenTheme.Interface.action(
            "Pista", symbol: "lightbulb", fill: palette.peach, foreground: palette.ink
        )
        claroActionButton.configuration = MargenTheme.Interface.action(
            "Claro", symbol: "text.append", fill: palette.lavender, foreground: palette.ink
        )
        explainActionButton.configuration = MargenTheme.Interface.action(
            "Explícalo tú", symbol: "square.and.pencil", fill: palette.rose, foreground: palette.ink
        )
        quickActions.distribution = .fillEqually
        quickActions.spacing = 8
        quickActions.addArrangedSubview(hintActionButton)
        quickActions.addArrangedSubview(claroActionButton)
        for button in [hintActionButton, claroActionButton, explainActionButton] {
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        }

        hintActionButton.addAction(UIAction { [weak self] _ in self?.requestWithConsent(.hint) }, for: .primaryActionTriggered)
        claroActionButton.addAction(UIAction { [weak self] _ in self?.requestWithConsent(.claro) }, for: .primaryActionTriggered)
        explainActionButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.sheetPresentationController?.animateChanges {
                self.sheetPresentationController?.selectedDetentIdentifier = .large
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.scrollToSection(self?.explainSection)
            }
        }, for: .primaryActionTriggered)

        let actions = UIStackView(arrangedSubviews: [quickActions, explainActionButton])
        actions.axis = .vertical
        actions.spacing = 8
        contentStack.addArrangedSubview(actions)
    }

    private func buildHintSection() {
        contentStack.addArrangedSubview(hintSection)
        contentStack.addArrangedSubview(divider())
        renderHintContent()
    }

    private func buildClaroSection() {
        claroPicker.selectedSegmentTintColor = MargenTheme.Interface.selection
        claroPicker.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        claroPicker.selectedSegmentIndex = 1
        claroPicker.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.showsOriginal = self.claroPicker.selectedSegmentIndex == 0
            self.renderClaroContent()
        }, for: .valueChanged)
        contentStack.addArrangedSubview(claroSection)
        contentStack.addArrangedSubview(divider())
        renderClaroContent()
    }

    private func buildExplainSection() {
        buildExplanationEditor()
        consentToggle.onTintColor = MargenTheme.TabContent.accentText
        consentToggle.accessibilityLabel = "Acepto enviar este fragmento y mi explicación a un servicio externo de IA."
        consentToggle.addTarget(self, action: #selector(consentChanged), for: .valueChanged)
        submitButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        submitButton.addTarget(self, action: #selector(submitExplanation), for: .primaryActionTriggered)
        contentStack.addArrangedSubview(explainSection)
        renderExplainContent()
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
    }

    private func renderHintContent() {
        var rows: [UIView] = []
        if let hint {
            rows.append(generatedLabel("Pista generada por IA"))
            rows.append(selectableBody(hint))
        } else if loadingMode != .hint {
            rows.append(noteLabel("Recibe una pista breve sobre qué idea o relación buscar en este fragmento."))
        }
        if loadingMode == .hint {
            rows.append(loadingRow("Preparando una pista…"))
        }
        if errorMode == .hint {
            rows.append(errorRow { [weak self] in self?.requestWithConsent(.hint) })
        }
        hintSection.replaceContent(rows)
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
        } else if loadingMode != .claro {
            claroPicker.isHidden = true
            rows.append(noteLabel("Una versión más sencilla del fragmento, con el original siempre disponible."))
        }
        if loadingMode == .claro {
            rows.append(loadingRow("Preparando Claro…"))
        }
        if errorMode == .claro {
            rows.append(errorRow { [weak self] in self?.requestWithConsent(.claro) })
        }
        claroSection.replaceContent(rows)
    }

    private func buildExplanationEditor() {
        explanationEditor.font = MargenTheme.TabContent.font(.body)
        explanationEditor.adjustsFontForContentSizeCategory = true
        MargenTheme.Interface.card(explanationEditor, fill: MargenTheme.TabContent.raisedSurface, radius: 14)
        explanationEditor.accessibilityIdentifier = "paragraphHelp.explanation"
        explanationEditor.accessibilityLabel = "Tu explicación"
        explanationEditor.tintColor = MargenTheme.TabContent.accentText
        explanationEditor.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        explanationEditor.translatesAutoresizingMaskIntoConstraints = false
        explanationEditor.delegate = self
        explanationEditor.heightAnchor.constraint(
            equalToConstant: UIFontMetrics(forTextStyle: .body).scaledValue(for: 144)
        ).isActive = true

        explanationPlaceholder.text = "Tu explicación…"
        explanationPlaceholder.font = MargenTheme.TabContent.font(.body)
        explanationPlaceholder.textColor = .secondaryLabel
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
            "Escribe con tus palabras lo que entendiste. La IA comparará tu explicación con el fragmento y citará el original. No hay calificación.",
            style: .footnote
        ))

        if explanationEditor.text != explanation { explanationEditor.text = explanation }
        rows.append(editorContainer)

        consentLabel.text = "Acepto enviar este fragmento y mi explicación a un servicio externo de IA."
        consentLabel.font = MargenTheme.TabContent.font(.footnote)
        consentLabel.numberOfLines = 0
        consentLabel.adjustsFontForContentSizeCategory = true

        consentLabel.isAccessibilityElement = false
        let consentRow = UIStackView(arrangedSubviews: [consentToggle, consentLabel])
        consentRow.axis = .horizontal
        consentRow.alignment = .top
        consentRow.spacing = 8
        rows.append(consentRow)

        if let feedback {
            rows.append(feedbackView(feedback))
        } else {
            submitButton.configuration = MargenTheme.Interface.action(
                errorMode == .explain ? "Reintentar explicación" : "Revisar mi explicación",
                symbol: "checkmark"
            )
            let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
            submitButton.isEnabled = !trimmed.isEmpty && consentsToExplanation && activeRequest == nil
            rows.append(submitButton)
            if explanation.count > ReaderAPI.maxExplanationCharacters {
                tooLongLabel.text = "La explicación es demasiado larga."
                tooLongLabel.font = MargenTheme.TabContent.font(.footnote)
                tooLongLabel.textColor = .systemRed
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
            stack.addArrangedSubview(headerLabel("Lo que cubriste", style: .subheadline, weight: .semibold, color: .label))
            for item in feedback.strengths {
                stack.addArrangedSubview(bulletLabel(item, symbol: "checkmark.circle"))
            }
        }
        if !feedback.gaps.isEmpty {
            stack.addArrangedSubview(headerLabel("Para revisar", style: .subheadline, weight: .semibold, color: .label))
            for item in feedback.gaps {
                stack.addArrangedSubview(bulletLabel(item, symbol: "circle.dashed"))
            }
        }
        if !feedback.citations.isEmpty {
            stack.addArrangedSubview(headerLabel("Citas del fragmento", style: .subheadline, weight: .semibold, color: .label))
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
        again.configuration = MargenTheme.Interface.action(
            "Escribir otra explicación", symbol: "square.and.pencil",
            fill: MargenTheme.TabContent.rose, foreground: MargenTheme.TabContent.ink
        )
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
        present(alert, animated: true)
    }

    private func perform(_ mode: Mode) {
        guard activeRequest == nil else { return }
        errorMessage = nil
        errorMode = nil
        loadingMode = mode
        renderSectionContent()
        activeRequest = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeRequest = nil
                self.loadingMode = nil
            }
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
                await MainActor.run { self.renderSectionContent() }
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
                self.errorMode = mode
                await MainActor.run { self.renderSectionContent() }
            }
        }
    }

    private func scrollToSection(_ section: UIView?) {
        guard let section else { return }
        let frame = section.convert(section.bounds, to: scrollView)
        scrollView.scrollRectToVisible(
            frame.insetBy(dx: 0, dy: -MargenTheme.Spacing.l),
            animated: true
        )
    }

    // MARK: - Small builders

    private func divider() -> UIView {
        let view = UIView()
        view.backgroundColor = .separator
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return view
    }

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
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func warningLabel(_ text: String, style: UIFont.TextStyle = .footnote) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(style)
        label.textColor = MargenTheme.TabContent.accentText
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let row = UIStackView(arrangedSubviews: [
            icon("exclamationmark.triangle", 12, MargenTheme.TabContent.accentText),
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
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(.caption1, weight: .semibold)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = .tertiarySystemFill
        container.layer.cornerRadius = 10
        container.layer.cornerCurve = .continuous
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
        ])
        return container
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
                .foregroundColor: UIColor.label,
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
                .foregroundColor: UIColor.label,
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
        card.backgroundColor = .tertiarySystemFill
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
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        let cancel = UIButton(type: .system)
        cancel.setTitle("Cancelar", for: .normal)
        cancel.titleLabel?.font = MargenTheme.TabContent.font(.footnote)
        cancel.setTitleColor(MargenTheme.TabContent.accentText, for: .normal)
        cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancel.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.activeRequest?.cancel()
            self.activeRequest = nil
            self.loadingMode = nil
            self.renderSectionContent()
        }, for: .primaryActionTriggered)

        let row = UIStackView(arrangedSubviews: [spinner, label, cancel])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        return row
    }

    private func errorRow(_ retry: (() -> Void)?) -> UIView {
        let label = UILabel()
        label.text = errorMessage ?? "No se pudo completar la solicitud."
        label.font = MargenTheme.TabContent.font(.footnote)
        label.textColor = .systemRed
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let iconView = icon("exclamationmark.circle", 12, .systemRed)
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
            button.setTitleColor(MargenTheme.TabContent.accentText, for: .normal)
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
        // Writing needs the expanded sheet, not a compact half sheet.
        sheetPresentationController?.animateChanges {
            sheetPresentationController?.selectedDetentIdentifier = .large
        }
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
        headline.font = MargenTheme.TabContent.font(.headline)
        headline.adjustsFontForContentSizeCategory = true
        headline.accessibilityTraits = .header
        headline.numberOfLines = 0

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 10
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [headline, contentStack])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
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
    /// Keeps the 620 pt column responsive: frame width wins at 999, the cap
    /// wins at required.
    func withFallbackPriority() -> NSLayoutConstraint {
        priority = UILayoutPriority(999)
        return self
    }
}
