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
    @IBOutlet private var goToLibraryButton: UIButton! = UIButton(type: .system)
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
        onOpenRepaso: (() -> Void)? = nil
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
        self.onOpenReader = onOpenReader
        self.onOpenRepaso = onOpenRepaso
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
        onOpenRepaso: @escaping () -> Void
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
        self.onOpenReader = onOpenReader
        self.onOpenRepaso = onOpenRepaso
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
        let inset = max(Theme.margin, (availableWidth - 600) / 2)
        contentLeading?.constant = inset
        contentTrailing?.constant = -inset
    }

    // MARK: - Layout

    private func constrainScrollContent() {
        // The viewport fixes the scrollable width. Both content edges are
        // required so stack/button fitting cannot shrink the reading column.
        scrollView.contentInsetAdjustmentBehavior = .never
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
            contentStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
        ])
    }

    private func styleLayout() {
        view.backgroundColor = Theme.canvas
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false

        Theme.style(wordmarkLabel, as: .subheadline, weight: .bold)
        wordmarkLabel.textColor = .label
        brandIcon.image = UIImage(
            systemName: "book.closed",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        )
        brandIcon.tintColor = Theme.ink
        brandIcon.backgroundColor = Theme.orange
        brandIcon.contentMode = .center
        brandIcon.layer.cornerRadius = 12
        brandIcon.layer.cornerCurve = .continuous
        brandIcon.accessibilityElementsHidden = true

        Theme.style(headingLabel, as: .largeTitle, weight: .heavy)
        headingLabel.accessibilityTraits.insert(.header)
        Theme.style(introLabel, as: .subheadline)
        introLabel.textColor = .secondaryLabel

        emptyLibraryCard.apply(
            eyebrow: "Primera lectura",
            title: "Importa tu primer texto",
            detail: "Abre Biblioteca para elegir un archivo.",
            action: "Ir a Biblioteca",
            symbol: "doc.badge.plus",
            fill: Theme.orange
        )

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
        goToLibraryButton.configuration = Theme.button("Mi biblioteca", symbol: "books.vertical", fill: Theme.lavender)
        reviewButton.configuration = Theme.button(
            "Repasar", symbol: "checkmark.circle", fill: Theme.action, foreground: .white
        )
    }

    /// The direct initializer is still supported. The app uses the same
    /// controls laid out in the Inicio scene.
    private func buildProgrammaticLayout() {
        wordmarkLabel.text = "Margen"
        headingLabel.text = "Mi Margen"
        introLabel.text = "Retoma tu lectura o elige un texto para empezar."

        let brand = UIStackView(arrangedSubviews: [brandIcon, wordmarkLabel])
        brand.alignment = .center
        brand.spacing = MargenTheme.Spacing.s
        let header = UIStackView(arrangedSubviews: [brand, headingLabel, introLabel])
        header.axis = .vertical
        header.spacing = MargenTheme.Spacing.s
        shortcuts.addArrangedSubview(goToLibraryButton)
        shortcuts.addArrangedSubview(reviewButton)
        shortcuts.spacing = MargenTheme.Spacing.m
        shortcuts.distribution = .fillEqually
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

        continueCard.isHidden = latest == nil
        emptyLibraryCard.isHidden = latest != nil
        goToLibraryButton.isHidden = latest == nil
        shortcuts.isHidden = goToLibraryButton.isHidden && reviewButton.isHidden

        if let latest {
            let details = [latest.format.displayName, subtitle(for: latest)].joined(separator: " · ")
            continueCard.apply(
                eyebrow: "Continuar leyendo",
                title: latest.title,
                detail: details,
                action: "Continuar",
                symbol: "book.closed",
                fill: Theme.orange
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
            return "Importando \(document.importCursor) de \(document.importTotal)"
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

/// One full-size native button, with readable title and document metadata.
final class HomeReadingCard: UIButton {
    private typealias Theme = MargenTheme.TabContent
    private let eyebrowLabel = UILabel()
    private let headingLabel = UILabel()
    private let detailLabel = UILabel()
    private let actionLabel = UILabel()
    private let documentIcon = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        buildContent()
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.8 : 1 }
    }

    func apply(eyebrow: String, title: String, detail: String, action: String, symbol: String, fill: UIColor) {
        setTitle(nil, for: .normal)
        eyebrowLabel.text = eyebrow
        headingLabel.text = title
        detailLabel.text = detail
        actionLabel.text = action
        documentIcon.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 23, weight: .medium)
        )
        backgroundColor = fill
        accessibilityLabel = [eyebrow, title, detail].joined(separator: ". ")
        accessibilityHint = action
    }

    private func buildContent() {
        layer.cornerRadius = Theme.radius
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button

        Theme.style(eyebrowLabel, as: .footnote, weight: .bold)
        Theme.style(headingLabel, as: .title1, weight: .heavy)
        Theme.style(detailLabel, as: .subheadline)
        Theme.style(actionLabel, as: .subheadline, weight: .bold)
        [eyebrowLabel, headingLabel, detailLabel, actionLabel].forEach { $0.textColor = Theme.ink }

        documentIcon.tintColor = Theme.ink
        documentIcon.backgroundColor = Theme.ink.withAlphaComponent(0.10)
        documentIcon.contentMode = .center
        documentIcon.layer.cornerRadius = 16
        documentIcon.layer.cornerCurve = .continuous
        let header = UIStackView(arrangedSubviews: [eyebrowLabel, documentIcon])
        header.alignment = .center
        header.spacing = MargenTheme.Spacing.m

        let arrow = UIImageView(image: UIImage(
            systemName: "arrow.forward",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        ))
        arrow.tintColor = .white
        arrow.backgroundColor = Theme.ink
        arrow.contentMode = .center
        arrow.layer.cornerRadius = 17

        let action = UIStackView(arrangedSubviews: [actionLabel, arrow])
        action.alignment = .center
        action.spacing = MargenTheme.Spacing.s

        let content = UIStackView(arrangedSubviews: [header, headingLabel, detailLabel, action])
        content.axis = .vertical
        content.spacing = MargenTheme.Spacing.s
        content.setCustomSpacing(MargenTheme.Spacing.m, after: detailLabel)
        content.translatesAutoresizingMaskIntoConstraints = false
        content.isUserInteractionEnabled = false
        content.accessibilityElementsHidden = true
        addSubview(content)

        let bottom = content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.margin)
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            documentIcon.widthAnchor.constraint(equalToConstant: 46),
            documentIcon.heightAnchor.constraint(equalToConstant: 46),
            arrow.widthAnchor.constraint(equalToConstant: 34),
            arrow.heightAnchor.constraint(equalToConstant: 34),
            content.topAnchor.constraint(equalTo: topAnchor, constant: Theme.margin),
            bottom,
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.margin),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.margin),
        ])
    }
}
