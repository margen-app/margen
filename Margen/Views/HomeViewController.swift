import Combine
import CoreData
import UIKit

/// Root of the **Inicio** tab: the streak card, one dominant continue-reading
/// card (or the empty-library call to action), and the import banner while a
/// job is running. The large title owns the screen name.
final class HomeViewController: UIViewController {
    private let context: NSManagedObjectContext
    private let importer: ImportCoordinator
    private let streak: ReadingStreak
    private let onOpenLibrary: () -> Void
    private let onOpenReader: (UUID) -> Void
    private let onOpenAccount: () -> Void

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

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let streakCard: StreakCardView
    private let continueCard = UIView()
    private let emptyLibraryView = UIView()
    private let goToLibraryButton = UIButton(type: .system)
    private let importBanner = UIView()

    // Continue-card labels, refreshed by `renderDocuments`.
    private let continueTitleLabel = UILabel()
    private let continueSubtitleLabel = UILabel()
    private let emptyLibraryButton = UIButton(type: .system)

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
        onOpenAccount: @escaping () -> Void
    ) {
        self.context = context
        self.importer = importer
        self.streak = streak
        self.onOpenLibrary = onOpenLibrary
        self.onOpenReader = onOpenReader
        self.onOpenAccount = onOpenAccount
        self.streakCard = StreakCardView(streak: streak)
        super.init(nibName: nil, bundle: nil)
        title = AppTab.inicio.title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildLayout()
        buildAccountButton()

        try? fetchedResultsController.performFetch()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.renderImportBanner() }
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

    // MARK: - Layout

    private func buildAccountButton() {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "person.crop.circle"),
            primaryAction: UIAction { [weak self] _ in self?.onOpenAccount() }
        )
        item.accessibilityLabel = "Cuenta"
        item.accessibilityHint = "Abre el inicio de sesión y las estadísticas opcionales."
        navigationItem.rightBarButtonItem = item
    }

    private func buildLayout() {
        view.backgroundColor = .systemBackground

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.xl
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        streakCard.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(streakCard)

        buildContinueCard()
        buildEmptyLibrary()
        buildGoToLibraryButton()
        buildImportBanner()

        // On narrow screens the column hugs the frame; on wide ones it is
        // capped at 620 pt and centered, like the previous `maxWidth` frame.
        let widthFallback = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor,
            constant: -MargenTheme.contentMargin * 2
        )
        widthFallback.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 620),
            contentStack.leadingAnchor.constraint(
                greaterThanOrEqualTo: scrollView.contentLayoutGuide.leadingAnchor,
                constant: MargenTheme.contentMargin
            ),
            contentStack.trailingAnchor.constraint(
                lessThanOrEqualTo: scrollView.contentLayoutGuide.trailingAnchor,
                constant: -MargenTheme.contentMargin
            ),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            widthFallback,
        ])
    }

    private func buildContinueCard() {
        let kicker = UIStackView(arrangedSubviews: [
            makeIcon("book", 16, .secondaryLabel),
            makeLabel("Continuar leyendo", .footnote, .semibold, .secondaryLabel),
        ])
        kicker.axis = .horizontal
        kicker.spacing = 6
        kicker.alignment = .center

        continueTitleLabel.numberOfLines = 0
        continueTitleLabel.font = MargenTheme.serif(.title2, weight: .semibold)
        continueTitleLabel.textColor = .label
        continueTitleLabel.adjustsFontForContentSizeCategory = true

        continueSubtitleLabel.numberOfLines = 0
        continueSubtitleLabel.font = MargenTheme.sans(.subheadline)
        continueSubtitleLabel.textColor = .secondaryLabel
        continueSubtitleLabel.adjustsFontForContentSizeCategory = true

        let continueRow = UIStackView(arrangedSubviews: [
            makeLabel("Continuar", .subheadline, .semibold, MargenTheme.accent),
            makeIcon("arrow.forward", 16, MargenTheme.accent),
        ])
        continueRow.axis = .horizontal
        continueRow.spacing = MargenTheme.Spacing.s

        let stack = UIStackView(arrangedSubviews: [kicker, continueTitleLabel, continueSubtitleLabel, continueRow])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(
            top: MargenTheme.Spacing.l, left: MargenTheme.Spacing.l,
            bottom: MargenTheme.Spacing.l, right: MargenTheme.Spacing.l
        )

        continueCard.addSubview(stack)
        continueCard.backgroundColor = MargenTheme.accent.withAlphaComponent(0.10)
        continueCard.layer.cornerRadius = MargenTheme.cardRadius
        continueCard.layer.cornerCurve = .continuous
        continueCard.layer.borderWidth = 1
        continueCard.layer.borderColor = MargenTheme.accent.withAlphaComponent(0.28).cgColor
        continueCard.translatesAutoresizingMaskIntoConstraints = false
        continueCard.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(openLatest)))

        contentStack.addArrangedSubview(continueCard)
        let bottom = stack.bottomAnchor.constraint(equalTo: continueCard.bottomAnchor)
        bottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: continueCard.topAnchor),
            stack.leadingAnchor.constraint(equalTo: continueCard.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: continueCard.trailingAnchor),
            bottom,
        ])

        continueCard.isAccessibilityElement = true
        continueCard.accessibilityTraits = .button
    }

    private func buildEmptyLibrary() {
        let icon = makeIcon("books.vertical", 40, .secondaryLabel)
        let title = makeLabel("Tu biblioteca está vacía", .title3, .semibold, .label)
        title.textAlignment = .center
        title.numberOfLines = 0
        let detail = makeLabel(
            "Importa un archivo desde Biblioteca para empezar a leer.",
            .subheadline, .regular, .secondaryLabel
        )
        detail.textAlignment = .center
        detail.numberOfLines = 0

        emptyLibraryButton.setTitle("Ir a Biblioteca", for: .normal)
        emptyLibraryButton.configuration = .borderedProminent()
        emptyLibraryButton.configuration?.title = "Ir a Biblioteca"
        emptyLibraryButton.translatesAutoresizingMaskIntoConstraints = false
        emptyLibraryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        emptyLibraryButton.addAction(UIAction { [weak self] _ in self?.onOpenLibrary() }, for: .primaryActionTriggered)

        let stack = UIStackView(arrangedSubviews: [icon, title, detail, emptyLibraryButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false

        emptyLibraryView.addSubview(stack)
        contentStack.addArrangedSubview(emptyLibraryView)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: emptyLibraryView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyLibraryView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: emptyLibraryView.leadingAnchor, constant: MargenTheme.contentMargin),
            stack.trailingAnchor.constraint(equalTo: emptyLibraryView.trailingAnchor, constant: -MargenTheme.contentMargin),
            stack.topAnchor.constraint(greaterThanOrEqualTo: emptyLibraryView.topAnchor, constant: MargenTheme.Spacing.xl),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: emptyLibraryView.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            icon.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    private func buildGoToLibraryButton() {
        goToLibraryButton.configuration = .bordered()
        goToLibraryButton.configuration?.title = "Ir a Biblioteca"
        goToLibraryButton.configuration?.image = UIImage(systemName: "books.vertical")
        goToLibraryButton.configuration?.imagePlacement = .leading
        goToLibraryButton.translatesAutoresizingMaskIntoConstraints = false
        goToLibraryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        goToLibraryButton.addAction(UIAction { [weak self] _ in self?.onOpenLibrary() }, for: .primaryActionTriggered)
        contentStack.addArrangedSubview(goToLibraryButton)
    }

    private func buildImportBanner() {
        bannerTitleLabel.font = MargenTheme.sans(.subheadline, weight: .semibold)
        bannerTitleLabel.adjustsFontForContentSizeCategory = true

        bannerDetailLabel.font = MargenTheme.sans(.footnote)
        bannerDetailLabel.textColor = .secondaryLabel
        bannerDetailLabel.numberOfLines = 0
        bannerDetailLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [
            bannerTitleLabel,
            bannerProgress,
            bannerSpinner,
            bannerDetailLabel,
        ])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = MargenTheme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(
            top: MargenTheme.Spacing.l, left: MargenTheme.Spacing.l,
            bottom: MargenTheme.Spacing.l, right: MargenTheme.Spacing.l
        )

        importBanner.addSubview(stack)
        importBanner.backgroundColor = .tertiarySystemFill
        importBanner.layer.cornerRadius = MargenTheme.cardRadius
        importBanner.layer.cornerCurve = .continuous
        importBanner.translatesAutoresizingMaskIntoConstraints = false

        contentStack.addArrangedSubview(importBanner)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: importBanner.topAnchor),
            stack.bottomAnchor.constraint(equalTo: importBanner.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: importBanner.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: importBanner.trailingAnchor),
        ])
        importBanner.isAccessibilityElement = true
    }

    // MARK: - Rendering

    private func renderDocuments() {
        let documents = fetchedResultsController.fetchedObjects ?? []
        let latest = documents.first
        latestDocument = latest

        continueCard.isHidden = latest == nil
        emptyLibraryView.isHidden = latest != nil
        goToLibraryButton.isHidden = latest == nil

        if let latest {
            continueTitleLabel.text = latest.title
            let subtitle = subtitle(for: latest)
            continueSubtitleLabel.text = subtitle
            continueCard.accessibilityLabel = "Continuar leyendo: \(latest.title). \(subtitle)"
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

    @objc private func openLatest() {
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

    // MARK: - Small builders

    private func makeLabel(_ text: String, _ style: UIFont.TextStyle, _ weight: UIFont.Weight, _ color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.sans(style, weight: weight)
        label.textColor = color
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    @discardableResult
    private func makeIcon(_ symbol: String, _ pointSize: CGFloat, _ color: UIColor) -> UIImageView {
        let view = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize)
        ))
        view.tintColor = color
        view.contentMode = .center
        view.accessibilityElementsHidden = true
        return view
    }
}

extension HomeViewController: NSFetchedResultsControllerDelegate {
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        renderDocuments()
    }
}
