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

    @IBOutlet private var selectionHost: UIView?
    private var initialChooseScreen: ChooseScreen?
    private var consentScreen: ConsentScreen?
    private var quizScreen: QuizScreen?
    private var currentScreen: UIView?

    static func instantiate(
        context: NSManagedObjectContext,
        documentID: UUID,
        client: ReaderAPI,
        currentParagraphID: UUID?,
        initialSessionID: UUID? = nil,
        showsCloseButton: Bool = true,
        usesCompanionResults: Bool = false,
        analytics: AnalyticsService? = nil,
        onOpenCitation: @escaping (UUID) -> Void
    ) -> RepasoViewController {
        UIStoryboard(name: "Repaso", bundle: nil).instantiateViewController(identifier: "RepasoViewController") { coder in
            RepasoViewController(
                coder: coder, context: context, documentID: documentID, client: client,
                currentParagraphID: currentParagraphID, initialSessionID: initialSessionID,
                showsCloseButton: showsCloseButton, usesCompanionResults: usesCompanionResults,
                analytics: analytics, onOpenCitation: onOpenCitation
            )
        }
    }

    init?(
        coder: NSCoder,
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
        super.init(coder: coder)
    }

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
        if selectionHost == nil {
            let selection = UIStoryboard(name: "Repaso", bundle: nil)
                .instantiateViewController(withIdentifier: "RepasoSeleccion")
            addChild(selection)
            connectSelection(selection)
            if let screen = initialChooseScreen {
                mount(screen)
            }
            selection.didMove(toParent: self)
        }
        updateBarButtons()

        // @Published changes are announced before the values mutate, so the
        // render is deferred one main-queue turn and coalesced.
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleRender() }
            .store(in: &cancellables)
    }

    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        super.prepare(for: segue, sender: sender)
        if segue.identifier == "MostrarSeleccionRepaso" {
            connectSelection(segue.destination)
        }
    }

    private func connectSelection(_ controller: UIViewController) {
        guard let screen = controller.view as? ChooseScreen else {
            preconditionFailure("RepasoSeleccion must load a ChooseScreen.")
        }
        initialChooseScreen = screen
        screen.isHidden = true
        screen.onSelectSection = { [weak self] section in
            self?.model.prepare(section)
        }
        screen.onOpenSession = { [weak self] session in
            self?.model.open(session)
        }
        if didStart { scheduleRender() }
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
            guard let initialChooseScreen else { return }
            initialChooseScreen.update(model)
            if currentScreen !== initialChooseScreen {
                let wasElsewhere = currentScreen != nil
                install(initialChooseScreen)
                if wasElsewhere {
                    initialChooseScreen.setContentOffset(
                        CGPoint(x: 0, y: -initialChooseScreen.adjustedContentInset.top), animated: false
                    )
                }
            }
        case .consent:
            if let consentScreen {
                consentScreen.update(model)
            } else {
                let screen: ConsentScreen = loadReviewView("RepasoConsentimiento")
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
                let screen: GeneratingScreen = loadReviewView("RepasoGenerando")
                screen.onCancel = { [weak self] in
                    self?.model.cancelGeneration()
                }
                install(screen)
            }
        case .quiz:
            if let quizScreen {
                quizScreen.update(model)
            } else {
                let screen: QuizScreen = loadReviewView("RepasoCuestionario")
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
                let screen: ResultsScreen = loadReviewView("RepasoResultados")
                screen.onOpenCitation = { [weak self] paragraphID in
                    self?.onOpenCitation(paragraphID)
                }
                screen.onRetry = { [weak self] in
                    self?.model.retryQuestions()
                }
                screen.update(model, showsCompanion: usesCompanionResults)
                install(screen)
                if justCompletedReview { screen.revealCompanion() }
                justCompletedReview = false
            }
        }
    }

    private func install(_ screen: UIView) {
        if let currentScreen, currentScreen !== initialChooseScreen {
            currentScreen.removeFromSuperview()
        }
        currentScreen = screen
        let showsSelection = screen === initialChooseScreen
        selectionHost?.isHidden = !showsSelection
        initialChooseScreen?.isHidden = !showsSelection
        if !showsSelection { mount(screen) }
        screen.isHidden = false
        consentScreen = screen as? ConsentScreen
        quizScreen = screen as? QuizScreen
    }

    private func mount(_ screen: UIView) {
        screen.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(screen)
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: view.topAnchor),
            screen.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            screen.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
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

final class ChooseScreen: RepasoScrollScreen {
    var onSelectSection: ((DocumentSection) -> Void)?
    var onOpenSession: ((ReviewSession) -> Void)?

    @IBOutlet private var introduction: RepasoHeroCard!
    @IBOutlet private var disclosureNote: UILabel!
    @IBOutlet private var emptyState: UIStackView!
    @IBOutlet private var emptyIcon: UIImageView!
    @IBOutlet private var emptyTitle: UILabel!
    @IBOutlet private var emptyNote: UILabel!

    override func awakeFromNib() {
        super.awakeFromNib()
        disclosureNote.font = scaledFont(.footnote)
        disclosureNote.textColor = ReviewStyle.muted
        disclosureNote.adjustsFontForContentSizeCategory = true
        emptyTitle.font = scaledFont(.headline)
        emptyTitle.textColor = .label
        emptyNote.font = scaledFont(.footnote)
        emptyNote.textColor = .secondaryLabel
        emptyIcon.tintColor = .secondaryLabel
        emptyIcon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 42)
        emptyState.isLayoutMarginsRelativeArrangement = true
        emptyState.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: MargenTheme.Spacing.xxl,
            leading: MargenTheme.Spacing.l,
            bottom: MargenTheme.Spacing.xxl,
            trailing: MargenTheme.Spacing.l
        )
    }

    func update(_ model: RepasoViewModel) {
        for view in contentStack.arrangedSubviews
            where view !== introduction && view !== disclosureNote && view !== emptyState {
            view.removeFromSuperview()
        }

        introduction.update(
            detail: model.documentTitleForDisplay, context: .reviewPreparation,
            fill: ReviewStyle.learningFill, accent: ReviewStyle.learningText
        )

        if let error = model.errorMessage {
            contentStack.insertArrangedSubview(makeErrorRow(error), at: 2)
        }

        emptyState.isHidden = !model.readableSections.isEmpty
        if !model.readableSections.isEmpty {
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

final class ConsentScreen: RepasoScrollScreen {
    var onToggleConsent: ((Bool) -> Void)?
    var onGenerate: (() -> Void)?
    var onBackToSections: (() -> Void)?

    @IBOutlet private var introduction: RepasoHeroCard!
    @IBOutlet private var sectionTitleLabel: UILabel!
    @IBOutlet private var countLabel: UILabel!
    @IBOutlet private var disclosureButton: UIButton!
    @IBOutlet private var paragraphsStack: UIStackView!
    @IBOutlet private var consentSwitch: UISwitch!
    @IBOutlet private var consentLabel: UILabel!
    @IBOutlet private var toggleRow: UIStackView!
    @IBOutlet private var generateButton: UIButton!
    @IBOutlet private var changeSectionButton: UIButton!

    private let problemRow = makeErrorRowView(color: ReviewStyle.warningText)
    private let errorRow = makeErrorRowView(color: ReviewStyle.destructiveText)
    private lazy var stackedConsentLabelWidth = consentLabel.widthAnchor.constraint(
        equalTo: toggleRow.layoutMarginsGuide.widthAnchor
    )
    private var showsSectionText = false

    override func awakeFromNib() {
        super.awakeFromNib()
        sectionTitleLabel.font = scaledFont(.title3, weight: .semibold)
        sectionTitleLabel.textColor = ReviewStyle.text
        sectionTitleLabel.adjustsFontForContentSizeCategory = true
        sectionTitleLabel.accessibilityTraits = .header
        countLabel.font = scaledFont(.footnote)
        countLabel.textColor = ReviewStyle.muted
        countLabel.adjustsFontForContentSizeCategory = true

        var disclosureConfiguration = UIButton.Configuration.plain()
        disclosureConfiguration.title = "Ver el texto que se enviará"
        disclosureConfiguration.baseForegroundColor = ReviewStyle.marginal
        disclosureConfiguration.image = UIImage(systemName: "chevron.right")
        disclosureConfiguration.imagePlacement = .trailing
        disclosureConfiguration.imagePadding = 6
        disclosureConfiguration.contentInsets = .zero
        applyReviewConfiguration(disclosureConfiguration, to: disclosureButton)
        disclosureButton.contentHorizontalAlignment = .leading

        let toggleIndex = contentStack.arrangedSubviews.firstIndex(of: toggleRow) ?? 5
        contentStack.insertArrangedSubview(problemRow, at: toggleIndex)
        let generateIndex = contentStack.arrangedSubviews.firstIndex(of: generateButton) ?? 7
        contentStack.insertArrangedSubview(errorRow, at: generateIndex)
        problemRow.isHidden = true
        errorRow.isHidden = true

        consentLabel.font = scaledFont(.footnote)
        consentLabel.textColor = ReviewStyle.text
        consentLabel.adjustsFontForContentSizeCategory = true
        consentLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        consentLabel.isAccessibilityElement = false
        consentSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        consentSwitch.setContentHuggingPriority(.required, for: .horizontal)
        consentSwitch.onTintColor = ReviewStyle.marginal
        consentSwitch.accessibilityIdentifier = "Repaso.Consentimiento.Control"
        consentSwitch.accessibilityLabel = consentLabel.text
        toggleRow.insetsLayoutMarginsFromSafeArea = false
        toggleRow.isLayoutMarginsRelativeArrangement = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (screen: ConsentScreen, _) in
            screen.setNeedsLayout()
        }

        applyReviewConfiguration(
            ReviewStyle.action("Generar 3 preguntas", symbol: "sparkles"), to: generateButton
        )
        applyReviewConfiguration(
            ReviewStyle.action("Elegir otra sección", fill: ReviewStyle.inset, foreground: ReviewStyle.text),
            to: changeSectionButton
        )
    }

    @IBAction private func consentChanged() { onToggleConsent?(consentSwitch.isOn) }
    @IBAction private func generateTapped() { onGenerate?() }
    @IBAction private func backToSectionsTapped() { onBackToSections?() }

    override func layoutSubviews() {
        guard let consentSwitch, let toggleRow else {
            super.layoutSubviews()
            return
        }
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

    @IBAction private func toggleDisclosure() {
        showsSectionText.toggle()
        paragraphsStack.isHidden = !showsSectionText
        var configuration = disclosureButton.configuration ?? .plain()
        configuration.image = UIImage(systemName: showsSectionText ? "chevron.down" : "chevron.right")
        disclosureButton.configuration = configuration
    }

    func update(_ model: RepasoViewModel) {
        introduction.update(
            detail: model.documentTitleForDisplay,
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

final class GeneratingScreen: RepasoScrollScreen {
    var onCancel: (() -> Void)?

    @IBOutlet private var introduction: RepasoHeroCard!
    @IBOutlet private var spinner: UIActivityIndicatorView!
    @IBOutlet private var cancelButton: UIButton!

    override func awakeFromNib() {
        super.awakeFromNib()
        introduction.update(
            detail: "Solo se envía la sección elegida.", context: .reviewPreparation,
            fill: ReviewStyle.learningFill, accent: ReviewStyle.learningText
        )
        spinner.color = ReviewStyle.marginal
        spinner.startAnimating()
        spinner.accessibilityLabel = "Generando tres preguntas"
        applyReviewConfiguration(ReviewStyle.link("Cancelar", symbol: "xmark"), to: cancelButton)
    }

    @IBAction private func cancelTapped() { onCancel?() }
}

// MARK: - Quiz

final class QuizScreen: RepasoScrollScreen {
    var onSelectAnswer: ((Int, Int) -> Void)?
    var onSubmit: (() -> Void)?

    private var questionIDs: [UUID] = []
    private var optionButtons: [[UIButton]] = []
    private var questionPanels: [UIStackView] = []
    private var panelHeights: [NSLayoutConstraint] = []
    private var activePanelHeight: NSLayoutConstraint?
    private var currentQuestion = 0
    private var totalQuestions = 0
    @IBOutlet private var questionContainer: UIView!
    @IBOutlet private var counter: UILabel!
    @IBOutlet private var progress: UIProgressView!
    @IBOutlet private var sectionDetail: UILabel!
    @IBOutlet private var divider: UIView!
    @IBOutlet private var previous: UIButton!
    @IBOutlet private var nextButton: UIButton!
    @IBOutlet private var navigation: UIStackView!
    @IBOutlet private var submitButton: UIButton!
    @IBOutlet private var hintLabel: UILabel!
    private let errorRow = makeErrorRowView(color: ReviewStyle.destructiveText)
    private var incomplete = true

    override func awakeFromNib() {
        super.awakeFromNib()
        counter.font = scaledFont(.caption1, weight: .bold)
        counter.textColor = ReviewStyle.marginal
        counter.adjustsFontForContentSizeCategory = true
        counter.accessibilityIdentifier = "Repaso.PreguntaActiva"
        progress.progressTintColor = ReviewStyle.marginal
        progress.trackTintColor = ReviewStyle.elevated
        progress.accessibilityLabel = "Respuestas completadas"
        sectionDetail.font = scaledFont(.footnote)
        sectionDetail.textColor = ReviewStyle.muted
        sectionDetail.adjustsFontForContentSizeCategory = true
        divider.backgroundColor = ReviewStyle.rule
        divider.isAccessibilityElement = false
        hintLabel.font = scaledFont(.footnote)
        hintLabel.textColor = ReviewStyle.muted
        hintLabel.adjustsFontForContentSizeCategory = true

        applyReviewConfiguration(
            ReviewStyle.action("Anterior", symbol: "chevron.backward", fill: ReviewStyle.inset, foreground: ReviewStyle.text),
            to: previous
        )
        var nextConfiguration = ReviewStyle.action(
            "Siguiente", symbol: "chevron.forward", fill: ReviewStyle.selection, foreground: ReviewStyle.text
        )
        nextConfiguration.imagePlacement = .trailing
        applyReviewConfiguration(nextConfiguration, to: nextButton)
        applyReviewConfiguration(
            ReviewStyle.action("Comprobar respuestas", symbol: "checkmark", fill: ReviewStyle.selection, foreground: ReviewStyle.text),
            to: submitButton
        )
        previous.accessibilityIdentifier = "Repaso.Anterior"
        nextButton.accessibilityIdentifier = "Repaso.Siguiente"
        submitButton.accessibilityIdentifier = "Repaso.Comprobar"
        errorRow.isHidden = true
        contentStack.addArrangedSubview(errorRow)
        layoutNavigation()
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

    @IBAction private func previousTapped() { moveQuestion(by: -1) }
    @IBAction private func nextTapped() { moveQuestion(by: 1) }
    @IBAction private func submitTapped() { onSubmit?() }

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
        let section = ReviewStyle.displaySectionTitle(model.sectionTitle)
        let book = model.documentTitleForDisplay ?? section
        sectionDetail.text = book == section || section.isEmpty ? book : "\(book) · \(section)"

        // Each question keeps its option views and text measurements; the visible
        // page alone determines the scroll extent and accessibility order.
        for (index, question) in model.questions.enumerated() {
            let block: RepasoQuestionPanel = loadReviewView("RepasoPregunta")
            let buttons = block.configure(prompt: question.prompt, index: index, optionCount: question.options.count)
            for button in buttons {
                configureRadio(button)
            }
            block.onAnswer = { [weak self] optionIndex in
                self?.onSelectAnswer?(index, optionIndex)
            }
            optionButtons.append(buttons)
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
    private func configureRadio(_ button: UIButton) {
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 12, leading: 12, bottom: 12, trailing: 12
        )
        configuration.imagePlacement = .leading
        configuration.imagePadding = 10
        configuration.titleAlignment = .leading
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.background.cornerRadius = 12
        button.setTitle(nil, for: .normal)
        button.backgroundColor = .clear
        button.configuration = configuration
        button.contentHorizontalAlignment = .leading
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

final class ResultsScreen: RepasoScrollScreen {
    var onOpenCitation: ((UUID) -> Void)?
    var onRetry: (() -> Void)?

    @IBOutlet private var introduction: RepasoHeroCard!
    @IBOutlet private var sectionLabel: UILabel!
    @IBOutlet private var mistakesLabel: UILabel!
    @IBOutlet private var retryButton: UIButton!

    override func awakeFromNib() {
        super.awakeFromNib()
        introduction.accessibilityIdentifier = "Repaso.Completado"
        let notes: [UILabel] = [sectionLabel, mistakesLabel]
        for note in notes {
            note.font = scaledFont(.footnote)
            note.textColor = ReviewStyle.muted
            note.adjustsFontForContentSizeCategory = true
        }
        applyReviewConfiguration(
            ReviewStyle.action("Repetir este repaso", fill: ReviewStyle.inset, foreground: ReviewStyle.text),
            to: retryButton
        )
    }

    @IBAction private func retryTapped() { onRetry?() }

    func update(_ model: RepasoViewModel, showsCompanion: Bool) {
        for view in contentStack.arrangedSubviews
            where view !== introduction && view !== sectionLabel && view !== mistakesLabel && view !== retryButton {
            view.removeFromSuperview()
        }
        let hasMistakes = model.score < model.questions.count
        let pose = MargiContext.reviewResult(hasMistakes: hasMistakes)
        introduction.update(
            detail: "\(model.score) de \(model.questions.count)", context: pose,
            fill: hasMistakes ? ReviewStyle.warningFill : ReviewStyle.successFill,
            accent: hasMistakes ? ReviewStyle.warningText : ReviewStyle.successText,
            artSize: showsCompanion ? 124 : 112, detailStyle: .title2
        )
        let section = ReviewStyle.displaySectionTitle(model.sectionTitle)
        sectionLabel.text = section
        sectionLabel.isHidden = section.isEmpty
        mistakesLabel.isHidden = !hasMistakes

        for (index, question) in model.questions.enumerated() {
            let answer = index < model.answers.count ? model.answers[index] : nil
            let block: RepasoResultQuestion = loadReviewView("RepasoRespuesta")
            block.configure(question, answer: answer) { [weak self] in
                self?.onOpenCitation?(question.sourceParagraphID)
            }
            let retryIndex = contentStack.arrangedSubviews.firstIndex(of: retryButton) ?? contentStack.arrangedSubviews.count
            contentStack.insertArrangedSubview(block, at: retryIndex)
        }
    }

    func revealCompanion() {
        MargenMotion.reveal(introduction.artwork, from: 0.62, duration: 0.4)
    }

}

/// Reuses the five editable prototype answer rows. The validated model provides two to five choices.
final class RepasoQuestionPanel: UIStackView {
    @IBOutlet private var promptLabel: UILabel!
    @IBOutlet private var option1: UIButton!
    @IBOutlet private var option2: UIButton!
    @IBOutlet private var option3: UIButton!
    @IBOutlet private var option4: UIButton!
    @IBOutlet private var option5: UIButton!

    var onAnswer: ((Int) -> Void)?

    private var buttons: [UIButton] { [option1, option2, option3, option4, option5] }

    func configure(prompt: String, index: Int, optionCount: Int) -> [UIButton] {
        translatesAutoresizingMaskIntoConstraints = false
        accessibilityIdentifier = "Repaso.Pregunta.\(index)"
        promptLabel.text = prompt
        promptLabel.font = scaledFont(.title1, weight: .bold)
        promptLabel.textColor = ReviewStyle.text
        promptLabel.adjustsFontForContentSizeCategory = true
        promptLabel.accessibilityTraits = .header
        for (optionIndex, button) in buttons.enumerated() {
            button.isHidden = optionIndex >= optionCount
            button.accessibilityIdentifier = "Repaso.Pregunta.\(index).Opción.\(optionIndex)"
        }
        return Array(buttons.prefix(optionCount))
    }

    @IBAction private func answerTapped(_ sender: UIButton) {
        guard !sender.isHidden, let index = buttons.firstIndex(of: sender) else { return }
        onAnswer?(index)
    }
}

final class RepasoResultQuestion: UIStackView {
    @IBOutlet private var divider: UIView!
    @IBOutlet private var statusIcon: UIImageView!
    @IBOutlet private var statusLabel: UILabel!
    @IBOutlet private var promptLabel: UILabel!
    @IBOutlet private var answerLabel: UILabel!
    @IBOutlet private var correctLabel: UILabel!
    @IBOutlet private var quoteCard: UIView!
    @IBOutlet private var quoteIcon: UIImageView!
    @IBOutlet private var quoteLabel: UILabel!
    @IBOutlet private var explanationLabel: UILabel!
    @IBOutlet private var citationButton: UIButton!

    private var onCitation: (() -> Void)?

    func configure(_ question: ReviewQuestion, answer: Int?, onCitation: @escaping () -> Void) {
        self.onCitation = onCitation
        let correct = answer == question.correctIndex
        let statusColor = correct ? ReviewStyle.successText : ReviewStyle.warningText
        divider.backgroundColor = ReviewStyle.rule
        statusIcon.image = UIImage(systemName: correct ? "checkmark.circle.fill" : "arrow.uturn.left.circle")
        statusIcon.tintColor = statusColor
        statusIcon.isAccessibilityElement = false
        statusLabel.text = correct ? "Correcta" : "Por revisar"
        statusLabel.font = scaledFont(.caption1, weight: .semibold)
        statusLabel.textColor = statusColor

        promptLabel.text = question.prompt
        promptLabel.font = scaledFont(.headline)
        promptLabel.textColor = ReviewStyle.text
        promptLabel.accessibilityTraits = .header
        if let answer, question.options.indices.contains(answer) {
            answerLabel.text = "Tu respuesta: \(question.options[answer])"
        } else {
            answerLabel.text = "Sin responder"
        }
        answerLabel.font = scaledFont(.subheadline)
        answerLabel.textColor = ReviewStyle.muted

        if question.options.indices.contains(question.correctIndex) {
            correctLabel.text = "Respuesta correcta: \(question.options[question.correctIndex])"
        }
        correctLabel.isHidden = correct || correctLabel.text == nil
        correctLabel.font = scaledFont(.subheadline)
        correctLabel.textColor = ReviewStyle.text

        MargenTheme.Interface.card(quoteCard, fill: ReviewStyle.surface, radius: 6)
        quoteIcon.tintColor = ReviewStyle.olive
        quoteIcon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        quoteIcon.isAccessibilityElement = false
        quoteLabel.text = "“\(question.sourceQuote)”"
        quoteLabel.font = scaledFont(.callout, design: .serif)
        quoteLabel.textColor = ReviewStyle.text

        explanationLabel.text = question.explanation
        explanationLabel.isHidden = question.explanation?.isEmpty != false
        explanationLabel.font = scaledFont(.footnote)
        explanationLabel.textColor = ReviewStyle.muted
        for label in [statusLabel, promptLabel, answerLabel, correctLabel, quoteLabel, explanationLabel] as [UILabel] {
            label.adjustsFontForContentSizeCategory = true
        }

        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "arrow.up.left.and.arrow.down.right")
        configuration.imagePlacement = .leading
        configuration.imagePadding = 6
        configuration.contentInsets = .zero
        var attributes = AttributeContainer()
        attributes.font = scaledFont(.footnote, weight: .semibold)
        attributes.foregroundColor = ReviewStyle.marginal
        configuration.attributedTitle = AttributedString("Ver párrafo", attributes: attributes)
        citationButton.contentHorizontalAlignment = .leading
        applyReviewConfiguration(configuration, to: citationButton)
    }

    @IBAction private func openCitation() { onCitation?() }
}

// MARK: - Shared UIKit helpers (file-private)

/// Common scroll view for the phases declared in Repaso.storyboard.
class RepasoScrollScreen: UIScrollView {
    @IBOutlet var contentStack: UIStackView!

    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundColor = .clear
    }
}

@MainActor
private func loadReviewView<Content: UIView>(_ name: String) -> Content {
    let scene = UIStoryboard(name: "Repaso", bundle: nil)
        .instantiateViewController(withIdentifier: name)
    guard let view = scene.view as? Content else {
        preconditionFailure("Missing or disconnected Repaso phase: \(name)")
    }
    scene.view = nil
    return view
}

@MainActor
private func applyReviewConfiguration(_ configuration: UIButton.Configuration, to button: UIButton) {
    button.setTitle(nil, for: .normal)
    button.backgroundColor = .clear
    button.configuration = configuration
}

/// The XIB declares the labels, artwork and card arrangement. Only the
/// current document, pose, result tint and accessibility reflow vary.
final class RepasoHeroCard: UIView {
    @IBOutlet private var heading: UILabel!
    @IBOutlet private var subtitle: UILabel!
    @IBOutlet private var layout: UIStackView!
    @IBOutlet private var artWidth: NSLayoutConstraint!
    @IBOutlet private var artHeight: NSLayoutConstraint!
    @IBOutlet private(set) var artwork: UIImageView!
    private var displayedPose: MargiContext?

    override func awakeFromNib() {
        super.awakeFromNib()
        layer.cornerRadius = MargenTheme.TabContent.rowRadius
        layer.cornerCurve = .continuous
        ReviewStyle.Typography.style(heading, as: .title2, weight: .bold)
        heading.accessibilityTraits = .header
        artwork.accessibilityIdentifier = "Margi.Escena"
        artwork.isAccessibilityElement = false
        artwork.accessibilityElementsHidden = true
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: RepasoHeroCard, _) in
            card.setNeedsLayout()
        }
        establishAxis()
    }

    override func layoutSubviews() {
        establishAxis()
        super.layoutSubviews()
    }

    func update(
        detail: String?, context: MargiContext, fill: UIColor, accent: UIColor,
        artSize: CGFloat = 104, detailStyle: UIFont.TextStyle = .footnote
    ) {
        heading.textColor = accent
        subtitle.text = detail
        ReviewStyle.Typography.style(subtitle, as: detailStyle, weight: detailStyle == .footnote ? .regular : .bold)
        subtitle.textColor = detailStyle == .footnote ? ReviewStyle.muted : accent
        subtitle.isHidden = detail == nil
        backgroundColor = fill
        if displayedPose != context {
            displayedPose = context
            artwork.image = UIImage(named: context.assetName) ?? UIImage(named: "MargiPresentation") ?? UIImage(named: "MargiOfficial")
        }
        artWidth.constant = artSize
        artHeight.constant = artSize
        establishAxis()
    }

    private func establishAxis() {
        guard let layout, let artWidth else { return }
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            || (bounds.width > 0 && bounds.width < artWidth.constant + 160)
        let axis: NSLayoutConstraint.Axis = vertical ? .vertical : .horizontal
        let alignment: UIStackView.Alignment = vertical ? .leading : .center
        if layout.axis != axis { layout.axis = axis }
        if layout.alignment != alignment { layout.alignment = alignment }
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
