import Combine
import CoreData
import UIKit

/// Inicio shows the latest document, the reading calendar, and import progress.
final class HomeViewController: UIViewController {
    private let context: NSManagedObjectContext
    private let importer: ImportCoordinator
    private let streak: ReadingStreak
    private let onOpenLibrary: () -> Void
    private let onOpenReader: (UUID) -> Void
    private let onOpenRepaso: (() -> Void)?
    private let onOpenAccount: (() -> Void)?
    private typealias Theme = MargenTheme.TabContent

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
    @IBOutlet private var contentStack: UIStackView! = UIStackView()
    @IBOutlet private var wordmarkLabel: UILabel! = UILabel()
    @IBOutlet private var brandIcon: UIImageView! = UIImageView()
    @IBOutlet private var headingLabel: UILabel! = UILabel()
    @IBOutlet private var introLabel: UILabel! = UILabel()
    @IBOutlet private var continueCard: HomeReadingCard! = HomeReadingCard(frame: .zero)
    @IBOutlet private var emptyLibraryCard: HomeReadingCard! = HomeReadingCard(frame: .zero)
    @IBOutlet private var shortcuts: UIStackView! = UIStackView()
    @IBOutlet private var importShortcut: HomeShortcutCard! = HomeShortcutCard(frame: .zero)
    @IBOutlet private var secondaryShortcuts: UIStackView! = UIStackView()
    @IBOutlet private var goToLibraryButton: HomeShortcutCard! = HomeShortcutCard(frame: .zero)
    @IBOutlet private var reviewButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var streakContainer: UIStackView! = UIStackView()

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

    init(
        context: NSManagedObjectContext,
        importer: ImportCoordinator,
        streak: ReadingStreak,
        onOpenLibrary: @escaping () -> Void,
        onOpenReader: @escaping (UUID) -> Void,
        onOpenRepaso: (() -> Void)? = nil,
        onOpenAccount: (() -> Void)? = nil
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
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
        onOpenAccount: (() -> Void)? = nil
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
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
        appearance.baseForegroundColor = Theme.text
        appearance.background.backgroundColor = Theme.raisedSurface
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
        // The viewport already ends at the safe area above the tab bar.
        scrollView.contentInsetAdjustmentBehavior = .never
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
        view.backgroundColor = Theme.canvas
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false

        Theme.styleMark(brandIcon)
        Theme.style(wordmarkLabel, as: .footnote, weight: .semibold, pointSize: 12)
        wordmarkLabel.textColor = Theme.text

        Theme.style(headingLabel, as: .largeTitle, weight: .bold, pointSize: 36)
        headingLabel.textColor = Theme.text
        headingLabel.accessibilityTraits.insert(.header)
        Theme.style(introLabel, as: .subheadline)
        introLabel.textColor = Theme.secondaryText
        introLabel.accessibilityIdentifier = "Inicio.Descripción"
        if let identity = headingLabel.superview as? UIStackView {
            identity.setCustomSpacing(4, after: headingLabel)
        }

        emptyLibraryCard.apply(
            title: "Tu primera lectura",
            detail: "Elige un archivo en Biblioteca para empezar.",
            action: "Ir a Biblioteca",
            compact: true
        )
        importShortcut.apply(
            title: "Importar texto",
            detail: "Desde Biblioteca",
            asset: "ImportPapers",
            fill: Theme.orange,
            artworkHeight: 116
        )
        goToLibraryButton.apply(
            title: "Mi biblioteca",
            detail: nil,
            asset: "LibraryPapers",
            fill: Theme.lavender,
            artworkHeight: 98
        )

        contentStack.accessibilityIdentifier = "Inicio.Contenido"
        headingLabel.accessibilityIdentifier = "Inicio.Título"
        continueCard.accessibilityIdentifier = "Inicio.Continuar"
        emptyLibraryCard.accessibilityIdentifier = "Inicio.PrimeraLectura"
        importShortcut.accessibilityIdentifier = "Inicio.Importar"
        goToLibraryButton.accessibilityIdentifier = "Inicio.Biblioteca"
        reviewButton.accessibilityIdentifier = "Inicio.Repaso"
        let reviewHeight = reviewButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        reviewHeight.priority = UILayoutPriority(999)
        reviewHeight.isActive = true
        reviewButton.isHidden = onOpenRepaso == nil
        streakContainer.addArrangedSubview(streakCard)
        buildImportBanner()
        updateShortcuts()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: HomeViewController, _) in
            self.updateShortcuts()
        }
    }

    private func updateShortcuts() {
        let largeText = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        shortcuts.axis = largeText ? .vertical : .horizontal
        shortcuts.distribution = largeText ? .fill : .fillEqually
        continueCard.useVerticalLayout(largeText)
        emptyLibraryCard.useVerticalLayout(largeText)
        reviewButton.configuration = Theme.button(
            "Repasar", symbol: "arrow.forward", fill: Theme.action, foreground: .white, compact: true
        )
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
        secondaryShortcuts.axis = .vertical
        secondaryShortcuts.spacing = MargenTheme.Spacing.s
        secondaryShortcuts.addArrangedSubview(goToLibraryButton)
        secondaryShortcuts.addArrangedSubview(reviewButton)
        shortcuts.addArrangedSubview(importShortcut)
        shortcuts.addArrangedSubview(secondaryShortcuts)
        shortcuts.spacing = MargenTheme.Spacing.s
        streakContainer.axis = .vertical

        let sections: [UIView] = [header, continueCard, emptyLibraryCard, shortcuts, streakContainer]
        sections.forEach(contentStack.addArrangedSubview)
        contentStack.axis = .vertical
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            brandIcon.widthAnchor.constraint(equalToConstant: 32),
            brandIcon.heightAnchor.constraint(equalToConstant: 32),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        continueCard.addTarget(self, action: #selector(openLatest), for: .touchUpInside)
        emptyLibraryCard.addTarget(self, action: #selector(openLibrary), for: .touchUpInside)
        importShortcut.addTarget(self, action: #selector(openLibrary), for: .touchUpInside)
        goToLibraryButton.addTarget(self, action: #selector(openLibrary), for: .touchUpInside)
        reviewButton.addTarget(self, action: #selector(openRepaso), for: .touchUpInside)
    }

    private func buildImportBanner() {
        Theme.style(bannerTitleLabel, as: .subheadline, weight: .semibold)
        Theme.style(bannerDetailLabel, as: .footnote)
        bannerDetailLabel.textColor = .secondaryLabel
        bannerProgress.progressTintColor = Theme.accentText
        bannerSpinner.color = Theme.accentText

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
        importBanner.backgroundColor = Theme.surface
        importBanner.layer.cornerRadius = Theme.radius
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

        introLabel.text = latest?.resumableParagraphID != nil
            ? "Continúa donde lo dejaste."
            : "Tu espacio para entender más."
        continueCard.isHidden = latest == nil
        emptyLibraryCard.isHidden = latest != nil
        if let latest {
            let details = [latest.format.displayName, subtitle(for: latest)].joined(separator: " · ")
            continueCard.apply(
                title: latest.title,
                detail: details,
                action: latest.resumableParagraphID == nil ? "Comenzar a leer" : "Continuar leyendo"
            )
        }
    }

    private func renderImportBanner() {
        guard let job = importer.job, job.state == .importing else {
            importBanner.isHidden = true
            return
        }
        importBanner.isHidden = false
        bannerTitleLabel.text = job.title
        if job.total > 0 {
            bannerProgress.isHidden = false
            bannerProgress.setProgress(Float(job.fraction), animated: true)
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

    @IBAction private func openLibrary() { onOpenLibrary() }

    @IBAction private func openRepaso() { onOpenRepaso?() }

    @IBAction private func openLatest() {
        guard let latestDocument else { return }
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

    /// Distinguishes saved reading (with its place when known), a not-started
    /// document, and an incomplete import — without a fake percentage.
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
        if document.resumableParagraphID != nil {
            if let place = savedPlace(for: document) {
                return "Guardado · \(place)"
            }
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
            return "Página \(paragraph.sectionIndex + 1)"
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
    private typealias Theme = MargenTheme.TabContent
    private let headingLabel = UILabel()
    private let detailLabel = UILabel()
    private let actionLabel = UILabel()
    private let artwork = UIImageView(image: UIImage(named: "ReadingBook"))
    private let content = UIStackView()
    private var artworkWidth: NSLayoutConstraint?
    private var artworkHeight: NSLayoutConstraint?
    private var compact = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildContent()
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.82 : 1 }
    }

    func apply(title: String, detail: String, action: String, compact: Bool = false) {
        setTitle(nil, for: .normal)
        self.compact = compact
        headingLabel.text = title
        detailLabel.text = detail
        actionLabel.text = action
        accessibilityLabel = [title, detail].joined(separator: ". ")
        accessibilityHint = action
        useVerticalLayout(traitCollection.preferredContentSizeCategory.isAccessibilityCategory)
    }

    func useVerticalLayout(_ vertical: Bool) {
        content.axis = vertical ? .vertical : .horizontal
        artworkHeight?.constant = compact ? 76 : 104
        artworkWidth?.isActive = !vertical
        content.alignment = vertical ? .fill : .center
    }

    private func buildContent() {
        backgroundColor = Theme.raisedSurface
        layer.cornerRadius = Theme.radius
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button

        Theme.style(headingLabel, as: .title2, weight: .bold, pointSize: 23)
        headingLabel.textColor = Theme.text
        Theme.style(detailLabel, as: .footnote)
        detailLabel.textColor = Theme.secondaryText
        Theme.style(actionLabel, as: .footnote, weight: .semibold)
        actionLabel.textColor = Theme.onContrastAction

        let arrow = UIImageView(image: UIImage(systemName: "arrow.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        arrow.tintColor = Theme.onContrastAction
        arrow.contentMode = .center
        let action = UIStackView(arrangedSubviews: [actionLabel, arrow])
        action.alignment = .center
        action.spacing = 6
        action.isLayoutMarginsRelativeArrangement = true
        action.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 13, bottom: 10, trailing: 12)
        action.backgroundColor = Theme.contrastAction
        action.layer.cornerRadius = 18
        action.layer.cornerCurve = .continuous

        let copy = UIStackView(arrangedSubviews: [headingLabel, detailLabel, action])
        copy.axis = .vertical
        copy.alignment = .leading
        copy.spacing = 6
        copy.setCustomSpacing(12, after: detailLabel)

        artwork.contentMode = .scaleAspectFit
        artworkWidth = artwork.widthAnchor.constraint(equalTo: content.widthAnchor, multiplier: 0.38)
        artworkWidth?.priority = UILayoutPriority(999)
        artworkHeight = artwork.heightAnchor.constraint(equalToConstant: 104)
        artworkHeight?.priority = UILayoutPriority(999)
        artworkHeight?.isActive = true

        content.addArrangedSubview(copy)
        content.addArrangedSubview(artwork)
        artworkWidth?.isActive = true
        content.alignment = .center
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        addSubview(content)

        let bottom = content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -17)
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            arrow.widthAnchor.constraint(equalToConstant: 12),
            arrow.heightAnchor.constraint(equalToConstant: 14),
            content.topAnchor.constraint(equalTo: topAnchor, constant: 17),
            bottom,
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 17),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -15),
        ])
    }
}

/// Illustrated shortcuts retain native button events and present one VoiceOver element each.
final class HomeShortcutCard: UIButton {
    private typealias Theme = MargenTheme.TabContent
    private let heading = UILabel()
    private let detail = UILabel()
    private let artwork = UIImageView()
    private var artworkHeight: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildContent()
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.82 : 1 }
    }

    func apply(title: String, detail: String?, asset: String, fill: UIColor, artworkHeight: CGFloat) {
        setTitle(nil, for: .normal)
        heading.text = title
        self.detail.text = detail
        self.detail.isHidden = detail == nil
        artwork.image = UIImage(named: asset)
        self.artworkHeight?.constant = artworkHeight
        backgroundColor = fill
        accessibilityLabel = title
        accessibilityHint = detail
    }

    private func buildContent() {
        layer.cornerRadius = Theme.tileRadius
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button

        let arrow = UIImageView(image: UIImage(systemName: "arrow.up.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        arrow.tintColor = Theme.ink
        arrow.backgroundColor = .white
        arrow.contentMode = .center
        arrow.layer.cornerRadius = 16
        let spacer = UIView()
        spacer.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let top = UIStackView(arrangedSubviews: [spacer, arrow])
        top.alignment = .center
        artwork.contentMode = .scaleAspectFit
        Theme.style(heading, as: .headline, weight: .bold, pointSize: 17)
        Theme.style(detail, as: .caption1, weight: .medium)
        heading.textColor = Theme.ink
        detail.textColor = Theme.ink

        let content = UIStackView(arrangedSubviews: [top, artwork, heading, detail])
        content.axis = .vertical
        content.spacing = 3
        content.setCustomSpacing(7, after: artwork)
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        addSubview(content)

        let height = artwork.heightAnchor.constraint(greaterThanOrEqualToConstant: 96)
        artworkHeight = height
        NSLayoutConstraint.activate([
            arrow.widthAnchor.constraint(equalToConstant: 32),
            arrow.heightAnchor.constraint(equalToConstant: 32),
            height,
            content.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
        ])
    }
}
