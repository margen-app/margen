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

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyStateView = UIView()

    private var importSpinner: UIBarButtonItem?
    private var importButton: UIBarButtonItem?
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

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .always
        buildLayout()

        try? fetchedResultsController.performFetch()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.renderToolbar() }
            .store(in: &cancellables)

        renderToolbar()
        renderEmptyState()
    }

    private func buildLayout() {
        view.backgroundColor = .systemBackground

        tableView.separatorStyle = .singleLine
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(LibraryDocumentCell.self, forCellReuseIdentifier: LibraryDocumentCell.reuseIdentifier)
        tableView.backgroundColor = .systemBackground
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        let icon = UIImageView(image: UIImage(systemName: "books.vertical"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .center
        icon.accessibilityElementsHidden = true
        let title = UILabel()
        title.text = "Tu biblioteca está vacía"
        title.font = MargenTheme.sans(.title3, weight: .semibold)
        title.textAlignment = .center
        title.adjustsFontForContentSizeCategory = true
        let detail = UILabel()
        detail.text = "Importa un TXT, un EPUB refluible sin DRM o un PDF digital para empezar."
        detail.font = MargenTheme.sans(.subheadline)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center
        detail.numberOfLines = 0
        detail.adjustsFontForContentSizeCategory = true
        let importButton = UIButton(type: .system)
        importButton.configuration = .borderedProminent()
        importButton.configuration?.title = "Importar archivo"
        importButton.translatesAutoresizingMaskIntoConstraints = false
        importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        importButton.addAction(UIAction { [weak self] _ in self?.chooseFile() }, for: .primaryActionTriggered)
        self.emptyImportButton = importButton

        let stack = UIStackView(arrangedSubviews: [icon, title, detail, importButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        emptyStateView.addSubview(stack)

        emptyStateView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyStateView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            icon.heightAnchor.constraint(equalToConstant: 48),
            stack.centerXAnchor.constraint(equalTo: emptyStateView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: emptyStateView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: emptyStateView.leadingAnchor, constant: MargenTheme.contentMargin),
            stack.trailingAnchor.constraint(equalTo: emptyStateView.trailingAnchor, constant: -MargenTheme.contentMargin),
            stack.topAnchor.constraint(greaterThanOrEqualTo: emptyStateView.topAnchor, constant: MargenTheme.Spacing.xl),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: emptyStateView.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            emptyStateView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            emptyStateView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            emptyStateView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            emptyStateView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private var emptyImportButton: UIButton?

    private func documents() -> [ReadingDocument] {
        fetchedResultsController.fetchedObjects ?? []
    }

    private func renderEmptyState() {
        let isEmpty = documents().isEmpty
        emptyStateView.isHidden = !isEmpty
        tableView.isHidden = isEmpty
        emptyImportButton?.isEnabled = !importer.hasActiveJob
    }

    private func renderToolbar() {
        if importer.hasActiveJob {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            let item = UIBarButtonItem(customView: spinner)
            item.accessibilityLabel = "Importando archivo"
            navigationItem.rightBarButtonItem = item
        } else {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: "plus"), for: .normal)
            let item = UIBarButtonItem(customView: button)
            item.accessibilityLabel = "Importar archivo"
            button.addAction(UIAction { [weak self] _ in self?.chooseFile() }, for: .primaryActionTriggered)
            navigationItem.rightBarButtonItem = item
        }
        emptyImportButton?.isEnabled = !importer.hasActiveJob
    }

    // MARK: - Import

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.plainText, .pdf]
        if let epub = UTType(filenameExtension: "epub") {
            types.append(epub)
        }
        return types
    }

    private func chooseFile() {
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
        cell.configure(
            title: document.title,
            subtitle: subtitle(for: document),
            icon: Self.icon(for: document.format),
            canResume: canResume(document),
            resumeEnabled: !importer.hasActiveJob,
            resumeAccessibilityLabel: "Continuar importación de \(document.title)",
            onResume: { [weak self] in self?.resume(document) }
        )
        cell.accessoryType = .disclosureIndicator
        return cell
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

/// Title first, then the real format and reading or import state, with one
/// restrained format icon. A recoverable import names what remains and keeps
/// an obvious resume action on the row.
final class LibraryDocumentCell: UITableViewCell {
    static let reuseIdentifier = "LibraryDocumentCell"

    private let iconView: UIImageView = {
        let view = UIImageView()
        view.tintColor = .secondaryLabel
        view.contentMode = .center
        view.accessibilityElementsHidden = true
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.headline)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.subheadline)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let resumeButton = UIButton(type: .system)
    /// The button lives in its own container so hiding the container as an
    /// arranged subview collapses the row; a hidden button kept in the view
    /// hierarchy would still contribute its 44pt height to every cell.
    private let resumeContainer = UIView()
    private var onResume: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 4

        resumeButton.configuration = .bordered()
        resumeButton.configuration?.title = "Continuar importación"
        resumeButton.translatesAutoresizingMaskIntoConstraints = false
        resumeButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        resumeButton.addAction(UIAction { [weak self] _ in self?.onResume?() }, for: .primaryActionTriggered)
        resumeContainer.addSubview(resumeButton)

        let content = UIStackView(arrangedSubviews: [iconView, textStack])
        content.axis = .horizontal
        content.alignment = .center
        content.spacing = MargenTheme.Spacing.m

        let row = UIStackView(arrangedSubviews: [content, resumeContainer])
        row.axis = .vertical
        row.alignment = .fill
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)

        let resumeBottom = resumeButton.bottomAnchor.constraint(equalTo: resumeContainer.bottomAnchor)
        resumeBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 28),
            textStack.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            resumeButton.topAnchor.constraint(equalTo: resumeContainer.topAnchor),
            resumeBottom,
            resumeButton.leadingAnchor.constraint(
                equalTo: resumeContainer.leadingAnchor,
                constant: 28 + MargenTheme.Spacing.m
            ),
            resumeButton.trailingAnchor.constraint(lessThanOrEqualTo: resumeContainer.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            row.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
        ])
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
        canResume: Bool,
        resumeEnabled: Bool,
        resumeAccessibilityLabel: String,
        onResume: @escaping () -> Void
    ) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        iconView.image = UIImage(systemName: icon)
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
        view.backgroundColor = .systemBackground

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.l
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(contentStack)

        let header = UIStackView(arrangedSubviews: [stateIcon, stateLabel])
        header.axis = .horizontal
        header.spacing = MargenTheme.Spacing.s
        header.alignment = .center

        stateLabel.font = MargenTheme.sans(.title3, weight: .semibold)
        stateLabel.adjustsFontForContentSizeCategory = true

        titleLabel.font = MargenTheme.sans(.subheadline)
        titleLabel.textColor = .secondaryLabel
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        progressLabel.font = MargenTheme.sans(.footnote)
        progressLabel.textColor = .secondaryLabel
        progressLabel.numberOfLines = 0
        progressLabel.adjustsFontForContentSizeCategory = true

        detailLabel.font = MargenTheme.sans(.footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        detailLabel.adjustsFontForContentSizeCategory = true

        primaryButton.configuration = .borderedProminent()
        primaryButton.translatesAutoresizingMaskIntoConstraints = false
        primaryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        secondaryButton.configuration = .bordered()
        secondaryButton.translatesAutoresizingMaskIntoConstraints = false
        secondaryButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancelButton.configuration = .bordered()
        cancelButton.configuration?.title = "Cancelar importación"
        cancelButton.configuration?.baseForegroundColor = .systemRed
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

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

        NSLayoutConstraint.activate([
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            contentStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: MargenTheme.contentMargin),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -MargenTheme.contentMargin),
            contentStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            contentStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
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
