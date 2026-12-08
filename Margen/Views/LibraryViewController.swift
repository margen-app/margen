import Combine
import CoreData
import UIKit
import UniformTypeIdentifiers

/// Root of the **Biblioteca** tab: the imported list, the import picker, the
/// import progress sheet, and the irreversible deletion confirmation.
final class LibraryViewController: UIViewController {
    private let context: NSManagedObjectContext
    private let importer: ImportCoordinator
    private let client: ReaderAPI
    private let onOpenReader: (UUID) -> Void

    private lazy var fetchedResultsController: NSFetchedResultsController<ReadingDocument> = {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.sortDescriptors = [NSSortDescriptor(key: "importedAt", ascending: false)]
        let controller = NSFetchedResultsController(
            fetchRequest: request,
            managedObjectContext: context,
            sectionNameKeyPath: nil,
            cacheName: nil
        )
        controller.delegate = self
        return controller
    }()

    private typealias Theme = MargenTheme.TabContent
    @IBOutlet private var tableView: UITableView! = UITableView(frame: .zero, style: .plain)
    @IBOutlet private var headerView: UIView! = UIView()
    @IBOutlet private var headingLabel: UILabel! = UILabel()
    @IBOutlet private var summaryLabel: UILabel! = UILabel()
    @IBOutlet private var importButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var emptyStateView: UIView! = UIView()
    @IBOutlet private var emptyIcon: UIImageView! = UIImageView()
    @IBOutlet private var emptyTitle: UILabel! = UILabel()
    @IBOutlet private var emptyDetail: UILabel! = UILabel()
    @IBOutlet private var emptyImportButton: UIButton! = UIButton(type: .system)

    private var documentPendingDeletion: ReadingDocument?
    private var cancellables: Set<AnyCancellable> = []

    init(
        context: NSManagedObjectContext,
        importer: ImportCoordinator,
        client: ReaderAPI,
        onOpenReader: @escaping (UUID) -> Void
    ) {
        self.context = context
        self.importer = importer
        self.client = client
        self.onOpenReader = onOpenReader
        super.init(nibName: nil, bundle: nil)
        title = AppTab.biblioteca.title
    }

    init?(
        coder: NSCoder,
        context: NSManagedObjectContext,
        importer: ImportCoordinator,
        client: ReaderAPI,
        onOpenReader: @escaping (UUID) -> Void
    ) {
        self.context = context
        self.importer = importer
        self.client = client
        self.onOpenReader = onOpenReader
        super.init(coder: coder)
        title = AppTab.biblioteca.title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Biblioteca requires an injected context and importer") }

    override func viewDidLoad() {
        super.viewDidLoad()
        if tableView.superview == nil {
            buildProgrammaticLayout()
        }
        styleLayout()

        try? fetchedResultsController.performFetch()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.renderToolbar() }
            .store(in: &cancellables)

        renderToolbar()
        renderEmptyState()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: LibraryViewController, _) in
            self.renderToolbar()
            self.tableView.reloadData()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        guard width > 0 else { return }
        let size = headerView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let fittedSize = CGSize(width: width, height: ceil(size.height))
        guard headerView.frame.size != fittedSize else { return }
        headerView.frame.size = fittedSize
        tableView.tableHeaderView = headerView
    }

    private func styleLayout() {
        view.backgroundColor = Theme.canvas
        headerView.backgroundColor = Theme.canvas
        tableView.backgroundColor = Theme.canvas
        tableView.tableHeaderView = headerView
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 108
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(LibraryDocumentCell.self, forCellReuseIdentifier: LibraryDocumentCell.reuseIdentifier)

        Theme.style(headingLabel, as: .largeTitle, weight: .heavy)
        headingLabel.accessibilityTraits.insert(.header)
        Theme.style(summaryLabel, as: .subheadline)
        summaryLabel.textColor = .secondaryLabel

        emptyStateView.backgroundColor = Theme.lavender
        emptyStateView.layer.cornerRadius = Theme.radius
        emptyStateView.layer.cornerCurve = .continuous
        emptyIcon.image = UIImage(
            systemName: "books.vertical",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 46, weight: .light)
        )
        emptyIcon.tintColor = Theme.ink
        emptyIcon.contentMode = .center
        emptyIcon.accessibilityElementsHidden = true
        Theme.style(emptyTitle, as: .title2, weight: .heavy)
        Theme.style(emptyDetail, as: .subheadline)
        emptyTitle.textColor = Theme.ink
        emptyDetail.textColor = Theme.ink
    }

    private func buildProgrammaticLayout() {
        headingLabel.text = "Mi biblioteca"
        emptyTitle.text = "Tu biblioteca está vacía"
        emptyDetail.text = "Importa un TXT, un EPUB refluible sin DRM o un PDF digital."
        emptyTitle.textAlignment = .center
        emptyDetail.textAlignment = .center

        let emptyContent = UIStackView(arrangedSubviews: [emptyIcon, emptyTitle, emptyDetail, emptyImportButton])
        emptyContent.axis = .vertical
        emptyContent.spacing = MargenTheme.Spacing.m
        emptyContent.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.addSubview(emptyContent)

        let headerContent = UIStackView(arrangedSubviews: [headingLabel, summaryLabel, importButton, emptyStateView])
        headerContent.axis = .vertical
        headerContent.spacing = MargenTheme.Spacing.m
        headerContent.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerContent)

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.tableHeaderView = headerView
        let fitWidth = headerContent.widthAnchor.constraint(equalTo: headerView.widthAnchor, constant: -Theme.margin * 2)
        fitWidth.priority = .defaultHigh
        let emptyBottom = emptyContent.bottomAnchor.constraint(equalTo: emptyStateView.bottomAnchor, constant: -24)
        emptyBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            headerContent.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 16),
            headerContent.bottomAnchor.constraint(equalTo: headerView.bottomAnchor, constant: -16),
            headerContent.centerXAnchor.constraint(equalTo: headerView.centerXAnchor),
            headerContent.widthAnchor.constraint(lessThanOrEqualToConstant: 600),
            fitWidth,
            emptyContent.topAnchor.constraint(equalTo: emptyStateView.topAnchor, constant: 24),
            emptyBottom,
            emptyContent.leadingAnchor.constraint(equalTo: emptyStateView.leadingAnchor, constant: Theme.margin),
            emptyContent.trailingAnchor.constraint(equalTo: emptyStateView.trailingAnchor, constant: -Theme.margin),
            emptyIcon.heightAnchor.constraint(equalToConstant: 62),
        ])
        importButton.addTarget(self, action: #selector(chooseFile), for: .touchUpInside)
        emptyImportButton.addTarget(self, action: #selector(chooseFile), for: .touchUpInside)
    }

    private func documents() -> [ReadingDocument] {
        fetchedResultsController.fetchedObjects ?? []
    }

    private func renderEmptyState() {
        let count = documents().count
        emptyStateView.isHidden = count != 0
        importButton.isHidden = count == 0
        summaryLabel.isHidden = count == 0
        summaryLabel.text = count == 1 ? "1 documento" : "\(count) documentos"
        view.setNeedsLayout()
    }

    private func renderToolbar() {
        let importing = importer.hasActiveJob
        let title = importing ? "Importando archivo…" : "Importar archivo"
        var configuration = Theme.button(title, symbol: "plus", fill: Theme.action, foreground: .white)
        configuration.showsActivityIndicator = importing
        let importActions: [UIButton] = [importButton, emptyImportButton]
        for button in importActions {
            button.configuration = configuration
            button.isEnabled = !importing
        }
        view.setNeedsLayout()
    }

    // MARK: - Import

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.plainText, .pdf]
        if let epub = UTType(filenameExtension: "epub") {
            types.append(epub)
        }
        return types
    }

    @IBAction private func chooseFile() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    private func presentImportProgress() {
        let controller = ImportProgressViewController(
            importer: importer,
            context: context,
            onOpen: { [weak self] id in
                guard let self else { return }
                // The progress controller dismisses itself before asking to
                // open, so presentingViewController is normally already nil.
                // Dismiss first only when the sheet is somehow still up.
                if let presented = self.presentedViewController {
                    presented.dismiss(animated: true) { self.onOpenReader(id) }
                } else {
                    self.onOpenReader(id)
                }
            }
        )
        // The controller owns its "Cerrar" navigation item, so it needs a
        // navigation controller to show the title and the close action.
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        present(navigation, animated: true)
    }

    private func resume(_ document: ReadingDocument) {
        guard !importer.hasActiveJob else { return }
        importer.resume(
            documentID: document.id,
            context: context,
            title: document.title,
            completed: Int(document.importCursor),
            total: Int(document.importTotal)
        )
        presentImportProgress()
    }

    // MARK: - Deletion

    private func confirmDeletion(_ document: ReadingDocument) {
        documentPendingDeletion = document
        let alert = UIAlertController(
            title: "¿Eliminar este documento?",
            message: "Se eliminará «\(document.title)» de este iPhone, con su avance de lectura y sus repasos guardados. Esta acción no se puede deshacer.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Eliminar documento", style: .destructive) { [weak self] _ in
            self?.performDeletion()
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { [weak self] _ in
            self?.documentPendingDeletion = nil
        })
        present(alert, animated: true)
    }

    /// Deletion never races an active writer for the same document, and the
    /// Core Data removal commits before the irreversible source or reminder
    /// cleanup. A failed save rolls the context back and keeps every asset.
    private func performDeletion() {
        guard let document = documentPendingDeletion else { return }
        documentPendingDeletion = nil
        if importer.job?.documentID == document.id, importer.hasActiveJob {
            importer.cancel()
            showError("Se canceló la importación. Espera un momento y vuelve a eliminarlo.")
            return
        }
        switch DocumentRemoval.perform(document, in: context) {
        case .deleted:
            break
        case let .failed(message):
            showError(message)
        }
    }

    private func showError(_ message: String) {
        let alert = UIAlertController(
            title: "No se pudo importar",
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Aceptar", style: .cancel))
        present(alert, animated: true)
    }
}

// MARK: - Data source

extension LibraryViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        documents().count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: LibraryDocumentCell.reuseIdentifier,
            for: indexPath
        ) as! LibraryDocumentCell
        let document = documents()[indexPath.row]
        cell.configure(
            title: document.title,
            subtitle: subtitle(for: document),
            icon: Self.icon(for: document.format),
            fill: cardColor(for: document),
            isIncomplete: document.importState == .partial || document.importState == .failed,
            canResume: canResume(document),
            resumeEnabled: !importer.hasActiveJob,
            resumeAccessibilityLabel: "Continuar importación de \(document.title)",
            onResume: { [weak self] in self?.resume(document) }
        )
        return cell
    }

    private func cardColor(for document: ReadingDocument) -> UIColor {
        if document.importState == .partial || document.importState == .failed {
            return Theme.raisedSurface
        }
        switch document.format {
        case .txt: return Theme.rose
        case .epub: return Theme.orange
        case .pdf: return Theme.lavender
        }
    }

    private func subtitle(for document: ReadingDocument) -> String {
        var parts = [document.format.displayName]
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta · \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .failed {
            parts.append("Importación con error")
        } else if document.resumableParagraphID != nil {
            parts.append("Continuar lectura")
        } else {
            parts.append("Sin empezar")
        }
        return parts.joined(separator: " · ")
    }

    static func icon(for format: ReadingFormat) -> String {
        switch format {
        case .txt: "doc.plaintext"
        case .epub: "book.closed"
        case .pdf: "doc.richtext"
        }
    }
}

// MARK: - Delegate

extension LibraryViewController: UITableViewDelegate {
    /// Opening a document is the row's NavigationLink equivalent.
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        onOpenReader(documents()[indexPath.row].id)
    }

    func tableView(
        _ tableView: UITableView,
        leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let document = documents()[indexPath.row]
        guard canResume(document) else { return nil }
        let action = UIContextualAction(style: .normal, title: "Continuar") { [weak self] _, _, completion in
            self?.resume(document)
            completion(true)
        }
        action.backgroundColor = MargenTheme.accent
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let document = documents()[indexPath.row]
        let action = UIContextualAction(style: .destructive, title: "Eliminar") { [weak self] _, _, completion in
            self?.confirmDeletion(document)
            completion(true)
        }
        action.backgroundColor = .systemRed
        let configuration = UISwipeActionsConfiguration(actions: [action])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        let document = documents()[indexPath.row]
        var actions: [UIAction] = []
        if canResume(document) {
            actions.append(UIAction(title: "Continuar importación") { [weak self] _ in
                self?.resume(document)
            })
        }
        actions.append(UIAction(title: "Eliminar", attributes: .destructive) { [weak self] _ in
            self?.confirmDeletion(document)
        })
        return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: actions) })
    }

    private func canResume(_ document: ReadingDocument) -> Bool {
        (document.importState == .partial || document.importState == .failed)
            && document.storedSourceURL != nil
    }
}

// MARK: - Changes

extension LibraryViewController: NSFetchedResultsControllerDelegate {
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
        tableView.reloadData()
        renderEmptyState()
    }
}

// MARK: - Picker

extension LibraryViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        if importer.start(url: url, context: context) {
            presentImportProgress()
        } else if let message = importer.job?.errorMessage {
            showError(message)
        } else {
            showError("Ya hay una importación en curso.")
        }
    }
}

// MARK: - Row cell

/// Uses the real document format and state to style a reusable row, including
/// a separate control for a recoverable import.
final class LibraryDocumentCell: UITableViewCell {
    static let reuseIdentifier = "LibraryDocumentCell"

    private typealias Theme = MargenTheme.TabContent
    private let card = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let arrow = UIImageView(image: UIImage(systemName: "arrow.forward"))
    private let resumeButton = UIButton(type: .system)
    private let resumeContainer = UIView()
    private var onResume: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        card.layer.cornerRadius = Theme.radius
        card.layer.cornerCurve = .continuous
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin
        )
        contentView.addSubview(card)

        Theme.style(titleLabel, as: .headline, weight: .bold)
        Theme.style(subtitleLabel, as: .footnote)
        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.spacing = MargenTheme.Spacing.xs

        iconView.contentMode = .center
        iconView.layer.cornerRadius = 14
        iconView.layer.cornerCurve = .continuous
        iconView.accessibilityElementsHidden = true
        arrow.contentMode = .center
        arrow.accessibilityElementsHidden = true

        resumeButton.translatesAutoresizingMaskIntoConstraints = false
        resumeButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resumeButton.addAction(UIAction { [weak self] _ in self?.onResume?() }, for: .primaryActionTriggered)
        resumeContainer.addSubview(resumeButton)

        let content = UIStackView(arrangedSubviews: [iconView, textStack, arrow])
        content.alignment = .center
        content.spacing = MargenTheme.Spacing.m

        let row = UIStackView(arrangedSubviews: [content, resumeContainer])
        row.axis = .vertical
        row.spacing = MargenTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let resumeBottom = resumeButton.bottomAnchor.constraint(equalTo: resumeContainer.bottomAnchor)
        resumeBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 42),
            iconView.heightAnchor.constraint(equalToConstant: 42),
            arrow.widthAnchor.constraint(equalToConstant: 20),
            resumeButton.topAnchor.constraint(equalTo: resumeContainer.topAnchor),
            resumeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            resumeBottom,
            resumeButton.leadingAnchor.constraint(equalTo: resumeContainer.leadingAnchor),
            resumeButton.trailingAnchor.constraint(lessThanOrEqualTo: resumeContainer.trailingAnchor),
            card.topAnchor.constraint(equalTo: contentView.topAnchor),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            card.leadingAnchor.constraint(equalTo: contentView.readableContentGuide.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: contentView.readableContentGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
        ])
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        card.alpha = highlighted ? 0.75 : 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onResume = nil
        resumeContainer.isHidden = true
    }

    func configure(
        title: String,
        subtitle: String,
        icon: String,
        fill: UIColor,
        isIncomplete: Bool,
        canResume: Bool,
        resumeEnabled: Bool,
        resumeAccessibilityLabel: String,
        onResume: @escaping () -> Void
    ) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        let foreground = isIncomplete ? UIColor.label : Theme.ink
        card.backgroundColor = fill
        titleLabel.textColor = foreground
        subtitleLabel.textColor = foreground
        arrow.tintColor = foreground
        iconView.tintColor = foreground
        iconView.backgroundColor = foreground.withAlphaComponent(0.10)
        iconView.image = UIImage(
            systemName: icon,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        )
        resumeButton.configuration = Theme.button(
            "Continuar importación", symbol: "arrow.clockwise", fill: Theme.action, foreground: .white
        )
        self.onResume = onResume
        resumeContainer.isHidden = !canResume
        resumeButton.isHidden = false
        resumeButton.isEnabled = resumeEnabled
        resumeButton.accessibilityLabel = resumeAccessibilityLabel
    }
}

/// The safe local deletion sequence for one document, kept beside the library
/// flow and unit-tested: commit the removal first, then drop the retained
/// source file and any pending reminder.
enum DocumentRemoval {
    enum Outcome: Equatable {
        case deleted
        case failed(String)
    }

    @MainActor
    static func perform(
        _ document: ReadingDocument,
        in context: NSManagedObjectContext
    ) -> Outcome {
        let relativePath = document.sourceRelativePath
        let documentID = document.id
        context.delete(document)
        do {
            try context.save()
        } catch {
            context.rollback()
            return .failed("No se pudo eliminar el documento. \(error.localizedDescription)")
        }
        // Irreversible cleanup only after the removal is committed.
        ReadingReminder.cancel(for: documentID)
        DocumentStorage.deleteSource(relativePath: relativePath)
        DocumentStorage.deleteImages(documentID: documentID)
        return .deleted
    }
}

// MARK: - Import progress sheet

/// Importando, Listo, Incompleto, Cancelado and Error each get their own
/// heading, symbol and primary action. Presented as a compact sheet that
/// expands when the reader needs room.
final class ImportProgressViewController: UIViewController {
    private typealias Theme = MargenTheme.TabContent
    private let importer: ImportCoordinator
    private let context: NSManagedObjectContext
    private let onOpen: (UUID) -> Void

    private let stateIcon = UIImageView()
    private let stateLabel = UILabel()
    private let titleLabel = UILabel()
    private let progressBar = UIProgressView(progressViewStyle: .default)
    private let progressLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let detailLabel = UILabel()
    private let primaryButton = UIButton(type: .system)
    private let secondaryButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let contentStack = UIStackView()

    private var cancellables: Set<AnyCancellable> = []

    init(importer: ImportCoordinator, context: NSManagedObjectContext, onOpen: @escaping (UUID) -> Void) {
        self.importer = importer
        self.context = context
        self.onOpen = onOpen
        super.init(nibName: nil, bundle: nil)
        title = "Importar"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        buildLayout()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        render()
    }

    private func buildLayout() {
        view.backgroundColor = Theme.canvas

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = MargenTheme.Spacing.m
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let header = UIStackView(arrangedSubviews: [stateIcon, stateLabel])
        header.axis = .horizontal
        header.spacing = MargenTheme.Spacing.s
        header.alignment = .center
        stateIcon.accessibilityElementsHidden = true
        Theme.style(stateLabel, as: .title2, weight: .heavy)
        stateLabel.accessibilityTraits.insert(.header)
        Theme.style(titleLabel, as: .headline, weight: .semibold)
        Theme.style(progressLabel, as: .footnote)
        Theme.style(detailLabel, as: .subheadline)
        progressLabel.textColor = .secondaryLabel
        detailLabel.textColor = .secondaryLabel
        progressBar.progressTintColor = Theme.accentText
        spinner.color = Theme.accentText

        primaryButton.configuration = .borderedProminent()
        primaryButton.configuration?.baseForegroundColor = Theme.ink
        primaryButton.configuration?.baseBackgroundColor = Theme.orange
        secondaryButton.configuration = .bordered()
        secondaryButton.configuration?.baseForegroundColor = Theme.accentText
        cancelButton.configuration = .bordered()
        cancelButton.configuration?.title = "Cancelar importación"
        cancelButton.configuration?.baseForegroundColor = .systemRed
        for button in [primaryButton, secondaryButton, cancelButton] {
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            height.priority = UILayoutPriority(999)
            height.isActive = true
        }

        contentStack.addArrangedSubview(header)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(progressBar)
        contentStack.addArrangedSubview(spinner)
        contentStack.addArrangedSubview(progressLabel)
        contentStack.addArrangedSubview(detailLabel)
        contentStack.addArrangedSubview(primaryButton)
        contentStack.addArrangedSubview(secondaryButton)
        contentStack.addArrangedSubview(cancelButton)
        contentStack.setCustomSpacing(6, after: progressBar)

        let preferredWidth = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Theme.margin * 2
        )
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            preferredWidth,
            contentStack.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
        ])
    }

    private func render() {
        guard let job = importer.job else {
            detailLabel.text = "No hay ninguna importación en curso."
            stateIcon.isHidden = true
            stateLabel.isHidden = true
            titleLabel.isHidden = true
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            primaryButton.isHidden = true
            secondaryButton.isHidden = true
            cancelButton.isHidden = true
            return
        }

        titleLabel.text = job.title

        switch job.state {
        case .importing:
            applyHeader(symbol: "arrow.down.circle", text: "Importando", color: .label)
            if job.total > 0 {
                progressBar.isHidden = false
                progressBar.setProgress(Float(job.fraction), animated: true)
                spinner.isHidden = true
                progressLabel.isHidden = false
                progressLabel.text = "Procesando \(job.completed) de \(job.total)…"
            } else {
                progressBar.isHidden = true
                spinner.isHidden = false
                spinner.startAnimating()
                progressLabel.isHidden = false
                progressLabel.text = "Preparando el archivo…"
            }
            detailLabel.text = "La primera parte aparece en Biblioteca mientras continúa la importación."
            setButton(primaryButton, title: job.documentID != nil ? "Abrir ahora" : nil) { [weak self] in
                guard let self, let id = self.importer.job?.documentID else { return }
                self.dismiss(animated: true) { self.onOpen(id) }
            }
            setButton(secondaryButton, title: nil)
            cancelButton.isHidden = false
            cancelButton.removeTarget(nil, action: nil, for: .primaryActionTriggered)
            cancelButton.addAction(UIAction { [weak self] _ in self?.importer.cancel() }, for: .primaryActionTriggered)

        case .ready:
            applyHeader(symbol: "checkmark.circle.fill", text: "Listo", color: .label)
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            detailLabel.text = "El documento quedó guardado en Biblioteca."
            setButton(primaryButton, title: job.documentID != nil ? "Abrir documento" : nil) { [weak self] in
                guard let self, let id = self.importer.job?.documentID else { return }
                self.dismiss(animated: true) { self.onOpen(id) }
            }
            setButton(secondaryButton, title: "Cerrar") { [weak self] in
                self?.dismiss(animated: true)
            }
            cancelButton.isHidden = true

        case .partial:
            if job.wasCancelled {
                applyHeader(symbol: "exclamationmark.arrow.circlepath", text: "Cancelado", color: .label)
                detailLabel.text = "La importación se canceló donde quedó. El texto ya importado sigue disponible."
            } else {
                applyHeader(symbol: "pause.circle", text: "Importación incompleta", color: .label)
                detailLabel.text = job.errorMessage
            }
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            if let id = job.documentID {
                setButton(primaryButton, title: "Continuar importación") { [weak self] in
                    guard let self else { return }
                    self.importer.resume(
                        documentID: id,
                        context: self.context,
                        title: job.title,
                        completed: job.completed,
                        total: job.total
                    )
                }
                setButton(secondaryButton, title: "Leer lo importado") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true) { self.onOpen(id) }
                }
            } else {
                setButton(primaryButton, title: nil)
                setButton(secondaryButton, title: nil)
            }
            cancelButton.isHidden = true

        case .failed:
            applyHeader(
                symbol: "exclamationmark.triangle.fill",
                text: "No se pudo completar la importación",
                color: .systemRed
            )
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            detailLabel.text = [
                job.errorMessage,
                "El archivo original no se modificó; puedes intentarlo de nuevo.",
            ].compactMap { $0 }.joined(separator: " ")
            if let id = job.documentID {
                setButton(primaryButton, title: "Leer lo importado") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true) { self.onOpen(id) }
                }
            } else {
                setButton(primaryButton, title: nil)
            }
            setButton(secondaryButton, title: "Cerrar") { [weak self] in
                self?.dismiss(animated: true)
            }
            cancelButton.isHidden = true
        }
    }

    private func applyHeader(symbol: String, text: String, color: UIColor) {
        stateIcon.isHidden = false
        stateLabel.isHidden = false
        stateIcon.image = UIImage(systemName: symbol)
        stateIcon.tintColor = color
        stateLabel.text = text
        stateLabel.textColor = color
    }

    private func setButton(_ button: UIButton, title: String?, action: (() -> Void)? = nil) {
        guard let title else {
            button.isHidden = true
            return
        }
        button.isHidden = false
        button.configuration?.title = title
        button.removeTarget(nil, action: nil, for: .primaryActionTriggered)
        if let action {
            button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        }
    }
}
