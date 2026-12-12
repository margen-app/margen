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

    private let welcome = UIStackView()
    private let welcomeMargi = MargiView(context: .welcome)
    private var welcomeArtworkWidth: NSLayoutConstraint?
    private var contentLeading: NSLayoutConstraint?
    private var contentTrailing: NSLayoutConstraint?

    private let streakCard: StreakCardView
    private let importBanner = UIView()

    // Import banner internals.
    private let bannerTitleLabel = UILabel()
    private let bannerProgress = UIProgressView(progressViewStyle: .default)
    private let bannerSpinner = UIActivityIndicatorView(style: .medium)
    private let bannerDetailLabel = UILabel()

    private var celebrationView: StreakCelebrationView?
    private var cancellables: Set<AnyCancellable> = []
    private var latestDocument: ReadingDocument?
    private var hasSavedReadingPosition = false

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

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Inicio requires an injected context and importer") }

    override func viewDidLoad() {
        super.viewDidLoad()
        if contentStack.superview == nil {
            buildProgrammaticLayout()
        }
        constrainScrollContent()
        styleLayout()
        installAccountButton()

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
                guard let self else { return }
                if let milestone, self.celebrationView == nil {
                    self.presentCelebration(milestone)
                } else if milestone == nil {
                    self.celebrationView?.removeFromSuperview()
                    self.celebrationView = nil
                }
            }
            .store(in: &cancellables)

        renderDocuments()
        renderImportBanner()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let availableWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let inset = Theme.columnInset(for: availableWidth)
        if contentLeading?.constant != inset {
            contentLeading?.constant = inset
            contentTrailing?.constant = -inset
        }
    }

    // MARK: - Layout

    private func installAccountButton() {
        guard let onOpenAccount, let brand = wordmarkLabel.superview as? UIStackView else { return }
        let button = UIButton(type: .system, primaryAction: UIAction { _ in onOpenAccount() })
        var appearance = UIButton.Configuration.plain()
        appearance.image = UIImage(systemName: "person.crop.circle")
        appearance.baseForegroundColor = Companion.text
        appearance.background.backgroundColor = Companion.inset
        appearance.cornerStyle = .capsule
        button.configuration = appearance
        button.accessibilityLabel = "Cuenta"
        button.accessibilityIdentifier = "Inicio.Cuenta"
        button.accessibilityHint = "Abre el inicio de sesión y las estadísticas opcionales."
        wordmarkLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        brand.addArrangedSubview(button)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 44),
            button.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func constrainScrollContent() {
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

        // Both content edges are required so stack/button fitting cannot shrink the column.
        contentStack.translatesAutoresizingMaskIntoConstraints = false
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
        ])
    }

    private func styleLayout() {
        view.backgroundColor = Companion.canvas
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false

        Theme.styleMark(brandIcon)
        Theme.style(wordmarkLabel, as: .headline, weight: .bold, pointSize: 18)
        wordmarkLabel.textColor = Companion.text

        Theme.style(headingLabel, as: .largeTitle, weight: .bold, pointSize: 44)
        headingLabel.textColor = Companion.text
        headingLabel.accessibilityTraits.insert(.header)
        Theme.style(introLabel, as: .subheadline)
        introLabel.textColor = Companion.muted
        introLabel.accessibilityIdentifier = "Inicio.Descripción"
        installWelcome()
        emptyLibraryCard.apply(
            title: "Tu primera lectura",
            detail: "Empieza con un texto de Biblioteca.",
            action: "Ir a Biblioteca"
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

    private func installWelcome() {
        guard let identity = headingLabel.superview as? UIStackView else { return }
        headingLabel.removeFromSuperview()
        introLabel.removeFromSuperview()
        let copy = UIStackView(arrangedSubviews: [headingLabel, introLabel])
        copy.axis = .vertical
        copy.spacing = 8
        let art = makeWelcomeArtwork()
        welcome.addArrangedSubview(copy)
        welcome.addArrangedSubview(art)
        welcome.spacing = 8
        identity.addArrangedSubview(welcome)
        identity.spacing = 14
        welcomeArtworkWidth = art.widthAnchor.constraint(equalTo: welcome.widthAnchor, multiplier: 0.37)
    }

    private func makeWelcomeArtwork() -> UIView {
        let scene = UIView()
        scene.accessibilityElementsHidden = true
        scene.heightAnchor.constraint(equalToConstant: 143).isActive = true
        let art = welcomeMargi
        art.accessibilityIdentifier = "Inicio.Margi"
        art.translatesAutoresizingMaskIntoConstraints = false
        scene.addSubview(art)
        let preferredArtWidth = art.widthAnchor.constraint(equalTo: scene.widthAnchor)
        preferredArtWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            art.centerXAnchor.constraint(equalTo: scene.centerXAnchor),
            art.widthAnchor.constraint(lessThanOrEqualTo: scene.widthAnchor),
            art.widthAnchor.constraint(lessThanOrEqualToConstant: 165),
            preferredArtWidth,
            art.topAnchor.constraint(equalTo: scene.topAnchor),
            art.bottomAnchor.constraint(equalTo: scene.bottomAnchor),
        ])
        return scene
    }

    private func installReadingActions() {
        let actions: [UIButton] = [importShortcut, goToLibraryButton, reviewButton]
        for button in actions {
            button.removeFromSuperview()
            button.setTitle(nil, for: .normal)
            button.contentHorizontalAlignment = .leading
        }
        shortcuts.axis = .vertical
        shortcuts.addArrangedSubview(importShortcut)
        if let index = contentStack.arrangedSubviews.firstIndex(of: emptyLibraryCard) {
            contentStack.insertArrangedSubview(goToLibraryButton, at: index + 1)
        }
        streakContainer.addArrangedSubview(reviewButton)
        streakContainer.setCustomSpacing(7, after: streakCard)
        contentStack.setCustomSpacing(2, after: continueCard)
        contentStack.setCustomSpacing(2, after: emptyLibraryCard)
    }

    private func updateLayoutForTextSize() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        welcome.axis = largeText ? .vertical : .horizontal
        welcome.alignment = largeText ? .fill : .bottom
        welcomeArtworkWidth?.isActive = !largeText
        continueCard.useVerticalLayout(largeText)
        emptyLibraryCard.useVerticalLayout(largeText)
        importShortcut.configuration = Companion.link("Importar un texto", symbol: "plus")
        goToLibraryButton.configuration = Companion.link("Elegir otro texto", symbol: "books.vertical")
        reviewButton.configuration = Companion.link("Repasar lo leído", symbol: "checkmark.circle")
    }

    /// The direct initializer is still supported. The app uses the same
    /// controls laid out in the Inicio scene.
    private func buildProgrammaticLayout() {
        wordmarkLabel.text = "Margen"
        headingLabel.text = "Mi Margen"
        introLabel.text = "Tu espacio para entender más."

        let brand = UIStackView(arrangedSubviews: [brandIcon, wordmarkLabel])
        brand.alignment = .center
        brand.spacing = MargenTheme.Spacing.s
        let header = UIStackView(arrangedSubviews: [brand, headingLabel, introLabel])
        header.axis = .vertical
        header.spacing = 12
        let shortcutButtons: [UIButton] = [importShortcut, goToLibraryButton, reviewButton]
        shortcutButtons.forEach(shortcuts.addArrangedSubview)
        shortcuts.spacing = 7
        streakContainer.axis = .vertical

        let sections: [UIView] = [header, continueCard, emptyLibraryCard, streakContainer, shortcuts]
        sections.forEach(contentStack.addArrangedSubview)
        contentStack.axis = .vertical
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)

        let viewportBottom = scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        viewportBottomConstraint = viewportBottom
        NSLayoutConstraint.activate([
            brandIcon.widthAnchor.constraint(equalToConstant: 32),
            brandIcon.heightAnchor.constraint(equalToConstant: 32),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            viewportBottom,
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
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
        hasSavedReadingPosition = latest?.resumableParagraphID != nil

        headingLabel.text = latest == nil ? "Haz espacio para leer" : "Vuelve a tu historia"
        introLabel.text = hasSavedReadingPosition
            ? "Continúa donde lo dejaste."
            : "Tu espacio para entender más."
        continueCard.isHidden = latest == nil
        emptyLibraryCard.isHidden = latest != nil
        goToLibraryButton.isHidden = latest == nil
        if let latest {
            let place = latest.importState == .ready ? savedPlace(for: latest) : nil
            let details = "\(latest.format.displayName) · \(subtitle(for: latest))"
            continueCard.apply(
                title: latest.title,
                detail: details,
                savedSection: place,
                action: hasSavedReadingPosition ? "Continuar leyendo" : "Comenzar a leer",
                document: latest
            )
        }
        updateWelcomePose()
    }

    private func renderImportBanner() {
        updateWelcomePose()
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

    private func updateWelcomePose() {
        let pose: MargiContext
        if importer.job?.state == .importing {
            pose = .importing
        } else {
            pose = hasSavedReadingPosition ? .resuming : .welcome
        }
        welcomeMargi.setContext(pose, animated: view.window != nil)
    }

    // MARK: - Actions

    @IBAction private func openLibrary() { onOpenLibrary() }

    @IBAction private func importFile() { (onImport ?? onOpenLibrary)() }

    @IBAction private func openRepaso() { onOpenRepaso?() }

    @IBAction private func openLatest() {
        guard let latestDocument else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        onOpenReader(latestDocument.id)
    }

    private func presentCelebration(_ milestone: Int) {
        let celebration = StreakCelebrationView(milestone: milestone) { [weak self] in
            self?.streak.dismissCelebration()
        }
        celebration.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(celebration)
        NSLayoutConstraint.activate([
            celebration.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            celebration.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            celebration.topAnchor.constraint(equalTo: view.topAnchor),
            celebration.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        celebrationView = celebration
    }

    // MARK: - Subtitles

    private func subtitle(for document: ReadingDocument) -> String {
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
        if hasSavedReadingPosition {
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

/// The whole card opens the current document or the library.
final class HomeReadingCard: UIButton {
    private typealias Style = MargenTheme.Companion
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
        typography.style(headingLabel, as: .title2, weight: .bold, pointSize: 25)
        headingLabel.lineBreakMode = .byWordWrapping
        typography.style(detailLabel, as: .footnote, weight: .semibold)
        detailLabel.accessibilityIdentifier = "Inicio.EstadoLectura"
        typography.style(sectionLabel, as: .caption1)
        sectionLabel.accessibilityIdentifier = "Inicio.PosiciónGuardada"
        typography.style(actionLabel, as: .subheadline, weight: .bold)
        actionLabel.accessibilityIdentifier = "Inicio.AcciónLectura"
        headingLabel.textColor = Style.text
        detailLabel.textColor = Style.olive
        sectionLabel.textColor = Style.muted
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
        action.layer.cornerRadius = 9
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
        let copy = UIStackView(arrangedSubviews: [headingLabel, metadata, action])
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
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        addSubview(content)

        let bottom = content.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom.priority = UILayoutPriority(999)
        let artWidth = artwork.widthAnchor.constraint(equalToConstant: 99)
        NSLayoutConstraint.activate([
            arrow.widthAnchor.constraint(equalToConstant: 18),
            arrow.heightAnchor.constraint(equalToConstant: 18),
            action.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            artWidth, left, right, preferredRight,
            artwork.topAnchor.constraint(equalTo: cover.topAnchor),
            coverBottom,
            artwork.heightAnchor.constraint(equalToConstant: 132),
            content.topAnchor.constraint(equalTo: topAnchor),
            bottom,
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}

/// Storyboard shortcuts use plain native button configurations.
final class HomeShortcutCard: UIButton {}
