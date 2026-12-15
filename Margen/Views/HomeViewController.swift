import Combine
import CoreData
import UIKit

/// Inicio shows the latest document, the reading calendar, and import progress.
final class HomeViewController: UIViewController {
    private let context: NSManagedObjectContext
    private let importer: ImportCoordinator
    private let streak: ReadingStreak
    private let onOpenLibrary: () -> Void
    private let onImport: (() -> Void)?
    private let onOpenReader: (UUID) -> Void
    private let onOpenRepaso: (() -> Void)?
    private let onOpenAccount: (() -> Void)?
    private typealias Theme = MargenTheme.TabContent
    private typealias Companion = MargenTheme.Companion

    private lazy var fetchedResultsController: NSFetchedResultsController<ReadingDocument> = {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.sortDescriptors = [
            NSSortDescriptor(key: "lastOpenedAt", ascending: false),
            NSSortDescriptor(key: "importedAt", ascending: false),
        ]
        let controller = NSFetchedResultsController(
            fetchRequest: request,
            managedObjectContext: context,
            sectionNameKeyPath: nil,
            cacheName: nil
        )
        controller.delegate = self
        return controller
    }()

    @IBOutlet private var scrollView: UIScrollView! = UIScrollView()
    @IBOutlet private var viewportBottomConstraint: NSLayoutConstraint?
    @IBOutlet private var contentStack: UIStackView! = UIStackView()
    @IBOutlet private var wordmarkLabel: UILabel! = UILabel()
    @IBOutlet private var brandIcon: UIImageView! = UIImageView()
    @IBOutlet private var headingLabel: UILabel! = UILabel()
    @IBOutlet private var introLabel: UILabel! = UILabel()
    @IBOutlet private var continueCard: HomeReadingCard! = HomeReadingCard(frame: .zero)
    @IBOutlet private var emptyLibraryCard: HomeReadingCard! = HomeReadingCard(frame: .zero)
    @IBOutlet private var shortcuts: UIStackView! = UIStackView()
    @IBOutlet private var importShortcut: HomeShortcutCard! = HomeShortcutCard(frame: .zero)
    @IBOutlet private var goToLibraryButton: HomeShortcutCard! = HomeShortcutCard(frame: .zero)
    @IBOutlet private var reviewButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var streakContainer: UIStackView! = UIStackView()

    @IBOutlet private var accountButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var identityDivider: UIView! = UIView()
    @IBOutlet private var ritualScene: HomeRitualScene! = HomeRitualScene()
    @IBOutlet private var welcome: UIStackView! = UIStackView()
    @IBOutlet private var welcomeArtwork: UIImageView! = UIImageView()
    @IBOutlet private var contentLeading: NSLayoutConstraint?
    @IBOutlet private var contentTrailing: NSLayoutConstraint?

    private let welcomeMargi = MargiView(context: .reading)
    @IBOutlet private var welcomeArtworkWidth: NSLayoutConstraint?

    private let streakCard: StreakCardView
    private let importBanner = UIView()

    // Import banner internals.
    private let bannerTitleLabel = UILabel()
    private let bannerProgress = UIProgressView(progressViewStyle: .default)
    private let bannerSpinner = UIActivityIndicatorView(style: .medium)
    private let bannerDetailLabel = UILabel()

    private var isShowingHome = false
    private var hasGreeted = false
    private var hasCelebratedDuringAppearance = false
    private var usesCompactRitual = false
    private var cancellables: Set<AnyCancellable> = []
    private var latestDocument: ReadingDocument?

    init(
        context: NSManagedObjectContext,
        importer: ImportCoordinator,
        streak: ReadingStreak,
        onOpenLibrary: @escaping () -> Void,
        onOpenReader: @escaping (UUID) -> Void,
        onOpenRepaso: (() -> Void)? = nil,
        onOpenAccount: (() -> Void)? = nil,
        onImport: (() -> Void)? = nil
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
        self.onImport = onImport
        self.onOpenReader = onOpenReader
        self.onOpenRepaso = onOpenRepaso
        self.onOpenAccount = onOpenAccount
        self.streakCard = StreakCardView(streak: streak)
        super.init(nibName: nil, bundle: nil)
        title = AppTab.inicio.title
    }

    init?(
        coder: NSCoder,
        context: NSManagedObjectContext,
        importer: ImportCoordinator,
        streak: ReadingStreak,
        onOpenLibrary: @escaping () -> Void,
        onOpenReader: @escaping (UUID) -> Void,
        onOpenRepaso: @escaping () -> Void,
        onOpenAccount: (() -> Void)? = nil,
        onImport: (() -> Void)? = nil
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
        self.onImport = onImport
        self.onOpenReader = onOpenReader
        self.onOpenRepaso = onOpenRepaso
        self.onOpenAccount = onOpenAccount
        self.streakCard = StreakCardView(streak: streak)
        super.init(coder: coder)
        title = AppTab.inicio.title
    }

    required init?(coder: NSCoder) {
        guard let dependencies = MainStoryboardDependencies.decoding else { return nil }
        let streak = ReadingStreak.shared
        self.context = dependencies.context
        self.importer = dependencies.importer
        self.streak = streak
        self.streakCard = StreakCardView(streak: streak)
        self.onOpenLibrary = { [selectTab = dependencies.selectTab] in selectTab(.biblioteca) }
        self.onOpenReader = { [openReader = dependencies.openReader] in openReader($0, .inicio) }
        self.onOpenRepaso = { [selectTab = dependencies.selectTab] in selectTab(.repaso) }
        self.onOpenAccount = dependencies.openAccount
        self.onImport = dependencies.importDocument
        super.init(coder: coder)
        title = AppTab.inicio.title
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if contentStack.superview == nil {
            buildProgrammaticLayout()
        }
        configureScrolling()
        styleLayout()
        styleAccountButton()

        try? fetchedResultsController.performFetch()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.renderImportBanner() }
            .store(in: &cancellables)

        streak.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.streakCard.update() }
            .store(in: &cancellables)

        streak.$celebration
            .receive(on: DispatchQueue.main)
            .sink { [weak self] milestone in
                if milestone != nil { self?.runVisibleMotion() }
            }
            .store(in: &cancellables)

        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.runVisibleMotion() }
            .store(in: &cancellables)
        center.publisher(for: UIScene.didActivateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self, let scene = notification.object as? UIScene,
                      self.viewIfLoaded?.window?.windowScene === scene else { return }
                self.runVisibleMotion()
            }
            .store(in: &cancellables)

        renderDocuments()
        renderImportBanner()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShowingHome = true
        runVisibleMotion()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShowingHome = false
        hasCelebratedDuringAppearance = false
        welcomeMargi.stopGesture()
        streakCard.stopCelebrationAnimation()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let availableWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let compact = availableWidth > 0 && availableWidth <= 360
        if compact != usesCompactRitual {
            usesCompactRitual = compact
            updateLayoutForTextSize()
        }
        let inset = Theme.columnInset(for: availableWidth)
        if contentLeading?.constant != inset {
            contentLeading?.constant = inset
            contentTrailing?.constant = -inset
        }
    }

    // MARK: - Layout

    private func styleAccountButton() {
        guard onOpenAccount != nil else {
            accountButton.removeFromSuperview()
            return
        }
        let button: UIButton = accountButton
        button.setTitle(nil, for: .normal)
        button.backgroundColor = Companion.inset
        button.layer.cornerRadius = 22
        button.layer.cornerCurve = .continuous

        let symbol = UIImage.SymbolConfiguration(pointSize: 20)
        let icon = UIImageView(image: UIImage(systemName: "person.crop.circle", withConfiguration: symbol))
        icon.tintColor = Companion.text
        icon.isUserInteractionEnabled = false
        icon.isAccessibilityElement = false
        icon.accessibilityIdentifier = "Inicio.Cuenta.Icono"
        icon.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
        button.accessibilityLabel = "Cuenta"
        button.accessibilityIdentifier = "Inicio.Cuenta"
        button.accessibilityHint = "Abre el inicio de sesión y las estadísticas opcionales."
        wordmarkLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    private func configureScrolling() {
        if #available(iOS 26.0, *) {
            // Extend only the lower edge. UIKit adds the tab bar's safe area
            // once, so the last control can scroll above the glass.
            viewportBottomConstraint?.isActive = false
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
            scrollView.contentInsetAdjustmentBehavior = .always
        } else {
            scrollView.contentInsetAdjustmentBehavior = .never
        }
        scrollView.contentInset.bottom = 40
        scrollView.clipsToBounds = true
    }

    private func styleLayout() {
        view.backgroundColor = Companion.canvas
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false

        Theme.styleMark(brandIcon)
        brandIcon.accessibilityIdentifier = "Inicio.Marca"
        Theme.style(wordmarkLabel, as: .headline, weight: .bold, pointSize: 18)
        wordmarkLabel.textColor = Companion.text

        headingLabel.textColor = Companion.ritualText
        headingLabel.accessibilityTraits.insert(.header)
        Theme.style(introLabel, as: .subheadline)
        introLabel.textColor = Companion.ritualDetail
        introLabel.accessibilityIdentifier = "Inicio.Descripción"
        identityDivider.backgroundColor = Companion.rule
        installWelcomeArtwork()
        emptyLibraryCard.backgroundColor = .clear
        emptyLibraryCard.apply(
            title: "Tu primera lectura",
            detail: "Encuentra tus documentos e importa nuevos textos.",
            action: "Abrir Biblioteca"
        )

        contentStack.accessibilityIdentifier = "Inicio.Contenido"
        headingLabel.accessibilityIdentifier = "Inicio.Título"
        continueCard.accessibilityIdentifier = "Inicio.Continuar"
        emptyLibraryCard.accessibilityIdentifier = "Inicio.PrimeraLectura"
        importShortcut.accessibilityIdentifier = "Inicio.Importar"
        goToLibraryButton.accessibilityIdentifier = "Inicio.Biblioteca"
        reviewButton.accessibilityIdentifier = "Inicio.Repaso"
        let shortcutButtons: [UIButton] = [importShortcut, goToLibraryButton, reviewButton]
        for button in shortcutButtons {
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            height.priority = UILayoutPriority(999)
            height.isActive = true
        }
        reviewButton.isHidden = onOpenRepaso == nil
        streakContainer.addArrangedSubview(streakCard)
        installReadingActions()
        buildImportBanner()
        updateLayoutForTextSize()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: HomeViewController, _) in
            controller.updateLayoutForTextSize()
        }
    }

    private func installWelcomeArtwork() {
        welcomeArtwork.image = nil
        welcome.isLayoutMarginsRelativeArrangement = true
        welcome.directionalLayoutMargins = .init(top: 17, leading: 15, bottom: 9, trailing: 15)
        welcomeArtwork.accessibilityElementsHidden = true
        let art = welcomeMargi
        art.accessibilityIdentifier = "Inicio.Margi"
        art.translatesAutoresizingMaskIntoConstraints = false
        welcomeArtwork.addSubview(art)
        let preferredArtWidth = art.widthAnchor.constraint(equalTo: welcomeArtwork.widthAnchor)
        preferredArtWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            art.centerXAnchor.constraint(equalTo: welcomeArtwork.centerXAnchor),
            art.widthAnchor.constraint(lessThanOrEqualTo: welcomeArtwork.widthAnchor),
            art.widthAnchor.constraint(lessThanOrEqualToConstant: 172),
            preferredArtWidth,
            art.topAnchor.constraint(equalTo: welcomeArtwork.topAnchor),
            art.bottomAnchor.constraint(equalTo: welcomeArtwork.bottomAnchor),
        ])
    }

    private func installReadingActions() {
        let buttons: [UIButton] = [importShortcut, goToLibraryButton, reviewButton]
        for button in buttons {
            button.backgroundColor = .clear
            button.setTitle(nil, for: .normal)
            button.contentHorizontalAlignment = .leading
        }
        contentStack.setCustomSpacing(12, after: ritualScene)
        contentStack.setCustomSpacing(4, after: shortcuts)
    }

    private func updateLayoutForTextSize() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        Theme.style(headingLabel, as: .largeTitle, weight: .bold, pointSize: usesCompactRitual ? 31 : 37)
        welcome.axis = largeText ? .vertical : .horizontal
        welcome.alignment = largeText ? .fill : .center
        welcomeArtworkWidth?.isActive = !largeText
        continueCard.useVerticalLayout(largeText)
        emptyLibraryCard.useVerticalLayout(largeText)
        shortcuts.axis = largeText ? .vertical : .horizontal
        shortcuts.distribution = largeText ? .fill : .fillEqually

        var importAction = Companion.action(
            "Importar texto", symbol: "square.and.arrow.down", fill: Companion.elevated, foreground: Companion.warningText
        )
        importAction.cornerStyle = .medium
        importShortcut.configuration = importAction
        var reviewAction = Companion.action(
            "Preparar repaso", symbol: "checkmark.square", fill: Companion.selection, foreground: Companion.marginal
        )
        reviewAction.cornerStyle = .medium
        reviewButton.configuration = reviewAction
        goToLibraryButton.configuration = Companion.link("Elegir otro texto", symbol: "books.vertical")
    }

    /// The direct initializer is still supported. The app uses the same
    /// controls laid out in the Inicio scene.
    private func buildProgrammaticLayout() {
        wordmarkLabel.text = "Margen"

        let brand = UIStackView(arrangedSubviews: [brandIcon, wordmarkLabel])
        brand.alignment = .center
        brand.spacing = MargenTheme.Spacing.s
        brand.addArrangedSubview(accountButton)
        let header = UIStackView(arrangedSubviews: [brand, identityDivider])
        header.axis = .vertical
        header.spacing = 8

        let copy = UIStackView(arrangedSubviews: [headingLabel, introLabel])
        copy.axis = .vertical
        copy.spacing = 7
        welcome.addArrangedSubview(copy)
        welcome.addArrangedSubview(welcomeArtwork)
        welcome.spacing = 6
        welcomeArtworkWidth = welcomeArtwork.widthAnchor.constraint(
            equalTo: welcome.layoutMarginsGuide.widthAnchor, multiplier: 0.4
        )
        ritualScene.content.addArrangedSubview(welcome)
        ritualScene.content.addArrangedSubview(continueCard)
        ritualScene.content.addArrangedSubview(emptyLibraryCard)
        let shortcutButtons: [UIButton] = [importShortcut, reviewButton]
        shortcutButtons.forEach(shortcuts.addArrangedSubview)
        shortcuts.spacing = 7
        streakContainer.axis = .vertical

        let sections: [UIView] = [header, ritualScene, shortcuts, goToLibraryButton, streakContainer]
        sections.forEach(contentStack.addArrangedSubview)
        contentStack.axis = .vertical
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)

        let viewportBottom = scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        viewportBottomConstraint = viewportBottom
        let content = scrollView.contentLayoutGuide
        let leading = contentStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Theme.margin)
        let trailing = contentStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Theme.margin)
        contentLeading = leading
        contentTrailing = trailing
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            leading,
            trailing,
            contentStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            identityDivider.heightAnchor.constraint(equalToConstant: 1),
            welcomeArtwork.heightAnchor.constraint(equalToConstant: 146),
            accountButton.widthAnchor.constraint(equalToConstant: 44),
            accountButton.heightAnchor.constraint(equalToConstant: 44),
            brandIcon.widthAnchor.constraint(equalToConstant: 32),
            brandIcon.heightAnchor.constraint(equalToConstant: 32),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            viewportBottom,
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        accountButton.addTarget(self, action: #selector(openAccount), for: .primaryActionTriggered)
        continueCard.addTarget(self, action: #selector(openLatest), for: .touchUpInside)
        emptyLibraryCard.addTarget(self, action: #selector(openLibrary), for: .touchUpInside)
        importShortcut.addTarget(self, action: #selector(importFile), for: .touchUpInside)
        goToLibraryButton.addTarget(self, action: #selector(openLibrary), for: .touchUpInside)
        reviewButton.addTarget(self, action: #selector(openRepaso), for: .touchUpInside)
    }

    private func buildImportBanner() {
        Theme.style(bannerTitleLabel, as: .subheadline, weight: .semibold)
        Theme.style(bannerDetailLabel, as: .footnote)
        bannerTitleLabel.textColor = Companion.text
        bannerDetailLabel.textColor = Companion.muted
        bannerProgress.progressTintColor = Companion.olive
        bannerSpinner.color = Companion.olive

        let stack = UIStackView(arrangedSubviews: [
            bannerTitleLabel,
            bannerProgress,
            bannerSpinner,
            bannerDetailLabel,
        ])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = MargenTheme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(
            top: MargenTheme.Spacing.l, left: MargenTheme.Spacing.l,
            bottom: MargenTheme.Spacing.l, right: MargenTheme.Spacing.l
        )

        importBanner.addSubview(stack)
        importBanner.backgroundColor = Companion.surface
        importBanner.layer.cornerRadius = 10
        importBanner.layer.cornerCurve = .continuous
        importBanner.translatesAutoresizingMaskIntoConstraints = false

        contentStack.insertArrangedSubview(importBanner, at: 1)
        let bottom = stack.bottomAnchor.constraint(equalTo: importBanner.bottomAnchor)
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: importBanner.topAnchor),
            bottom,
            stack.leadingAnchor.constraint(equalTo: importBanner.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: importBanner.trailingAnchor),
        ])
        importBanner.isAccessibilityElement = true
    }

    // MARK: - Rendering

    private func renderDocuments() {
        let documents = fetchedResultsController.fetchedObjects ?? []
        let latest = documents.first
        latestDocument = latest
        let savedPosition = latest?.resumableParagraphID != nil
        headingLabel.text = latest == nil ? "Tu primera historia" : "Vuelve a tu historia"
        introLabel.text = if latest == nil {
            "Tu biblioteca empieza con un libro."
        } else if savedPosition {
            "Continúa donde lo dejaste."
        } else {
            "Tienes una lectura lista para empezar."
        }
        continueCard.isHidden = latest == nil
        emptyLibraryCard.isHidden = latest != nil
        goToLibraryButton.isHidden = latest == nil
        if let latest {
            let place = savedPosition ? savedPlace(for: latest) ?? "Posición guardada" : nil
            let details = "\(latest.format.displayName) · \(subtitle(for: latest, hasSavedPosition: savedPosition))"
            continueCard.apply(
                title: latest.title,
                detail: details,
                savedSection: place,
                action: savedPosition ? "Continuar leyendo" : "Comenzar a leer",
                document: latest
            )
        }
    }

    private func renderImportBanner() {
        guard let job = importer.job, job.state == .importing else {
            importShortcut.isEnabled = !importer.hasActiveJob
            importBanner.isHidden = true
            bannerSpinner.stopAnimating()
            return
        }
        importShortcut.isEnabled = false
        importBanner.isHidden = false
        bannerTitleLabel.text = job.title
        if job.total > 0 {
            bannerProgress.isHidden = false
            bannerProgress.setProgress(Float(job.fraction), animated: !UIAccessibility.isReduceMotionEnabled)
            bannerSpinner.isHidden = true
            bannerSpinner.stopAnimating()
            bannerDetailLabel.text = "Importando \(job.completed) de \(job.total)…"
        } else {
            bannerProgress.isHidden = true
            bannerSpinner.isHidden = false
            bannerSpinner.startAnimating()
            bannerDetailLabel.text = "Preparando el archivo…"
        }
        importBanner.accessibilityLabel = [bannerTitleLabel.text, bannerDetailLabel.text]
            .compactMap { $0 }
            .joined(separator: ". ")
    }

    // MARK: - Actions

    @IBAction private func openAccount() { onOpenAccount?() }

    @IBAction private func openLibrary() { onOpenLibrary() }

    @IBAction private func importFile() { (onImport ?? onOpenLibrary)() }

    @IBAction private func openRepaso() { onOpenRepaso?() }

    @IBAction private func openLatest() {
        guard let latestDocument else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        onOpenReader(latestDocument.id)
    }

    private func runVisibleMotion() {
        guard isShowingHome, let window = viewIfLoaded?.window,
              UIApplication.shared.applicationState == .active,
              window.windowScene.map({ $0.activationState == .foregroundActive }) ?? true else { return }

        if let milestone = streak.celebration {
            // A newly persisted milestone takes priority if Inicio and the
            // milestone arrive in the same frame. Leave greeting available
            // for the next presentation rather than interrupting the hito.
            hasCelebratedDuringAppearance = true
            view.layoutIfNeeded()
            let cardFrame = streakCard.convert(streakCard.bounds, to: scrollView)
            streakCard.presentMilestone(milestone, animated: scrollView.bounds.intersects(cardFrame))
            streak.dismissCelebration()
        } else if !hasGreeted && !hasCelebratedDuringAppearance {
            hasGreeted = true
            welcomeMargi.play(.greeting)
        }
    }

    // MARK: - Subtitles

    private func subtitle(for document: ReadingDocument, hasSavedPosition: Bool) -> String {
        if document.importState == .importing {
            return document.importTotal > 0
                ? "Importando \(document.importCursor) de \(document.importTotal)"
                : "Importando"
        }
        if document.importState == .partial {
            return "Importación incompleta"
        }
        if document.importState == .failed {
            return "Importación con error"
        }
        if hasSavedPosition {
            return "Guardado"
        }
        return "Sin empezar"
    }

    /// Chapter or page of the saved position, only when it is actually
    /// reachable from the saved paragraph.
    private func savedPlace(for document: ReadingDocument) -> String? {
        guard let id = document.resumableParagraphID else { return nil }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "id == %@ AND document == %@", id as CVarArg, document)
        request.fetchLimit = 1
        guard let paragraph = try? context.fetch(request).first else { return nil }
        if document.format == .pdf {
            let page = paragraph.sectionIndex + 1
            return page > 0 && document.importTotal >= page
                ? "Página \(page) de \(document.importTotal)"
                : "Página \(page)"
        }
        if let title = paragraph.sectionTitle, !title.isEmpty {
            return title
        }
        if document.format == .epub {
            return "Capítulo \(paragraph.sectionIndex + 1)"
        }
        return nil
    }
}

extension HomeViewController: NSFetchedResultsControllerDelegate {
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        renderDocuments()
    }
}

/// The warm folio keeps the hero and its reading action in one surface.
final class HomeRitualScene: UIView {
    @IBOutlet private(set) var content: UIStackView! = UIStackView()
    private let backdrop = UIView()
    private let heroBackdrop = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        content.axis = .vertical
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        styleBackdrop()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        // The decoration reads the laid-out hero height. Start without the
        // canvas frames so the preview cannot define its first clipping area.
        content.frame = .zero
        content.arrangedSubviews.first?.frame = .zero
        styleBackdrop()
    }

    private func styleBackdrop() {
        backgroundColor = MargenTheme.Companion.ritual
        layer.cornerRadius = 23
        layer.cornerCurve = .continuous
        clipsToBounds = true

        heroBackdrop.clipsToBounds = true
        heroBackdrop.isUserInteractionEnabled = false
        heroBackdrop.accessibilityElementsHidden = true
        backdrop.backgroundColor = MargenTheme.Companion.ritualShade
        heroBackdrop.addSubview(backdrop)
        insertSubview(heroBackdrop, belowSubview: content)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let hero = content.arrangedSubviews.first?.bounds.height ?? 0
        heroBackdrop.frame = CGRect(x: 0, y: 0, width: bounds.width, height: hero)
        let diameter = bounds.width * 0.86
        backdrop.frame = CGRect(
            x: effectiveUserInterfaceLayoutDirection == .rightToLeft
                ? -diameter * 0.20 : bounds.width - diameter * 0.80,
            y: max(18, hero - diameter * 0.43), width: diameter, height: diameter
        )
        backdrop.layer.cornerRadius = diameter / 2
    }
}

/// The whole card opens the current document or the library.
final class HomeReadingCard: UIButton {
    private typealias Style = MargenTheme.Companion
    private let overlineLabel = UILabel()
    private let headingLabel = UILabel()
    private let detailLabel = UILabel()
    private let sectionLabel = UILabel()
    private let actionLabel = UILabel()
    private let artwork = CompanionDocumentArtworkView()
    private let cover = UIView()
    private let feature = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildContent()
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.76 : 1 }
    }

    func apply(
        title: String, detail: String, savedSection: String? = nil, action: String, document: ReadingDocument? = nil
    ) {
        setTitle(nil, for: .normal)
        overlineLabel.isHidden = document == nil
        overlineLabel.text = document?.resumableParagraphID != nil ? "Lectura actual" : "En tu biblioteca"
        headingLabel.text = title
        detailLabel.text = detail
        sectionLabel.text = savedSection.map { Style.displaySectionTitle($0) }
        sectionLabel.isHidden = savedSection == nil
        actionLabel.text = action
        cover.isHidden = document == nil
        if let document { artwork.configure(document) }
        accessibilityLabel = [title, detail, savedSection].compactMap { $0 }.joined(separator: ". ")
        accessibilityHint = action
    }

    func useVerticalLayout(_ vertical: Bool) {
        feature.axis = vertical ? .vertical : .horizontal
        feature.alignment = vertical ? .fill : .center
        sectionLabel.numberOfLines = vertical ? 0 : 1
        sectionLabel.lineBreakMode = vertical ? .byWordWrapping : .byTruncatingTail
    }

    private func buildContent() {
        isAccessibilityElement = true
        accessibilityTraits = .button
        let typography = Style.Typography.self
        typography.style(overlineLabel, as: .caption1, weight: .semibold)
        overlineLabel.textColor = Style.ritualDetail
        typography.style(headingLabel, as: .title2, weight: .bold, pointSize: 24)
        headingLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headingLabel.lineBreakMode = .byWordWrapping
        typography.style(detailLabel, as: .footnote, weight: .semibold)
        detailLabel.accessibilityIdentifier = "Inicio.EstadoLectura"
        typography.style(sectionLabel, as: .caption1)
        sectionLabel.accessibilityIdentifier = "Inicio.PosiciónGuardada"
        typography.style(actionLabel, as: .subheadline, weight: .bold)
        actionLabel.accessibilityIdentifier = "Inicio.AcciónLectura"
        headingLabel.textColor = Style.ritualText
        detailLabel.textColor = Style.ritualDetail
        sectionLabel.textColor = Style.ritualDetail
        actionLabel.textColor = Style.ink

        let arrow = UIImageView(image: UIImage(systemName: "arrow.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        arrow.tintColor = Style.ink
        arrow.contentMode = .center
        let action = UIStackView(arrangedSubviews: [actionLabel, arrow])
        action.alignment = .center
        action.spacing = 9
        action.isLayoutMarginsRelativeArrangement = true
        action.directionalLayoutMargins = .init(top: 9, leading: 12, bottom: 9, trailing: 12)
        action.backgroundColor = Style.marker
        action.layer.cornerRadius = 19
        action.layer.cornerCurve = .continuous

        cover.addSubview(artwork)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        let left = artwork.leadingAnchor.constraint(equalTo: cover.leadingAnchor)
        let right = artwork.trailingAnchor.constraint(lessThanOrEqualTo: cover.trailingAnchor)
        let preferredRight = artwork.trailingAnchor.constraint(equalTo: cover.trailingAnchor)
        preferredRight.priority = .defaultHigh
        let coverBottom = artwork.bottomAnchor.constraint(equalTo: cover.bottomAnchor)
        coverBottom.priority = UILayoutPriority(999)
        right.priority = UILayoutPriority(999)
        let metadata = UIStackView(arrangedSubviews: [detailLabel, sectionLabel])
        metadata.axis = .vertical
        metadata.spacing = 2
        let actionRow = UIStackView(arrangedSubviews: [action, UIView()])
        let copy = UIStackView(arrangedSubviews: [overlineLabel, headingLabel, metadata, actionRow])
        copy.axis = .vertical
        copy.spacing = 6
        copy.setCustomSpacing(11, after: metadata)
        feature.addArrangedSubview(cover)
        feature.addArrangedSubview(copy)
        feature.alignment = .center
        feature.spacing = 14
        cover.accessibilityIdentifier = "Inicio.Portada"

        let content = UIStackView(arrangedSubviews: [Style.divider(), feature])
        content.axis = .vertical
        content.spacing = 10
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = .init(top: 0, leading: 13, bottom: 14, trailing: 13)
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        addSubview(content)

        let bottom = content.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom.priority = UILayoutPriority(999)
        let artWidth = artwork.widthAnchor.constraint(equalToConstant: 102)
        NSLayoutConstraint.activate([
            arrow.widthAnchor.constraint(equalToConstant: 18),
            arrow.heightAnchor.constraint(equalToConstant: 18),
            action.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            artWidth, left, right, preferredRight,
            artwork.topAnchor.constraint(equalTo: cover.topAnchor),
            coverBottom,
            artwork.heightAnchor.constraint(equalToConstant: 148),
            content.topAnchor.constraint(equalTo: topAnchor),
            bottom,
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}

/// Storyboard shortcuts use plain native button configurations.
final class HomeShortcutCard: UIButton {}
