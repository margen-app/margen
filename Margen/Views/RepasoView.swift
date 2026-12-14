import Combine
import CoreData
import UIKit

private typealias ReviewStyle = MargenTheme.Companion

/// Native UIKit implementation of the **Repaso** flow. It reuses
/// `RepasoViewModel` (persistence and validation included) unchanged and
/// mirrors its published phases into UIKit screens: choose a section, explicit
/// consent, generation, quiz, and results with citations.
final class RepasoViewController: UIViewController {
    private let context: NSManagedObjectContext
    private let documentID: UUID
    private let client: ReaderAPI
    private let currentParagraphID: UUID?
    private let initialSessionID: UUID?
    private let showsCloseButton: Bool
    private let usesCompanionResults: Bool
    private var justCompletedReview = false
    private let onOpenCitation: (UUID) -> Void
    private let analytics: AnalyticsService?

    private let model = RepasoViewModel()
    private var cancellables = Set<AnyCancellable>()

    private var didStart = false
    private var renderScheduled = false

    private var chooseScreen: ChooseScreen?
    private var consentScreen: ConsentScreen?
    private var quizScreen: QuizScreen?
    private var currentScreen: UIView?

    init(
        context: NSManagedObjectContext,
        documentID: UUID,
        client: ReaderAPI,
        currentParagraphID: UUID?,
        initialSessionID: UUID? = nil,
        showsCloseButton: Bool = true,
        usesCompanionResults: Bool = false,
        analytics: AnalyticsService? = nil,
        onOpenCitation: @escaping (UUID) -> Void
    ) {
        self.context = context
        self.documentID = documentID
        self.client = client
        self.currentParagraphID = currentParagraphID
        self.initialSessionID = initialSessionID
        self.showsCloseButton = showsCloseButton
        self.usesCompanionResults = usesCompanionResults
        self.analytics = analytics
        self.onOpenCitation = onOpenCitation
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported.")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Repaso"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = ReviewStyle.canvas
        view.tintColor = ReviewStyle.marginal
        ReviewStyle.styleNavigation(navigationItem)
        model.analytics = analytics
        updateBarButtons()

        // @Published changes are announced before the values mutate, so the
        // render is deferred one main-queue turn and coalesced.
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleRender() }
            .store(in: &cancellables)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        guard !didStart else { return }
        didStart = true
        model.start(
            context: context,
            documentID: documentID,
            currentParagraphID: currentParagraphID,
            client: client
        )
        if let initialSessionID {
            model.openSession(id: initialSessionID)
        }
        scheduleRender()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        model.saveDraftAnswers()
        model.cancelGeneration()
    }

    // MARK: - Rendering

    private func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.renderScheduled = false
            self.render()
        }
    }

    private func render() {
        updateBarButtons()
        switch model.phase {
        case .choose:
            if let chooseScreen {
                chooseScreen.update(model)
            } else {
                let screen = ChooseScreen()
                screen.onSelectSection = { [weak self] section in
                    self?.model.prepare(section)
                }
                screen.onOpenSession = { [weak self] session in
                    self?.model.open(session)
                }
                screen.update(model)
                install(screen)
            }
        case .consent:
            if let consentScreen {
                consentScreen.update(model)
            } else {
                let screen = ConsentScreen()
                screen.onToggleConsent = { [weak self] value in
                    self?.model.consentGiven = value
                }
                screen.onGenerate = { [weak self] in
                    self?.model.generate()
                }
                screen.onBackToSections = { [weak self] in
                    self?.model.backToSections()
                }
                screen.update(model)
                install(screen)
            }
        case .generating:
            if !(currentScreen is GeneratingScreen) {
                let screen = GeneratingScreen()
                screen.onCancel = { [weak self] in
                    self?.model.cancelGeneration()
                }
                install(screen)
            }
        case .quiz:
            if let quizScreen {
                quizScreen.update(model)
            } else {
                let screen = QuizScreen()
                screen.onSelectAnswer = { [weak self] questionIndex, optionIndex in
                    self?.model.answers[questionIndex] = optionIndex
                }
                screen.onSubmit = { [weak self] in
                    guard let self else { return }
                    self.model.submit()
                    self.justCompletedReview = self.model.phase == .results
                }
                screen.update(model)
                install(screen)
            }
        case .results:
            if !(currentScreen is ResultsScreen) {
                let screen = ResultsScreen(
                    onOpenCitation: { [weak self] paragraphID in
                        self?.onOpenCitation(paragraphID)
                    },
                    onRetry: { [weak self] in
                        self?.model.retryQuestions()
                    }
                )
                screen.update(model, showsCompanion: usesCompanionResults)
                install(screen)
                if justCompletedReview { screen.revealCompanion() }
                justCompletedReview = false
            }
        }
    }

    private func install(_ screen: UIView) {
        currentScreen?.removeFromSuperview()
        currentScreen = screen
        screen.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(screen)
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: view.topAnchor),
            screen.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            screen.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        chooseScreen = screen as? ChooseScreen
        consentScreen = screen as? ConsentScreen
        quizScreen = screen as? QuizScreen
    }

    // MARK: - Bar buttons

    private func updateBarButtons() {
        navigationItem.leftBarButtonItem = showsCloseButton
            ? UIBarButtonItem(title: "Cerrar", style: .plain, target: self, action: #selector(closeTapped))
            : nil
        navigationItem.rightBarButtonItem = model.phase == .choose
            ? nil
            : UIBarButtonItem(title: "Nuevo", style: .plain, target: self, action: #selector(newTapped))
    }

    /// The former `\.dismiss` environment action: pops when pushed onto a
    /// navigation stack, dismisses when presented modally.
    @objc private func closeTapped() {
        if let navigationController, navigationController.viewControllers.first !== self {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    @objc private func newTapped() {
        model.reset()
    }
}

// MARK: - Choose a section

private final class ChooseScreen: RepasoScrollScreen {
    var onSelectSection: ((DocumentSection) -> Void)?
    var onOpenSession: ((ReviewSession) -> Void)?

    init() {
        super.init(spacing: 20, verticalInset: 22, horizontalInset: 22)
    }

    func update(_ model: RepasoViewModel) {
        for view in contentStack.arrangedSubviews {
            view.removeFromSuperview()
        }

        let introduction = MargiSectionScene(context: .reviewPreparation)
        introduction.update(
            title: "Elige una sección", detail: model.documentTitleForDisplay,
            context: .reviewPreparation, fill: ReviewStyle.learningFill, accent: ReviewStyle.learningText
        )
        contentStack.addArrangedSubview(introduction)
        contentStack.addArrangedSubview(makeNote(
            "Elige una sección que ya leíste. Se enviarán solo sus párrafos a un servicio externo de IA para generar tres preguntas. El repaso y tus respuestas se guardan en este iPhone."
        ))

        if let error = model.errorMessage {
            contentStack.addArrangedSubview(makeErrorRow(error))
        }

        if model.readableSections.isEmpty {
            contentStack.addArrangedSubview(makeEmptyState(
                title: "Aún no hay una sección leída",
                description: "Lee un tramo del documento y vuelve a Repaso."
            ))
        } else {
            contentStack.addArrangedSubview(makeHeader("Secciones leídas"))
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 4
            for section in model.readableSections {
                let row = rowButton(
                    title: section.title,
                    subtitle: sectionTitleDetail(section, model),
                    chevron: true,
                    featured: section.index == model.currentSectionIndex,
                    action: { [weak self] in
                        self?.onSelectSection?(section)
                    }
                )
                list.addArrangedSubview(ReviewStyle.divider())
                list.addArrangedSubview(row)
            }
            contentStack.addArrangedSubview(list)
        }

        if !model.savedSessions.isEmpty {
            contentStack.addArrangedSubview(ReviewStyle.divider())
            contentStack.addArrangedSubview(makeHeader("Repasos guardados"))
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 4
            for session in model.savedSessions {
                list.addArrangedSubview(ReviewStyle.divider())
                list.addArrangedSubview(rowButton(
                    title: session.sectionTitle,
                    subtitle: sessionDetail(session),
                    chevron: true,
                    action: { [weak self] in
                        self?.onOpenSession?(session)
                    }
                ))
            }
            contentStack.addArrangedSubview(list)
        }
    }

    private func sectionTitleDetail(_ section: DocumentSection, _ model: RepasoViewModel) -> String {
        if section.index == model.currentSectionIndex {
            return "Incluye solo los párrafos que ya leíste"
        }
        return "Sección leída"
    }

    private func sessionDetail(_ session: ReviewSession) -> String {
        let date = session.createdAt.formatted(date: .abbreviated, time: .shortened)
        if session.isCompleted {
            return "\(date) · \(session.score) de \(session.questions.count)"
        }
        return "\(date) · Sin completar"
    }
}

// MARK: - Consent

private final class ConsentScreen: RepasoScrollScreen {
    var onToggleConsent: ((Bool) -> Void)?
    var onGenerate: (() -> Void)?
    var onBackToSections: (() -> Void)?

    private let introduction = MargiSectionScene(context: .reviewPreparation)
    private let sectionTitleLabel = UILabel()
    private let countLabel = UILabel()
    private let disclosureButton = UIButton(type: .system)
    private let paragraphsStack = UIStackView()
    private let problemRow = makeErrorRowView(color: ReviewStyle.warningText)
    private let consentSwitch = UISwitch()
    private let consentLabel = UILabel()
    private let toggleRow = UIStackView()
    private lazy var stackedConsentLabelWidth = consentLabel.widthAnchor.constraint(
        equalTo: toggleRow.layoutMarginsGuide.widthAnchor
    )
    private let errorRow = makeErrorRowView(color: ReviewStyle.destructiveText)
    private let generateButton = UIButton(type: .system)
    private var showsSectionText = false

    init() {
        super.init(spacing: 16, verticalInset: 22, horizontalInset: 22)
        setup()
    }

    private func setup() {
        contentStack.addArrangedSubview(introduction)
        sectionTitleLabel.font = scaledFont(.title3, weight: .semibold)
        sectionTitleLabel.textColor = ReviewStyle.text
        sectionTitleLabel.adjustsFontForContentSizeCategory = true
        sectionTitleLabel.accessibilityTraits = .header
        sectionTitleLabel.numberOfLines = 0
        contentStack.addArrangedSubview(sectionTitleLabel)

        countLabel.font = scaledFont(.footnote)
        countLabel.textColor = ReviewStyle.muted
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.numberOfLines = 0
        contentStack.addArrangedSubview(countLabel)

        var disclosureConfiguration = UIButton.Configuration.plain()
        disclosureConfiguration.title = "Ver el texto que se enviará"
        disclosureConfiguration.baseForegroundColor = ReviewStyle.marginal
        disclosureConfiguration.image = UIImage(systemName: "chevron.right")
        disclosureConfiguration.imagePlacement = .trailing
        disclosureConfiguration.imagePadding = 6
        disclosureConfiguration.contentInsets = .zero
        disclosureButton.configuration = disclosureConfiguration
        disclosureButton.contentHorizontalAlignment = .leading
        disclosureButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        disclosureButton.addAction(UIAction { [weak self] _ in
            self?.toggleDisclosure()
        }, for: .primaryActionTriggered)
        contentStack.addArrangedSubview(disclosureButton)

        paragraphsStack.axis = .vertical
        paragraphsStack.alignment = .fill
        paragraphsStack.spacing = 10
        paragraphsStack.isHidden = true
        contentStack.addArrangedSubview(paragraphsStack)

        problemRow.isHidden = true
        contentStack.addArrangedSubview(problemRow)

        consentLabel.text = "Acepto enviar esta sección a un servicio externo de IA y guardar el repaso en este iPhone."
        consentLabel.font = scaledFont(.footnote)
        consentLabel.textColor = ReviewStyle.text
        consentLabel.adjustsFontForContentSizeCategory = true
        consentLabel.numberOfLines = 0
        consentLabel.lineBreakMode = .byWordWrapping
        consentLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        consentSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        consentSwitch.setContentHuggingPriority(.required, for: .horizontal)
        toggleRow.addArrangedSubview(consentLabel)
        toggleRow.addArrangedSubview(consentSwitch)
        toggleRow.axis = .horizontal
        toggleRow.alignment = .center
        toggleRow.spacing = 12
        toggleRow.insetsLayoutMarginsFromSafeArea = false
        toggleRow.isLayoutMarginsRelativeArrangement = true
        contentStack.addArrangedSubview(toggleRow)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: ConsentScreen, _) in
            screen.setNeedsLayout()
        }

        consentSwitch.onTintColor = ReviewStyle.marginal
        consentSwitch.accessibilityIdentifier = "Repaso.Consentimiento.Control"
        consentSwitch.accessibilityLabel = consentLabel.text
        consentLabel.isAccessibilityElement = false
        consentSwitch.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onToggleConsent?(consentSwitch.isOn)
        }, for: .valueChanged)

        errorRow.isHidden = true
        contentStack.addArrangedSubview(errorRow)

        generateButton.configuration = ReviewStyle.action(
            "Generar 3 preguntas", symbol: "sparkles"
        )
        generateButton.translatesAutoresizingMaskIntoConstraints = false
        generateButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        generateButton.addAction(UIAction { [weak self] _ in
            self?.onGenerate?()
        }, for: .primaryActionTriggered)
        contentStack.addArrangedSubview(generateButton)

        contentStack.addArrangedSubview(borderedButton(title: "Elegir otra sección") { [weak self] in
            self?.onBackToSections?()
        })
    }

    override func layoutSubviews() {
        // Stack constraints position the alignment rect. Reserve room in the
        // row for any part of the native control frame that extends beyond it.
        let alignment = CGRect(origin: .zero, size: consentSwitch.intrinsicContentSize)
        let frame = consentSwitch.frame(forAlignmentRect: alignment)
        let horizontal = max(0, alignment.minX - frame.minX, frame.maxX - alignment.maxX)
        let vertical = max(0, alignment.minY - frame.minY, frame.maxY - alignment.maxY)
        let margins = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if toggleRow.layoutMargins != margins {
            toggleRow.layoutMargins = margins
        }

        let stacked = (bounds.width > 0 && bounds.width < 375)
            || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if stacked && toggleRow.axis == .horizontal {
            toggleRow.axis = .vertical
            toggleRow.alignment = .leading
            stackedConsentLabelWidth.isActive = true
        } else if !stacked && toggleRow.axis == .vertical {
            stackedConsentLabelWidth.isActive = false
            toggleRow.axis = .horizontal
            toggleRow.alignment = .center
        }
        super.layoutSubviews()
    }

    private func toggleDisclosure() {
        showsSectionText.toggle()
        paragraphsStack.isHidden = !showsSectionText
        var configuration = disclosureButton.configuration ?? .plain()
        configuration.image = UIImage(systemName: showsSectionText ? "chevron.down" : "chevron.right")
        disclosureButton.configuration = configuration
    }

    func update(_ model: RepasoViewModel) {
        introduction.update(
            title: "Antes de empezar", detail: model.documentTitleForDisplay,
            context: .reviewPreparation, fill: ReviewStyle.learningFill, accent: ReviewStyle.learningText
        )
        sectionTitleLabel.text = model.selectedSection.map { ReviewStyle.displaySectionTitle($0.title) }
        sectionTitleLabel.isHidden = model.selectedSection == nil
        countLabel.text = "Se enviarán \(model.sectionParagraphCount) párrafos (\(model.sectionCharacterCount) caracteres) de esta sección. Es una solicitud distinta de la ayuda por párrafo."

        for view in paragraphsStack.arrangedSubviews {
            view.removeFromSuperview()
        }
        for paragraph in model.sectionParagraphs {
            let label = UILabel()
            label.text = paragraph.text
            label.font = scaledFont(.caption1, design: .serif)
            label.numberOfLines = 0
            paragraphsStack.addArrangedSubview(label)
        }

        problemRow.setText(model.sectionProblem)
        problemRow.isHidden = model.sectionProblem == nil

        consentSwitch.isEnabled = model.sectionProblem == nil
        consentSwitch.isOn = model.consentGiven

        errorRow.setText(model.errorMessage)
        errorRow.isHidden = model.errorMessage == nil

        var generateConfiguration = generateButton.configuration ?? .borderedProminent()
        generateConfiguration.title = model.errorMessage == nil
            ? "Generar 3 preguntas"
            : "Reintentar generación"
        generateConfiguration.baseBackgroundColor = model.consentGiven && model.sectionProblem == nil
            ? ReviewStyle.selection : ReviewStyle.disabledFill
        generateConfiguration.baseForegroundColor = model.consentGiven && model.sectionProblem == nil
            ? ReviewStyle.text : ReviewStyle.disabledText
        generateButton.configuration = generateConfiguration
        generateButton.isEnabled = model.consentGiven && model.sectionProblem == nil
    }
}

// MARK: - Generating

private final class GeneratingScreen: RepasoScrollScreen {
    var onCancel: (() -> Void)?

    init() {
        super.init(spacing: 16, verticalInset: 22, horizontalInset: 22)
        let scene = MargiSectionScene(context: .reviewPreparation)
        scene.update(
            title: "Preparando preguntas…",
            detail: "Solo se envía la sección elegida.",
            context: .reviewPreparation,
            fill: ReviewStyle.learningFill,
            accent: ReviewStyle.learningText
        )
        contentStack.addArrangedSubview(scene)

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.tintColor = ReviewStyle.marginal
        spinner.startAnimating()
        spinner.accessibilityLabel = "Generando tres preguntas"
        contentStack.addArrangedSubview(spinner)

        let cancelButton = UIButton(
            configuration: ReviewStyle.link("Cancelar", symbol: "xmark"),
            primaryAction: UIAction { [weak self] _ in self?.onCancel?() }
        )
        cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        contentStack.addArrangedSubview(cancelButton)
    }
}

// MARK: - Quiz

private final class QuizScreen: RepasoScrollScreen {
    var onSelectAnswer: ((Int, Int) -> Void)?
    var onSubmit: (() -> Void)?

    private var questionIDs: [UUID] = []
    private var optionButtons: [[UIButton]] = []
    private var questionPanels: [UIStackView] = []
    private var panelHeights: [NSLayoutConstraint] = []
    private var activePanelHeight: NSLayoutConstraint?
    private var currentQuestion = 0
    private var totalQuestions = 0
    private let questionContainer = UIView()
    private let counter = UILabel()
    private let progress = UIProgressView(progressViewStyle: .default)
    private let previous = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let navigation = UIStackView()
    private let submitButton = UIButton(type: .system)
    private let hintLabel = UILabel()
    private let errorRow = makeErrorRowView(color: ReviewStyle.destructiveText)
    private var incomplete = true

    init() {
        super.init(spacing: 16, verticalInset: MargenTheme.Spacing.xl, horizontalInset: MargenTheme.contentMargin)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: QuizScreen, _) in
            screen.layoutNavigation()
            for buttons in screen.optionButtons {
                for button in buttons {
                    guard let title = button.accessibilityLabel else { continue }
                    screen.styleRadio(button, title: title, selected: button.accessibilityTraits.contains(.selected))
                }
            }
        }
    }

    func update(_ model: RepasoViewModel) {
        let ids = model.questions.map(\.id)
        if ids != questionIDs { rebuild(model) }
        refresh(model)
    }

    private func rebuild(_ model: RepasoViewModel) {
        questionIDs = model.questions.map(\.id)
        currentQuestion = 0
        totalQuestions = questionIDs.count
        optionButtons.removeAll()
        activePanelHeight?.isActive = false
        questionPanels.forEach { $0.removeFromSuperview() }
        questionPanels.removeAll()
        panelHeights.removeAll()
        contentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }

        counter.font = scaledFont(.caption1, weight: .bold)
        counter.textColor = ReviewStyle.marginal
        counter.numberOfLines = 0
        counter.adjustsFontForContentSizeCategory = true
        counter.accessibilityIdentifier = "Repaso.PreguntaActiva"

        progress.progressTintColor = ReviewStyle.marginal
        progress.trackTintColor = ReviewStyle.elevated
        progress.accessibilityLabel = "Respuestas completadas"
        let section = ReviewStyle.displaySectionTitle(model.sectionTitle)
        let book = model.documentTitleForDisplay ?? section
        let detail = book == section || section.isEmpty ? book : "\(book) · \(section)"
        let metadata = UIStackView(arrangedSubviews: [counter, progress, makeNote(detail)])
        metadata.axis = .vertical
        metadata.spacing = 8

        let artwork = MargiView(context: .hint)
        artwork.widthAnchor.constraint(equalToConstant: 54).isActive = true
        artwork.heightAnchor.constraint(equalToConstant: 54).isActive = true
        let status = UIStackView(arrangedSubviews: [metadata, artwork])
        status.alignment = .center
        status.spacing = 12
        contentStack.addArrangedSubview(status)
        contentStack.addArrangedSubview(ReviewStyle.divider())

        // Each question keeps its option views and text measurements; the visible
        // page alone determines the scroll extent and accessibility order.
        questionContainer.clipsToBounds = true
        contentStack.addArrangedSubview(questionContainer)
        for (index, question) in model.questions.enumerated() {
            let block = UIStackView()
            block.axis = .vertical
            block.spacing = 12
            block.translatesAutoresizingMaskIntoConstraints = false
            block.accessibilityIdentifier = "Repaso.Pregunta.\(index)"

            let prompt = makeHeader(question.prompt)
            prompt.font = scaledFont(.title1, weight: .bold)
            block.addArrangedSubview(prompt)

            for (optionIndex, _) in question.options.enumerated() {
                let button = makeRadioOption { [weak self] in
                    self?.onSelectAnswer?(index, optionIndex)
                }
                button.accessibilityIdentifier = "Repaso.Pregunta.\(index).Opción.\(optionIndex)"
                block.addArrangedSubview(button)
            }
            optionButtons.append(block.arrangedSubviews.compactMap { $0 as? UIButton })
            questionContainer.addSubview(block)
            NSLayoutConstraint.activate([
                block.topAnchor.constraint(equalTo: questionContainer.topAnchor),
                block.leadingAnchor.constraint(equalTo: questionContainer.leadingAnchor),
                block.trailingAnchor.constraint(equalTo: questionContainer.trailingAnchor),
            ])
            questionPanels.append(block)
            panelHeights.append(block.bottomAnchor.constraint(equalTo: questionContainer.bottomAnchor))
        }
        showCurrentQuestion()

        configureNavigation()
        contentStack.addArrangedSubview(navigation)

        submitButton.configuration = ReviewStyle.action(
            "Comprobar respuestas", symbol: "checkmark", fill: ReviewStyle.selection, foreground: ReviewStyle.text
        )
        submitButton.accessibilityIdentifier = "Repaso.Comprobar"
        contentStack.addArrangedSubview(submitButton)

        hintLabel.text = "Responde todas las preguntas para comprobar tus respuestas."
        hintLabel.font = scaledFont(.footnote)
        hintLabel.textColor = ReviewStyle.muted
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.numberOfLines = 0
        contentStack.addArrangedSubview(hintLabel)
        contentStack.addArrangedSubview(errorRow)
    }

    private func configureNavigation() {
        if navigation.arrangedSubviews.isEmpty {
            previous.configuration = ReviewStyle.action("Anterior", symbol: "chevron.backward", fill: ReviewStyle.inset, foreground: ReviewStyle.text)
            nextButton.configuration = ReviewStyle.action("Siguiente", symbol: "chevron.forward", fill: ReviewStyle.selection, foreground: ReviewStyle.text)
            nextButton.configuration?.imagePlacement = .trailing
            previous.accessibilityIdentifier = "Repaso.Anterior"
            nextButton.accessibilityIdentifier = "Repaso.Siguiente"
            for button in [previous, nextButton, submitButton] {
                button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).withFallbackPriority().isActive = true
            }
            previous.addAction(UIAction { [weak self] _ in self?.moveQuestion(by: -1) }, for: .primaryActionTriggered)
            nextButton.addAction(UIAction { [weak self] _ in self?.moveQuestion(by: 1) }, for: .primaryActionTriggered)
            submitButton.addAction(UIAction { [weak self] _ in self?.onSubmit?() }, for: .primaryActionTriggered)
            navigation.spacing = 8
            navigation.distribution = .fillEqually
            navigation.addArrangedSubview(previous)
            navigation.addArrangedSubview(nextButton)
        }
        layoutNavigation()
    }

    private func layoutNavigation() {
        navigation.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
    }

    private func refresh(_ model: RepasoViewModel) {
        for (questionIndex, buttons) in optionButtons.enumerated() {
            let question = model.questions[questionIndex]
            for (optionIndex, button) in buttons.enumerated() {
                let selected = questionIndex < model.answers.count
                    && model.answers[questionIndex] == optionIndex
                styleRadio(button, title: question.options[optionIndex], selected: selected)
            }
        }
        let answered = model.answers.compactMap { $0 }.count
        let total = model.questions.count
        incomplete = total == 0 || answered != total
        progress.progress = total > 0 ? Float(answered) / Float(total) : 0
        progress.accessibilityValue = "\(answered) de \(total)"
        errorRow.setText(model.errorMessage)
        let showsError = model.errorMessage != nil
        errorRow.isHidden = !showsError
        updateNavigation()
    }

    private func moveQuestion(by offset: Int) {
        let target = currentQuestion + offset
        guard questionPanels.indices.contains(target) else { return }
        currentQuestion = target
        showCurrentQuestion()
        updateNavigation()
        if let scroll = contentStack.superview as? UIScrollView {
            scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: false)
        }
        UIAccessibility.post(notification: .layoutChanged, argument: questionPanels[target].arrangedSubviews.first)
    }

    private func showCurrentQuestion() {
        activePanelHeight?.isActive = false
        for (index, panel) in questionPanels.enumerated() {
            let current = index == currentQuestion
            panel.isHidden = !current
            panel.accessibilityElementsHidden = !current
        }
        if panelHeights.indices.contains(currentQuestion) {
            activePanelHeight = panelHeights[currentQuestion]
            activePanelHeight?.isActive = true
        }
        counter.text = "Pregunta \(currentQuestion + 1) de \(totalQuestions)"
    }

    private func updateNavigation() {
        let canContinue = currentQuestion + 1 < totalQuestions
        previous.isHidden = currentQuestion == 0
        nextButton.isHidden = !canContinue
        navigation.isHidden = previous.isHidden && nextButton.isHidden
        submitButton.isEnabled = !incomplete
        submitButton.isHidden = canContinue && incomplete
        hintLabel.isHidden = canContinue || !incomplete
    }

    /// A selected row has a checkmark and a VoiceOver selection state.
    private func makeRadioOption(action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 12, leading: 12, bottom: 12, trailing: 12
        )
        configuration.imagePlacement = .leading
        configuration.imagePadding = 10
        configuration.titleAlignment = .leading
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.background.cornerRadius = 12
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.contentHorizontalAlignment = .leading
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    private func styleRadio(_ button: UIButton, title: String, selected: Bool) {
        let accent = ReviewStyle.marginal
        var configuration = button.configuration ?? .plain()
        configuration.image = UIImage(systemName: selected ? "checkmark.square.fill" : "square")
        configuration.baseForegroundColor = selected ? accent : ReviewStyle.muted
        configuration.background.backgroundColor = selected
            ? ReviewStyle.selection : ReviewStyle.inset
        configuration.background.strokeColor = selected ? ReviewStyle.marginal : ReviewStyle.rule
        configuration.background.strokeWidth = 1
        var attributes = AttributeContainer()
        attributes.font = ReviewStyle.Typography.font(.body, compatibleWith: traitCollection)
        attributes.foregroundColor = ReviewStyle.text
        configuration.attributedTitle = AttributedString(title, attributes: attributes)
        button.configuration = configuration
        button.isAccessibilityElement = true
        button.accessibilityLabel = title
        button.accessibilityTraits = selected ? [.button, .selected] : .button
    }
}

// MARK: - Results

private final class ResultsScreen: RepasoScrollScreen {
    private let onOpenCitation: (UUID) -> Void
    private let onRetry: () -> Void
    private weak var companionArtwork: MargiView?

    init(
        onOpenCitation: @escaping (UUID) -> Void,
        onRetry: @escaping () -> Void
    ) {
        self.onOpenCitation = onOpenCitation
        self.onRetry = onRetry
        super.init(spacing: 22, verticalInset: MargenTheme.Spacing.xl, horizontalInset: MargenTheme.contentMargin)
    }

    func update(_ model: RepasoViewModel, showsCompanion: Bool) {
        for view in contentStack.arrangedSubviews {
            view.removeFromSuperview()
        }

        let hasMistakes = model.score < model.questions.count
        let pose = MargiContext.reviewResult(hasMistakes: hasMistakes)
        let scene = MargiSectionScene(context: pose, artSize: showsCompanion ? 124 : 112)
        scene.update(
            title: "Repaso completado",
            detail: "\(model.score) de \(model.questions.count)",
            context: pose,
            fill: hasMistakes ? ReviewStyle.warningFill : ReviewStyle.successFill,
            accent: hasMistakes ? ReviewStyle.warningText : ReviewStyle.successText,
            detailStyle: .title2
        )
        scene.accessibilityIdentifier = "Repaso.Completado"
        companionArtwork = scene.artwork
        contentStack.addArrangedSubview(scene)
        let section = ReviewStyle.displaySectionTitle(model.sectionTitle)
        if !section.isEmpty { contentStack.addArrangedSubview(makeNote(section)) }
        if hasMistakes {
            contentStack.addArrangedSubview(makeNote("Estas son las ideas que puedes volver a revisar."))
        }

        for (index, question) in model.questions.enumerated() {
            let answer = index < model.answers.count ? model.answers[index] : nil
            let correct = answer == question.correctIndex

            let block = UIStackView()
            block.axis = .vertical
            block.alignment = .fill
            block.spacing = 8

            block.addArrangedSubview(ReviewStyle.divider())
            block.addArrangedSubview(iconLabel(
                correct ? "checkmark.circle.fill" : "arrow.uturn.left.circle",
                correct ? "Correcta" : "Por revisar",
                font: scaledFont(.caption1, weight: .semibold),
                color: correct ? ReviewStyle.successText : ReviewStyle.warningText
            ))

            let prompt = UILabel()
            prompt.text = question.prompt
            prompt.font = scaledFont(.headline)
            prompt.textColor = ReviewStyle.text
            prompt.adjustsFontForContentSizeCategory = true
            prompt.accessibilityTraits = .header
            prompt.numberOfLines = 0
            block.addArrangedSubview(prompt)

            if let answer, question.options.indices.contains(answer) {
                let given = UILabel()
                given.text = "Tu respuesta: \(question.options[answer])"
                given.font = scaledFont(.subheadline)
                given.textColor = ReviewStyle.muted
                given.adjustsFontForContentSizeCategory = true
                given.numberOfLines = 0
                block.addArrangedSubview(given)
            } else {
                let missing = UILabel()
                missing.text = "Sin responder"
                missing.font = scaledFont(.subheadline)
                missing.textColor = ReviewStyle.muted
                missing.adjustsFontForContentSizeCategory = true
                missing.numberOfLines = 0
                block.addArrangedSubview(missing)
            }

            if !correct {
                let correctAnswer = UILabel()
                correctAnswer.text = "Respuesta correcta: \(question.options[question.correctIndex])"
                correctAnswer.font = scaledFont(.subheadline)
                correctAnswer.textColor = ReviewStyle.text
                correctAnswer.adjustsFontForContentSizeCategory = true
                correctAnswer.numberOfLines = 0
                block.addArrangedSubview(correctAnswer)
            }

            block.addArrangedSubview(makeQuoteCard(question.sourceQuote))

            if let explanation = question.explanation, !explanation.isEmpty {
                let explanationLabel = UILabel()
                explanationLabel.text = explanation
                explanationLabel.font = scaledFont(.footnote)
                explanationLabel.textColor = ReviewStyle.muted
                explanationLabel.adjustsFontForContentSizeCategory = true
                explanationLabel.numberOfLines = 0
                block.addArrangedSubview(explanationLabel)
            }

            var citationConfiguration = UIButton.Configuration.plain()
            citationConfiguration.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right")
            citationConfiguration.imagePlacement = .leading
            citationConfiguration.imagePadding = 6
            citationConfiguration.contentInsets = .zero
            var titleAttributes = AttributeContainer()
            titleAttributes.font = scaledFont(.footnote, weight: .semibold)
            titleAttributes.foregroundColor = ReviewStyle.marginal
            citationConfiguration.attributedTitle = AttributedString("Ver párrafo", attributes: titleAttributes)
            let citationButton = UIButton(configuration: citationConfiguration, primaryAction: UIAction { [weak self] _ in
                self?.onOpenCitation(question.sourceParagraphID)
            })
            citationButton.contentHorizontalAlignment = .leading
            citationButton.translatesAutoresizingMaskIntoConstraints = false
            citationButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            block.addArrangedSubview(citationButton)

            contentStack.addArrangedSubview(block)
        }

        contentStack.addArrangedSubview(borderedButton(title: "Repetir este repaso") { [weak self] in
            self?.onRetry()
        })
    }

    func revealCompanion() {
        guard let companionArtwork else { return }
        MargenMotion.reveal(companionArtwork, from: 0.62, duration: 0.4)
    }

    private func makeQuoteCard(_ quote: String) -> UIView {
        let card = UIView()
        MargenTheme.Interface.card(card, fill: ReviewStyle.surface, radius: 6)
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: MargenTheme.Spacing.m,
            leading: MargenTheme.Spacing.m,
            bottom: MargenTheme.Spacing.m,
            trailing: MargenTheme.Spacing.m
        )

        let icon = UIImageView(image: UIImage(systemName: "text.quote"))
        icon.tintColor = ReviewStyle.olive
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        icon.contentMode = .top

        let label = UILabel()
        label.text = "“\(quote)”"
        label.font = scaledFont(.callout, design: .serif)
        label.textColor = ReviewStyle.text
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.layoutMarginsGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: card.layoutMarginsGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: card.layoutMarginsGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: card.layoutMarginsGuide.trailingAnchor),
        ])
        return card
    }
}

// MARK: - Shared UIKit helpers (file-private)

/// Scrollable single-column content, matching the former 620 pt layout with
/// per-screen insets. The column width is computed from the visible viewport
/// (`frameLayoutGuide`): the content guide's width is defined by the content
/// itself, so pinning the column to it degenerates — the equality breaks and
/// the column falls back to intrinsic text widths (narrow columns on short
/// screens, horizontally overflowing ones on long text).
private class RepasoScrollScreen: UIScrollView {
    let contentStack: UIStackView

    init(spacing: CGFloat, verticalInset: CGFloat, horizontalInset: CGFloat) {
        contentStack = UIStackView()
        super.init(frame: .zero)
        alwaysBounceVertical = true

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = spacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)

        let fillWidth = contentStack.widthAnchor.constraint(
            equalTo: frameLayoutGuide.widthAnchor,
            constant: -2 * horizontalInset
        )
        fillWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            contentLayoutGuide.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
            contentStack.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor, constant: verticalInset),
            contentStack.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor, constant: -verticalInset),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: contentLayoutGuide.leadingAnchor, constant: horizontalInset),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: contentLayoutGuide.trailingAnchor, constant: -horizontalInset),
            contentStack.centerXAnchor.constraint(equalTo: contentLayoutGuide.centerXAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 620),
            fillWidth,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported.")
    }
}

private func scaledFont(
    _ textStyle: UIFont.TextStyle,
    weight: UIFont.Weight = .regular,
    design: UIFontDescriptor.SystemDesign? = nil
) -> UIFont {
    if design == .serif { return MargenTheme.serif(textStyle, weight: weight) }
    return MargenTheme.TabContent.font(textStyle, weight: weight)
}

@MainActor
private func styleReviewCard(_ stack: UIStackView, fill: UIColor) {
    stack.isLayoutMarginsRelativeArrangement = true
    stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
    MargenTheme.Interface.card(stack, fill: fill, radius: MargenTheme.TabContent.tileRadius)
}

@MainActor
private func makeHeader(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = scaledFont(.headline)
    label.textColor = ReviewStyle.text
    label.numberOfLines = 0
    label.adjustsFontForContentSizeCategory = true
    label.accessibilityTraits = .header
    return label
}

@MainActor
private func makeNote(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = scaledFont(.footnote)
    label.textColor = ReviewStyle.muted
    label.numberOfLines = 0
    label.adjustsFontForContentSizeCategory = true
    return label
}

private func iconLabel(
    _ systemName: String,
    _ text: String,
    font: UIFont,
    color: UIColor
) -> UIView {
    let icon = UIImageView(image: UIImage(systemName: systemName))
    icon.tintColor = color
    icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
        pointSize: font.pointSize,
        weight: .semibold
    )
    icon.contentMode = .center

    let label = UILabel()
    label.text = text
    label.font = font
    label.textColor = color
    label.numberOfLines = 0

    let stack = UIStackView(arrangedSubviews: [icon, label])
    stack.axis = .horizontal
    stack.alignment = .center
    stack.spacing = 6
    return stack
}

@MainActor
private func makeErrorRow(_ text: String) -> ErrorRow {
    let row = makeErrorRowView(color: ReviewStyle.destructiveText)
    row.setText(text)
    return row
}

/// An icon-plus-message row that can be updated in place.
private func makeErrorRowView(color: UIColor) -> ErrorRow {
    ErrorRow(color: color)
}

private final class ErrorRow: UIView {
    private let label = UILabel()

    init(color: UIColor) {
        label.font = scaledFont(.footnote)
        label.textColor = color
        label.numberOfLines = 0
        super.init(frame: .zero)
        let icon = UIImageView(image: UIImage(systemName: "exclamationmark.circle"))
        icon.tintColor = color
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        icon.contentMode = .center
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported.")
    }

    func setText(_ text: String?) {
        label.text = text
        isHidden = text == nil
        isAccessibilityElement = text != nil
        accessibilityLabel = text
    }
}

private func makeEmptyState(title: String, description: String) -> UIView {
    let icon = UIImageView(image: UIImage(systemName: "text.book.closed"))
    icon.tintColor = .secondaryLabel
    icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 42)
    icon.contentMode = .center

    let titleLabel = UILabel()
    titleLabel.text = title
    titleLabel.font = scaledFont(.headline)
    titleLabel.textAlignment = .center
    titleLabel.numberOfLines = 0

    let descriptionLabel = UILabel()
    descriptionLabel.text = description
    descriptionLabel.font = scaledFont(.footnote)
    descriptionLabel.textColor = .secondaryLabel
    descriptionLabel.textAlignment = .center
    descriptionLabel.numberOfLines = 0

    let stack = UIStackView(arrangedSubviews: [icon, titleLabel, descriptionLabel])
    stack.axis = .vertical
    stack.alignment = .center
    stack.spacing = MargenTheme.Spacing.m
    stack.isLayoutMarginsRelativeArrangement = true
    stack.directionalLayoutMargins = NSDirectionalEdgeInsets(
        top: MargenTheme.Spacing.xxl,
        leading: MargenTheme.Spacing.l,
        bottom: MargenTheme.Spacing.xxl,
        trailing: MargenTheme.Spacing.l
    )
    return stack
}

@MainActor
private func borderedButton(
    title: String,
    systemImage: String? = nil,
    action: @escaping () -> Void
) -> UIButton {
    let configuration = ReviewStyle.action(
        title, symbol: systemImage, fill: ReviewStyle.inset, foreground: ReviewStyle.text
    )
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}

/// A quiet list row: main title plus optional caption subtitle and trailing
/// chevron, with the former 8 pt vertical padding and 44 pt minimum height.
@MainActor
private func rowButton(
    title: String,
    subtitle: String? = nil,
    chevron: Bool = false,
    featured: Bool = false,
    action: @escaping () -> Void
) -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.contentInsets = NSDirectionalEdgeInsets(
        top: 10, leading: 12, bottom: 10, trailing: 12
    )
    configuration.background.backgroundColor = featured ? ReviewStyle.selection : .clear
    configuration.background.cornerRadius = 8
    configuration.titleAlignment = .leading
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.subtitleLineBreakMode = .byWordWrapping
    configuration.titlePadding = subtitle == nil ? 0 : 3
    if let subtitle {
        var titleAttributes = AttributeContainer()
        titleAttributes.font = scaledFont(.body)
        titleAttributes.foregroundColor = ReviewStyle.text
        configuration.attributedTitle = AttributedString(title, attributes: titleAttributes)
        var subtitleAttributes = AttributeContainer()
        subtitleAttributes.font = scaledFont(.caption1)
        subtitleAttributes.foregroundColor = ReviewStyle.muted
        configuration.attributedSubtitle = AttributedString(subtitle, attributes: subtitleAttributes)
    } else {
        configuration.title = title
    }
    configuration.baseForegroundColor = ReviewStyle.text
    if chevron {
        configuration.image = UIImage(systemName: "chevron.right")
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 8
        let indicator = ReviewStyle.muted
        configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in indicator }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            textStyle: .caption1
        )
    }
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.contentHorizontalAlignment = .fill
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}

@MainActor
final class RepasoViewModel: ObservableObject {
    enum Phase: Equatable {
        case choose
        case consent
        case generating
        case quiz
        case results
    }

    @Published private(set) var phase: Phase = .choose
    @Published private(set) var readableSections: [DocumentSection] = []
    @Published private(set) var savedSessions: [ReviewSession] = []
    @Published private(set) var selectedSection: DocumentSection?
    @Published private(set) var sectionParagraphs: [ReviewRequestParagraph] = []
    @Published private(set) var sectionProblem: String?
    @Published private(set) var sectionTitle = ""
    @Published private(set) var questions: [ReviewQuestion] = []
    @Published var answers: [Int?] = []
    @Published var consentGiven = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var currentSectionIndex = 0

    private weak var context: NSManagedObjectContext?
    private var document: ReadingDocument?
    fileprivate var documentTitleForDisplay: String? { document?.title }
    private var client: ReaderAPI?
    private var currentPosition: Int64?
    private var generationTask: Task<Void, Never>?
    private var started = false
    private var openedInitialSession = false

    /// Opt-in, aggregate-only Repaso counter. It never receives the document,
    /// section, questions, answers, citations, or score.
    var analytics: AnalyticsService?

    var sectionParagraphCount: Int { sectionParagraphs.count }
    var sectionCharacterCount: Int { sectionParagraphs.reduce(0) { $0 + $1.text.count } }
    var score: Int {
        guard questions.count == answers.count else { return 0 }
        return zip(questions, answers).reduce(0) { result, pair in
            result + (pair.1 == pair.0.correctIndex ? 1 : 0)
        }
    }

    func start(
        context: NSManagedObjectContext,
        documentID: UUID,
        currentParagraphID: UUID?,
        client: ReaderAPI
    ) {
        guard !started else { return }
        started = true
        self.context = context
        self.client = client
        guard let document = fetchDocument(context: context, id: documentID) else {
            errorMessage = "No se encontró el documento."
            return
        }
        self.document = document

        var sections = document.sections
        if sections.isEmpty {
            sections = [DocumentSection(index: 0, title: document.title)]
        }

        if let currentParagraphID {
            let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
            request.predicate = NSPredicate(
                format: "id == %@ AND document == %@",
                currentParagraphID as CVarArg,
                document
            )
            request.fetchLimit = 1
            if let paragraph = try? context.fetch(request).first {
                currentSectionIndex = Int(paragraph.sectionIndex)
                currentPosition = paragraph.position
            }
        }
        if currentPosition != nil {
            readableSections = sections.filter { $0.index <= currentSectionIndex }
        }
        refreshSavedSessions()
    }

    func prepare(_ section: DocumentSection) {
        guard let context, let document, let currentPosition,
              readableSections.contains(where: { $0.index == section.index })
        else { return }
        selectedSection = section
        sectionTitle = section.title
        sectionProblem = nil
        errorMessage = nil
        consentGiven = false

        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document == %@ AND sectionIndex == %lld AND position <= %lld",
            document,
            Int64(section.index),
            currentPosition
        )
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: false)]
        request.fetchLimit = ReaderAPI.maxReviewParagraphs
        do {
            let paragraphs = try context.fetch(request)
            var remaining = ReaderAPI.maxReviewCharacters
            var selected: [ReviewRequestParagraph] = []
            for paragraph in paragraphs {
                let size = paragraph.text.utf16.count
                // Image paragraphs store a file path, not readable text, so
                // they never become review material.
                if paragraph.kind == .image { continue }
                if paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                guard size <= remaining, size <= ReaderAPI.maxParagraphCharacters else { break }
                remaining -= size
                selected.append(ReviewRequestParagraph(id: paragraph.id, text: paragraph.text))
            }
            sectionParagraphs = Array(selected.reversed())
            if sectionParagraphs.count < 2 || sectionCharacterCount < 300 {
                sectionProblem = "Esta sección todavía tiene muy poco texto leído para un repaso."
            }
        } catch {
            sectionParagraphs = []
            sectionProblem = error.localizedDescription
        }
        phase = .consent
    }

    func generate() {
        guard phase == .consent,
              consentGiven,
              let context,
              let document,
              let client,
              let section = selectedSection,
              sectionProblem == nil,
              !sectionParagraphs.isEmpty,
              generationTask == nil
        else { return }

        phase = .generating
        errorMessage = nil
        let requestParagraphs = sectionParagraphs
        let activityConsent = analytics?.activityConsent
        generationTask = Task { @MainActor in
            defer { generationTask = nil }
            do {
                let generated = try await client.review(
                    title: "Sección de lectura",
                    paragraphs: requestParagraphs
                )
                try Task.checkCancellation()
                let session = ReviewSession(context: context)
                session.id = UUID()
                session.createdAt = .now
                session.sectionIndex = Int64(section.index)
                session.sectionTitle = section.title
                session.firstParagraphID = requestParagraphs.first?.id ?? UUID()
                session.lastParagraphID = requestParagraphs.last?.id ?? UUID()
                session.questionsData = try ReviewPayloadCodec.encodeQuestions(generated)
                session.document = document
                try context.save()

                activeSession = session
                sectionTitle = section.title
                questions = generated
                answers = Array(repeating: nil, count: generated.count)
                phase = .quiz
                refreshSavedSessions()
                analytics?.recordReviewStarted(
                    attemptID: session.id,
                    questionCount: generated.count,
                    startedWith: activityConsent
                )
            } catch {
                if !Task.isCancelled, phase == .generating {
                    phase = .consent
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func saveDraftAnswers() {
        guard phase == .quiz, let context, let session = activeSession,
              !session.isCompleted, session.answers != answers,
              answers.contains(where: { $0 != nil })
        else { return }
        let previousAnswers = session.answersData
        do {
            session.answersData = try ReviewPayloadCodec.encodeAnswers(answers)
            try context.save()
        } catch {
            session.answersData = previousAnswers
            errorMessage = error.localizedDescription
        }
    }

    func submit() {
        guard let context, let session = activeSession, !answers.contains(where: { $0 == nil }) else { return }
        let previousAnswers = session.answersData
        let previousCompletion = session.completedAt
        do {
            session.answersData = try ReviewPayloadCodec.encodeAnswers(answers)
            session.completedAt = .now
            try context.save()
            phase = .results
            if previousCompletion == nil {
                analytics?.recordReviewCompleted(
                    attemptID: session.id,
                    questionCount: questions.count,
                    duration: Date.now.timeIntervalSince(session.createdAt)
                )
            }
        } catch {
            session.answersData = previousAnswers
            session.completedAt = previousCompletion
            errorMessage = error.localizedDescription
        }
    }

    func open(_ session: ReviewSession) {
        guard let context, let document else { return }
        errorMessage = nil
        guard session.document?.id == document.id else {
            errorMessage = "Este repaso no pertenece al documento abierto."
            return
        }
        let stored = session.questions
        guard stored.count == ReviewValidator.questionCount else {
            errorMessage = ReviewValidationError.unreadablePayload.localizedDescription
            return
        }
        guard SavedReviewValidator.validate(
            questions: stored,
            document: document,
            sectionIndex: session.sectionIndex,
            context: context
        ) else {
            errorMessage = "El repaso guardado ya no coincide con este documento."
            return
        }

        activeSession = session
        sectionTitle = session.sectionTitle
        questions = stored
        let savedAnswers = session.answers
        answers = savedAnswers.count == stored.count
            ? savedAnswers
            : Array(repeating: nil, count: stored.count)
        phase = session.isCompleted && answers.count == stored.count ? .results : .quiz
    }

    func openSession(id: UUID) {
        guard !openedInitialSession, let context, let document else { return }
        openedInitialSession = true
        let request = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        request.predicate = NSPredicate(
            format: "id == %@ AND document == %@",
            id as CVarArg,
            document
        )
        request.fetchLimit = 1
        guard let session = try? context.fetch(request).first else { return }
        open(session)
    }

    func cancelGeneration() {
        generationTask?.cancel()
        if phase == .generating { phase = .consent }
    }

    func backToSections() {
        saveDraftAnswers()
        cancelGeneration()
        phase = .choose
        selectedSection = nil
        sectionParagraphs = []
        sectionProblem = nil
        errorMessage = nil
        consentGiven = false
    }

    func reset() {
        backToSections()
        activeSession = nil
        questions = []
        answers = []
        sectionTitle = ""
        refreshSavedSessions()
    }

    func retryQuestions() {
        answers = Array(repeating: nil, count: questions.count)
        phase = .quiz
    }

    private var activeSession: ReviewSession?

    private func refreshSavedSessions() {
        guard let context, let document else { return }
        let request = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        request.predicate = NSPredicate(format: "document == %@", document)
        request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        savedSessions = (try? context.fetch(request)) ?? []
    }

    private func fetchDocument(context: NSManagedObjectContext, id: UUID) -> ReadingDocument? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }
}
