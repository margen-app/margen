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
    @IBOutlet private var headerContent: UIStackView! = UIStackView()
    @IBOutlet private var brandIcon: UIImageView! = UIImageView()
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
        let inset = Theme.columnInset(for: width)
        let margins = NSDirectionalEdgeInsets(top: 16, leading: inset, bottom: 16, trailing: inset)
        if headerView.directionalLayoutMargins.leading != inset || headerView.directionalLayoutMargins.top != 16 {
            headerView.directionalLayoutMargins = margins
        }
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
        tableView.contentInsetAdjustmentBehavior = .never
        headerView.insetsLayoutMarginsFromSafeArea = false
        let margins = headerView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            headerContent.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            headerContent.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            headerContent.topAnchor.constraint(equalTo: margins.topAnchor),
            headerContent.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
        ])
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 108
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(LibraryDocumentCell.self, forCellReuseIdentifier: LibraryDocumentCell.reuseIdentifier)

        Theme.styleMark(brandIcon)
        importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        emptyImportButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        headingLabel.textColor = Theme.text
        Theme.style(headingLabel, as: .largeTitle, weight: .bold, pointSize: 35)
        headingLabel.accessibilityTraits.insert(.header)
        headerContent.setCustomSpacing(5, after: headingLabel)
        headerContent.setCustomSpacing(16, after: summaryLabel)
        Theme.style(summaryLabel, as: .subheadline)
        summaryLabel.textColor = Theme.secondaryText

        tableView.accessibilityIdentifier = "Biblioteca.Lista"
        headingLabel.accessibilityIdentifier = "Biblioteca.Título"
        emptyStateView.accessibilityIdentifier = "Biblioteca.Vacía"
        importButton.accessibilityIdentifier = "Biblioteca.Importar"
        emptyImportButton.accessibilityIdentifier = "Biblioteca.PrimeraImportación"

        emptyStateView.backgroundColor = Theme.surface
        emptyStateView.layer.cornerRadius = Theme.radius
        emptyStateView.layer.cornerCurve = .continuous
        emptyIcon.image = UIImage(named: "LibraryPapers")
        emptyIcon.contentMode = .scaleAspectFit
        emptyIcon.accessibilityElementsHidden = true
        Theme.style(emptyTitle, as: .title2, weight: .bold, pointSize: 22)
        Theme.style(emptyDetail, as: .subheadline, pointSize: 14)
        emptyTitle.textColor = Theme.text
        emptyDetail.textColor = Theme.secondaryText
    }

    private func buildProgrammaticLayout() {
        headingLabel.text = "Mi biblioteca"
        emptyTitle.text = "Tu biblioteca está vacía"
        emptyDetail.text = "Importa un TXT, un EPUB refluible sin DRM o un PDF digital."
        emptyTitle.textAlignment = .center
        emptyDetail.textAlignment = .center

        let emptyAction = UIStackView(arrangedSubviews: [emptyImportButton])
        emptyAction.axis = .vertical
        emptyAction.alignment = .center
        let description = UIView()
        emptyDetail.translatesAutoresizingMaskIntoConstraints = false
        description.addSubview(emptyDetail)
        let copyWidth = emptyDetail.widthAnchor.constraint(equalTo: description.widthAnchor)
        copyWidth.priority = .defaultHigh

        let emptyContent = UIStackView(arrangedSubviews: [emptyIcon, emptyTitle, description, emptyAction])
        emptyContent.axis = .vertical
        emptyContent.spacing = 10
        emptyContent.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.addSubview(emptyContent)

        let spacer = UIView()
        spacer.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let toolbar = UIStackView(arrangedSubviews: [brandIcon, spacer, importButton])
        toolbar.alignment = .center
        toolbar.spacing = MargenTheme.Spacing.s
        let sections: [UIView] = [toolbar, headingLabel, summaryLabel, emptyStateView]
        sections.forEach(headerContent.addArrangedSubview)
        headerContent.axis = .vertical
        headerContent.spacing = MargenTheme.Spacing.m
        headerContent.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerContent)

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        let emptyBottom = emptyContent.bottomAnchor.constraint(equalTo: emptyStateView.bottomAnchor, constant: -28)
        emptyBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            brandIcon.widthAnchor.constraint(equalToConstant: 34),
            brandIcon.heightAnchor.constraint(equalToConstant: 34),
            emptyContent.topAnchor.constraint(equalTo: emptyStateView.topAnchor, constant: 22),
            emptyBottom,
            emptyContent.leadingAnchor.constraint(equalTo: emptyStateView.leadingAnchor, constant: 24),
            emptyContent.trailingAnchor.constraint(equalTo: emptyStateView.trailingAnchor, constant: -24),
            emptyIcon.heightAnchor.constraint(equalToConstant: 142),
            emptyDetail.topAnchor.constraint(equalTo: description.topAnchor),
            emptyDetail.bottomAnchor.constraint(equalTo: description.bottomAnchor),
            emptyDetail.centerXAnchor.constraint(equalTo: description.centerXAnchor),
            emptyDetail.widthAnchor.constraint(lessThanOrEqualToConstant: 258),
            emptyDetail.widthAnchor.constraint(lessThanOrEqualTo: description.widthAnchor),
            copyWidth,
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
        summaryLabel.text = switch count {
        case 0: "Guarda textos para leer sin conexión."
        case 1: "1 documento"
        default: "\(count) documentos"
        }
        view.setNeedsLayout()
    }

    private func renderToolbar() {
        let importing = importer.hasActiveJob
        var topAction = Theme.button(
            importing ? "Importando…" : "Importar",
            symbol: "plus",
            fill: Theme.orange,
            compact: true
        )
        topAction.showsActivityIndicator = importing
        importButton.configuration = topAction
        importButton.isEnabled = !importing
        topAction.title = importing ? "Importando…" : "Importar archivo"
        emptyImportButton.configuration = topAction
        emptyImportButton.isEnabled = !importing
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
        guard !importer.hasActiveJob, presentedViewController == nil else { return }
        importer.beginManualPresentation()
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
        importer.beginManualPresentation()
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
    /// The document's prepared-audio manifest cascades away with it, and its
    /// cached audio files — prepared and on-demand passages alike — are
    /// removed after the deletion commits.
    private func performDeletion() {
        guard let document = documentPendingDeletion else { return }
        documentPendingDeletion = nil
        if importer.job?.documentID == document.id, importer.hasActiveJob {
            importer.cancel()
            showError("Se canceló la importación. Espera un momento y vuelve a eliminarlo.")
            return
        }
        let documentID = document.id
        AppServices.audioPreparation?.pause(documentID: documentID)
        let digests = Self.audioDigests(document: document, in: context)
        switch DocumentRemoval.perform(document, in: context) {
        case .deleted:
            SpeechAudioCache.remove(digests: digests)
            // Content-addressed chunks may also be referenced by another
            // document. If deletion evicted one of those shared files, its
            // prepared manifest must stop claiming that the audio is ready.
            BookAudioPreparation.reconcileMissingCachedAudio(context: context)
            DefaultLibraryImporter.recordBundledDocumentRemoval(documentID)
        case let .failed(message):
            showError(message)
        }
    }

    /// Every cache digest that belongs to one document: the digests its
    /// prepared-audio manifest recorded, plus the on-demand passage chunks,
    /// which have no manifest and are therefore recomputed deterministically
    /// from the stored source text through the exact playback path
    /// (display blocks → sentence-aware chunks → digest). Only digests are
    /// handled here; no raw passage text is stored in file names or
    /// metadata.
    ///
    /// Cache files are content-addressed, so an identical passage shared
    /// with another document removes one shared entry for both. That never
    /// breaks the other document: its next playback simply misses the cache
    /// and asks its own consent again, and any of its prepared chunks are
    /// reset to pending by the manifest reconciliation and re-requested
    /// through its already-consented queue.
    static func audioDigests(document: ReadingDocument, in context: NSManagedObjectContext) -> [String] {
        var digests = Set<String>()

        let manifestRequest = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        manifestRequest.predicate = NSPredicate(format: "document == %@", document)
        let manifest = (try? context.fetch(manifestRequest)) ?? []
        for record in manifest where !record.digestHex.isEmpty {
            digests.insert(record.digestHex)
        }

        for paragraph in document.orderedParagraphs where paragraph.kind != .image {
            for chunk in BookAudioPreparation.playbackChunks(for: paragraph.text) {
                digests.insert(SpeechAudioCache.digest(of: chunk.text, language: chunk.language))
            }
        }
        return Array(digests)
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
        let continuing = document.importState == .ready && document.resumableParagraphID != nil
        cell.configure(
            title: document.title,
            subtitle: continuing ? document.format.displayName : subtitle(for: document),
            fill: continuing ? Theme.featured : cardColor(for: document),
            continuing: continuing,
            canResume: canResume(document),
            resumeEnabled: !importer.hasActiveJob,
            resumeAccessibilityLabel: "Continuar importación de \(document.title)",
            onResume: { [weak self] in self?.resume(document) }
        )
        return cell
    }

    private func cardColor(for document: ReadingDocument) -> UIColor {
        if document.importState == .partial || document.importState == .failed {
            return Theme.peach
        }
        if document.importState == .importing { return Theme.orange }
        switch document.format {
        case .txt: return Theme.rose
        case .epub: return Theme.orange
        case .pdf: return Theme.lavender
        }
    }

    private func subtitle(for document: ReadingDocument) -> String {
        let importProgress = document.importTotal > 0 ? "\(document.importCursor) de \(document.importTotal)" : nil
        let state = switch document.importState {
        case .importing: ["Importando", importProgress].compactMap { $0 }.joined(separator: " · ")
        case .partial: ["Importación incompleta", importProgress].compactMap { $0 }.joined(separator: " · ")
        case .failed: "Importación con error"
        case .ready: "Sin empezar"
        }
        return "\(document.format.displayName) · \(state)"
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
        guard let url = urls.first else {
            importer.endManualPresentation()
            return
        }
        // The whole-book audio choice happens before the import starts, with
        // a plain statement of what would be sent. Default: off.
        let options = ImportOptionsViewController(fileName: url.lastPathComponent)
        options.onConfirm = { [weak self] wantsBookAudio in
            guard let self else { return }
            if self.importer.start(url: url, context: self.context, wantsBookAudio: wantsBookAudio) {
                self.presentImportProgress()
            } else {
                let message = self.importer.job?.errorMessage ?? "Ya hay una importación en curso."
                self.importer.endManualPresentation()
                self.showError(message)
            }
        }
        options.onCancel = { [weak importer] in
            importer?.endManualPresentation()
        }
        let navigation = UINavigationController(rootViewController: options)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium()]
            sheet.prefersGrabberVisible = true
        }
        present(navigation, animated: true)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        importer.endManualPresentation()
    }
}

// MARK: - Row cell

/// Uses the real document format and state to style a reusable row, including
/// a separate control for a recoverable import.
final class LibraryDocumentCell: UITableViewCell {
    static let reuseIdentifier = "LibraryDocumentCell"

    private typealias Theme = MargenTheme.TabContent
    private let card = UIView()
    private let artwork = UIImageView(image: UIImage(named: "ReadingBook"))
    private var artworkWidth: NSLayoutConstraint?
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let continueCue = UIView()
    private let content = UIStackView()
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
        contentView.preservesSuperviewLayoutMargins = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        contentView.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.margin, bottom: 0, trailing: Theme.margin
        )
        contentView.addSubview(card)

        Theme.style(subtitleLabel, as: .footnote)
        subtitleLabel.accessibilityIdentifier = "Biblioteca.Metadatos"
        let cueLabel = UILabel()
        cueLabel.text = "Continuar lectura"
        cueLabel.textColor = Theme.ink
        Theme.style(cueLabel, as: .caption1, weight: .semibold)
        cueLabel.translatesAutoresizingMaskIntoConstraints = false
        continueCue.backgroundColor = .white
        continueCue.layer.cornerRadius = 13
        continueCue.layer.cornerCurve = .continuous
        continueCue.isUserInteractionEnabled = false
        continueCue.addSubview(cueLabel)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, continueCue])
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = MargenTheme.Spacing.xs
        textStack.setCustomSpacing(10, after: subtitleLabel)

        artwork.contentMode = .scaleAspectFit
        artwork.accessibilityElementsHidden = true
        arrow.image = UIImage(systemName: "arrow.up.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        arrow.tintColor = Theme.ink
        arrow.backgroundColor = .white
        arrow.layer.cornerRadius = 16
        arrow.contentMode = .center
        arrow.accessibilityElementsHidden = true
        arrow.setContentHuggingPriority(.required, for: .horizontal)

        resumeButton.translatesAutoresizingMaskIntoConstraints = false
        resumeButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resumeButton.addAction(UIAction { [weak self] _ in self?.onResume?() }, for: .primaryActionTriggered)
        resumeContainer.addSubview(resumeButton)

        let trailing = UIStackView(arrangedSubviews: [arrow, artwork])
        trailing.axis = .vertical
        trailing.alignment = .trailing
        trailing.spacing = 4
        content.addArrangedSubview(textStack)
        content.addArrangedSubview(trailing)
        content.alignment = .center
        content.spacing = MargenTheme.Spacing.m

        let row = UIStackView(arrangedSubviews: [content, resumeContainer])
        row.axis = .vertical
        row.spacing = MargenTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)

        let resumeBottom = resumeButton.bottomAnchor.constraint(equalTo: resumeContainer.bottomAnchor)
        resumeBottom.priority = UILayoutPriority(999)
        let artWidth = artwork.widthAnchor.constraint(equalToConstant: 108)
        artWidth.priority = UILayoutPriority(999)
        artworkWidth = artWidth
        let artHeight = artwork.heightAnchor.constraint(equalToConstant: 69)
        artHeight.priority = UILayoutPriority(999)
        let cueBottom = cueLabel.bottomAnchor.constraint(equalTo: continueCue.bottomAnchor, constant: -5)
        cueBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            cueLabel.topAnchor.constraint(equalTo: continueCue.topAnchor, constant: 5),
            cueLabel.leadingAnchor.constraint(equalTo: continueCue.leadingAnchor, constant: 10),
            cueLabel.trailingAnchor.constraint(equalTo: continueCue.trailingAnchor, constant: -10),
            cueBottom,
            artWidth,
            artHeight,
            arrow.widthAnchor.constraint(equalToConstant: 32),
            arrow.heightAnchor.constraint(equalToConstant: 32),
            resumeButton.topAnchor.constraint(equalTo: resumeContainer.topAnchor),
            resumeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            resumeBottom,
            resumeButton.leadingAnchor.constraint(equalTo: resumeContainer.leadingAnchor),
            resumeButton.trailingAnchor.constraint(lessThanOrEqualTo: resumeContainer.trailingAnchor),
            card.topAnchor.constraint(equalTo: contentView.topAnchor),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            card.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 15),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -15),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
        ])
    }

    override func layoutSubviews() {
        let inset = Theme.columnInset(for: bounds.width)
        let margins = NSDirectionalEdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset)
        if contentView.directionalLayoutMargins.leading != inset {
            contentView.directionalLayoutMargins = margins
        }
        super.layoutSubviews()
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
        fill: UIColor,
        continuing: Bool,
        canResume: Bool,
        resumeEnabled: Bool,
        resumeAccessibilityLabel: String,
        onResume: @escaping () -> Void
    ) {
        Theme.style(titleLabel, as: continuing ? .title2 : .headline, weight: continuing ? .bold : .semibold)
        titleLabel.text = title
        subtitleLabel.text = subtitle
        let foreground = continuing ? UIColor.white : Theme.ink
        card.accessibilityIdentifier = "Biblioteca.Tarjeta"
        card.backgroundColor = fill
        card.layer.cornerRadius = continuing ? Theme.radius : Theme.rowRadius
        titleLabel.textColor = foreground
        subtitleLabel.textColor = continuing ? UIColor(white: 0.82, alpha: 1) : Theme.ink
        content.alignment = continuing ? .top : .center
        continueCue.isHidden = !continuing
        artwork.isHidden = !continuing || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        artworkWidth?.isActive = !artwork.isHidden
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
    private let previewCard = UIStackView()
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

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        importer.endManualPresentation()
    }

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

        let state = UIStackView(arrangedSubviews: [stateIcon, stateLabel])
        state.spacing = MargenTheme.Spacing.s
        state.alignment = .center
        let copy = UIStackView(arrangedSubviews: [state, titleLabel])
        copy.axis = .vertical
        copy.spacing = 5
        let artwork = UIImageView(image: UIImage(named: "ImportPapers"))
        artwork.accessibilityElementsHidden = true
        artwork.contentMode = .scaleAspectFit
        previewCard.addArrangedSubview(copy)
        previewCard.addArrangedSubview(artwork)
        previewCard.alignment = .center
        previewCard.spacing = 10
        previewCard.backgroundColor = Theme.importSurface
        previewCard.layer.cornerRadius = 20
        previewCard.layer.cornerCurve = .continuous
        previewCard.isLayoutMarginsRelativeArrangement = true
        previewCard.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14)
        stateIcon.accessibilityElementsHidden = true
        Theme.style(stateLabel, as: .footnote, weight: .semibold)
        stateLabel.accessibilityTraits.insert(.header)
        Theme.style(titleLabel, as: .title2, weight: .bold)
        titleLabel.textColor = Theme.text
        Theme.style(progressLabel, as: .footnote)
        Theme.style(detailLabel, as: .subheadline)
        progressLabel.textColor = .secondaryLabel
        detailLabel.textColor = .secondaryLabel
        progressBar.progressTintColor = Theme.accentText
        spinner.color = Theme.accentText

        primaryButton.configuration = .borderedProminent()
        primaryButton.configuration?.baseForegroundColor = Theme.onContrastAction
        primaryButton.configuration?.baseBackgroundColor = Theme.contrastAction
        primaryButton.configuration?.cornerStyle = .capsule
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

        contentStack.addArrangedSubview(previewCard)
        contentStack.addArrangedSubview(progressBar)
        contentStack.addArrangedSubview(spinner)
        contentStack.addArrangedSubview(progressLabel)
        contentStack.addArrangedSubview(detailLabel)
        contentStack.addArrangedSubview(primaryButton)
        contentStack.addArrangedSubview(secondaryButton)
        contentStack.addArrangedSubview(cancelButton)
        contentStack.setCustomSpacing(6, after: progressBar)

        let artworkHeight = artwork.heightAnchor.constraint(equalToConstant: 66)
        artworkHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 70),
            artworkHeight,
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: Theme.margin),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -Theme.margin),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
        ])
    }

    private func render() {
        guard let job = importer.job else {
            detailLabel.text = "No hay ninguna importación en curso."
            previewCard.isHidden = true
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            primaryButton.isHidden = true
            secondaryButton.isHidden = true
            cancelButton.isHidden = true
            return
        }

        previewCard.isHidden = false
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
