import Combine
import CoreData
import os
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
    private typealias Companion = MargenTheme.Companion
    @IBOutlet private var tableView: UITableView! = UITableView(frame: .zero, style: .plain)
    @IBOutlet private var viewportBottomConstraint: NSLayoutConstraint?
    @IBOutlet private var headerView: UIView! = UIView()
    @IBOutlet private var headerContent: UIStackView! = UIStackView()
    @IBOutlet private var wordmarkLabel: UILabel! = UILabel()
    @IBOutlet private var brandIcon: UIImageView! = UIImageView()
    @IBOutlet private var headingLabel: UILabel! = UILabel()
    @IBOutlet private var summaryLabel: UILabel! = UILabel()
    @IBOutlet private var importButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var emptyStateView: UIView! = UIView()
    @IBOutlet private var emptyIcon: UIImageView! = UIImageView()
    @IBOutlet private var emptyTitle: UILabel! = UILabel()
    @IBOutlet private var emptyDetail: UILabel! = UILabel()
    @IBOutlet private var emptyImportButton: UIButton! = UIButton(type: .system)

    private var featuredDocumentID: UUID?
    private var usesEditorialSpread = false
    private var displayedRows: [[ReadingDocument]] = []
    private var opensPickerOnAppearance = false
    private var emptyMargi: MargiView?
    private let collectionImportStrip = UIStackView()
    private let collectionImportContainer = UIView()
    private var lastAnimatedImportJob: UUID?
    private let collectionImportLabel = UILabel()
    private let collectionImportButton = UIButton(type: .system)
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

    required init?(coder: NSCoder) {
        guard let dependencies = MainStoryboardDependencies.decoding else { return nil }
        self.context = dependencies.context
        self.importer = dependencies.importer
        self.client = dependencies.client
        self.onOpenReader = { [openReader = dependencies.openReader] in openReader($0, .biblioteca) }
        super.init(coder: coder)
        title = AppTab.biblioteca.title
    }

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

        renderEmptyState()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: LibraryViewController, _) in
            controller.renderToolbar()
            controller.updateDisplayedRows()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if opensPickerOnAppearance {
            opensPickerOnAppearance = false
            chooseFile()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = tableView.bounds.width
        guard width > 0 else { return }
        if wantsEditorialSpread != usesEditorialSpread { updateDisplayedRows() }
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
        view.backgroundColor = Companion.canvas
        headerView.backgroundColor = Companion.canvas
        tableView.backgroundColor = Companion.canvas
        tableView.tableHeaderView = headerView
        if #available(iOS 26.0, *) {
            viewportBottomConstraint?.isActive = false
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
            tableView.contentInsetAdjustmentBehavior = .always
        } else {
            tableView.contentInsetAdjustmentBehavior = .never
        }
        headerView.insetsLayoutMarginsFromSafeArea = false
        tableView.separatorStyle = .none
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 108
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(
            UINib(nibName: LibraryDocumentCell.reuseIdentifier, bundle: nil),
            forCellReuseIdentifier: LibraryDocumentCell.reuseIdentifier
        )
        tableView.register(LibrarySpreadCell.self, forCellReuseIdentifier: LibrarySpreadCell.reuseIdentifier)

        Theme.styleMark(brandIcon)
        brandIcon.accessibilityIdentifier = "Biblioteca.Marca"
        wordmarkLabel.textColor = Companion.text
        Theme.style(wordmarkLabel, as: .headline, weight: .bold, pointSize: 18)
        wordmarkLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        headingLabel.textColor = Companion.text
        Theme.style(headingLabel, as: .largeTitle, weight: .bold, pointSize: 42)
        headingLabel.accessibilityTraits.insert(.header)
        headerContent.setCustomSpacing(5, after: headingLabel)
        headerContent.setCustomSpacing(18, after: summaryLabel)
        Theme.style(summaryLabel, as: .subheadline)
        summaryLabel.textColor = Companion.muted

        tableView.accessibilityIdentifier = "Biblioteca.Lista"
        headingLabel.accessibilityIdentifier = "Biblioteca.Título"
        emptyStateView.accessibilityIdentifier = "Biblioteca.Vacía"
        importButton.accessibilityIdentifier = "Biblioteca.Importar"
        emptyImportButton.accessibilityIdentifier = "Biblioteca.PrimeraImportación"
        emptyImportButton.backgroundColor = .clear

        emptyStateView.backgroundColor = .clear
        emptyIcon.image = nil
        emptyIcon.contentMode = .scaleAspectFit
        emptyIcon.accessibilityElementsHidden = true
        Theme.style(emptyTitle, as: .title2, weight: .bold, pointSize: 25)
        Theme.style(emptyDetail, as: .subheadline, pointSize: 14)
        emptyTitle.textColor = Companion.text
        emptyDetail.textColor = Companion.muted
        installCollectionImportStrip()
    }

    private func installCollectionImportStrip() {
        Theme.style(collectionImportLabel, as: .footnote, weight: .semibold)
        collectionImportLabel.textColor = Companion.text
        collectionImportStrip.axis = .vertical
        collectionImportStrip.spacing = 3
        collectionImportStrip.isLayoutMarginsRelativeArrangement = true
        collectionImportStrip.directionalLayoutMargins = .init(top: 9, leading: 12, bottom: 4, trailing: 12)
        collectionImportStrip.backgroundColor = Companion.inset
        collectionImportStrip.layer.cornerRadius = 12
        collectionImportStrip.layer.cornerCurve = .continuous
        collectionImportContainer.accessibilityIdentifier = "Biblioteca.Importación.Activa"
        collectionImportButton.configuration = Companion.link("Ver importación", symbol: "arrow.right")
        collectionImportButton.contentHorizontalAlignment = .leading
        collectionImportButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        collectionImportButton.addAction(UIAction { [weak self] _ in
            guard let self, self.presentedViewController == nil else { return }
            self.presentImportProgress()
        }, for: .primaryActionTriggered)
        collectionImportStrip.addArrangedSubview(collectionImportLabel)
        collectionImportStrip.addArrangedSubview(collectionImportButton)
        collectionImportContainer.clipsToBounds = true
        collectionImportStrip.translatesAutoresizingMaskIntoConstraints = false
        collectionImportContainer.addSubview(collectionImportStrip)
        let stripBottom = collectionImportStrip.bottomAnchor.constraint(equalTo: collectionImportContainer.bottomAnchor)
        stripBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            collectionImportStrip.leadingAnchor.constraint(equalTo: collectionImportContainer.leadingAnchor),
            collectionImportStrip.trailingAnchor.constraint(equalTo: collectionImportContainer.trailingAnchor),
            collectionImportStrip.topAnchor.constraint(equalTo: collectionImportContainer.topAnchor),
            stripBottom,
        ])
        collectionImportContainer.isHidden = true
        headerContent.addArrangedSubview(collectionImportContainer)
    }

    private func buildProgrammaticLayout() {
        wordmarkLabel.text = "Margen"
        headingLabel.text = "Biblioteca"
        emptyTitle.text = "Todavía no hay libros"
        emptyDetail.text = "Importa un EPUB, PDF o TXT para empezar tu colección."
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
        let toolbar = UIStackView(arrangedSubviews: [brandIcon, wordmarkLabel, spacer, importButton])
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
        let margins = headerView.layoutMarginsGuide
        let viewportBottom = tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        viewportBottomConstraint = viewportBottom
        NSLayoutConstraint.activate([
            headerContent.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            headerContent.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            headerContent.topAnchor.constraint(equalTo: margins.topAnchor),
            headerContent.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            viewportBottom,
            tableView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            brandIcon.widthAnchor.constraint(equalToConstant: 34),
            brandIcon.heightAnchor.constraint(equalToConstant: 34),
            emptyContent.topAnchor.constraint(equalTo: emptyStateView.topAnchor, constant: 22),
            emptyBottom,
            emptyContent.leadingAnchor.constraint(equalTo: emptyStateView.leadingAnchor, constant: 24),
            emptyContent.trailingAnchor.constraint(equalTo: emptyStateView.trailingAnchor, constant: -24),
            importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            emptyImportButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            emptyIcon.heightAnchor.constraint(equalToConstant: 184),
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
        let library = documents()
        let recent = library
            .filter { $0.importState == .ready && $0.lastOpenedAt != nil }
            .max { ($0.lastOpenedAt ?? .distantPast) < ($1.lastOpenedAt ?? .distantPast) }
        featuredDocumentID = (recent ?? library.first(where: { $0.importState == .ready }))?.id
        let count = library.count
        emptyStateView.isHidden = count != 0
        summaryLabel.isHidden = count == 0
        if count == 0, emptyMargi == nil {
            let character = MargiView(context: .emptyLibrary)
            character.accessibilityIdentifier = "Biblioteca.Margi"
            character.translatesAutoresizingMaskIntoConstraints = false
            emptyIcon.addSubview(character)
            NSLayoutConstraint.activate([
                character.leadingAnchor.constraint(equalTo: emptyIcon.leadingAnchor),
                character.trailingAnchor.constraint(equalTo: emptyIcon.trailingAnchor),
                character.topAnchor.constraint(equalTo: emptyIcon.topAnchor),
                character.bottomAnchor.constraint(equalTo: emptyIcon.bottomAnchor),
            ])
            emptyMargi = character
        }
        renderToolbar()
        summaryLabel.text = switch count {
        case 1: "1 documento"
        default: "\(count) documentos"
        }
        updateDisplayedRows()
        view.setNeedsLayout()
    }

    private func updateDisplayedRows() {
        usesEditorialSpread = wantsEditorialSpread
        let library = documents()
        let featured = library.first { $0.id == featuredDocumentID }
        let remaining = library.filter { $0.id != featuredDocumentID }
        displayedRows = featured.map { [[$0]] } ?? []
        let columns = usesEditorialSpread ? 2 : 1
        for start in stride(from: 0, to: remaining.count, by: columns) {
            displayedRows.append(Array(remaining[start..<min(start + columns, remaining.count)]))
        }
        tableView.reloadData()
    }

    private var wantsEditorialSpread: Bool {
        tableView.bounds.width >= 390 && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    private func documentAtRow(_ indexPath: IndexPath) -> ReadingDocument? {
        guard displayedRows.indices.contains(indexPath.row) else { return nil }
        let row = displayedRows[indexPath.row]
        if usesEditorialSpread, row.first?.id != featuredDocumentID { return nil }
        return row.first
    }

    private func renderToolbar() {
        let job = importer.job
        let importing = job?.state == .importing
        let canImport = !importer.hasActiveJob && !importing
        let canRecover = job.map { $0.state == .failed || $0.state == .partial } ?? false
        var topAction = Companion.link(importing ? "Importando…" : "Importar", symbol: "square.and.arrow.down")
        topAction.showsActivityIndicator = importing
        importButton.configuration = topAction
        importButton.isEnabled = canImport
        var emptyAction = Companion.primary(
            importing ? "Importando…" : canRecover ? "Intentar otra vez" : "Importar archivo",
            symbol: "square.and.arrow.down"
        )
        emptyAction.showsActivityIndicator = importing
        emptyImportButton.configuration = emptyAction
        emptyImportButton.isEnabled = canImport
        emptyTitle.text = importing ? "Importando el documento" : canRecover ? "No se completó la importación" : "Todavía no hay libros"
        emptyDetail.text = if importing {
            "La lectura estará disponible a medida que se guarde el texto."
        } else if canRecover {
            job?.errorMessage ?? "Puedes intentar importar otro archivo."
        } else {
            "Importa un EPUB, PDF o TXT para empezar tu colección."
        }
        let pose: MargiContext = importing ? .importing : canRecover ? .reviewResult(hasMistakes: true) : .emptyLibrary
        emptyMargi?.setContext(pose, animated: view.window != nil)
        renderCollectionImport(job)
        view.setNeedsLayout()
    }

    private func renderCollectionImport(_ job: ImportCoordinator.Job?) {
        collectionImportContainer.isHidden = true
        guard !documents().isEmpty, let job else { return }
        switch job.state {
        case .importing:
            collectionImportLabel.text = job.total > 0
                ? "Importando \(job.completed) de \(job.total) · \(job.title)"
                : "Preparando la importación · \(job.title)"
        case .partial:
            collectionImportLabel.text = "Importación incompleta · \(job.title)"
        case .failed:
            collectionImportLabel.text = "No se completó la importación · \(job.title)"
        case .ready:
            return
        }
        collectionImportContainer.isHidden = false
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

    @IBAction func chooseFile() {
        guard !importer.hasActiveJob, presentedViewController == nil else { return }
        guard viewIfLoaded?.window != nil else {
            opensPickerOnAppearance = true
            return
        }
        importer.beginManualPresentation()
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    private func presentImportProgress() {
        importer.beginManualPresentation()
        let controller = ImportProgressViewController.instantiate(
            importer: importer,
            context: context,
            consumeFirstAnimation: { [weak self] id in
                guard let self, self.lastAnimatedImportJob != id else { return false }
                self.lastAnimatedImportJob = id
                return true
            },
            onOpen: { [weak self] id in
                guard let self, !self.importer.isRemovingDocument(id) else { return }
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
        guard canResume(document), !importer.hasActiveJob else { return }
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

    private func confirmDeletion(_ document: ReadingDocument, sourceView: UIView? = nil) {
        let documentID = document.id
        let objectID = document.objectID
        guard !importer.isRemovingDocument(documentID) else { return }
        let alert = UIAlertController(
            title: "¿Eliminar este documento?",
            message: "Se eliminará «\(document.title)» de este iPhone, con su avance de lectura y sus repasos guardados. Esta acción no se puede deshacer.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Eliminar documento", style: .destructive) { [weak self] _ in
            self?.performDeletion(documentID: documentID, objectID: objectID)
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        if let popover = alert.popoverPresentationController {
            let source: UIView = sourceView.flatMap { $0.window == nil ? nil : $0 } ?? view
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        present(alert, animated: true)
    }

    private func performDeletion(documentID: UUID, objectID: NSManagedObjectID) {
        guard importer.beginDocumentRemoval(documentID) else { return }
        updateDisplayedRows()

        Task { [weak self, context, importer] in
            await importer.cancelImportForDocumentRemoval(documentID)
            AppServices.audioPreparation?.pause(documentID: documentID)
            let outcome = await DocumentRemoval.perform(objectID, in: context) {
                DefaultLibraryImporter.recordBundledDocumentRemoval(documentID)
            }
            importer.endDocumentRemoval(documentID, deleted: outcome == .deleted)
            if case let .failed(message) = outcome {
                self?.updateDisplayedRows()
                self?.showError(message, title: "No se pudo eliminar")
            }
        }
    }

    private func showError(_ message: String, title: String = "No se pudo importar") {
        let alert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Aceptar", style: .cancel))
        present(alert, animated: true)
    }

    static func audioDigests(document: ReadingDocument, in context: NSManagedObjectContext) -> [String] {
        (try? DocumentRemoval.audioDigests(document: document, in: context)) ?? []
    }
}

// MARK: - Data source

extension LibraryViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayedRows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if documentAtRow(indexPath) == nil {
            let spread = tableView.dequeueReusableCell(
                withIdentifier: LibrarySpreadCell.reuseIdentifier, for: indexPath
            ) as! LibrarySpreadCell
            spread.configure(displayedRows[indexPath.row]) { [weak self] tile, document in
                guard let self else { return }
                let documentID = document.id
                tile.configure(
                    document, subtitle: self.subtitle(for: document), menu: self.documentMenu(document, sourceView: tile),
                    open: { [weak self] in self?.openDocument(documentID) }
                )
            }
            return spread
        }
        let cell = tableView.dequeueReusableCell(
            withIdentifier: LibraryDocumentCell.reuseIdentifier,
            for: indexPath
        ) as! LibraryDocumentCell
        let document = displayedRows[indexPath.row][0]
        let canDelete = !importer.isRemovingDocument(document.id)
        cell.configure(
            document: document,
            subtitle: subtitle(for: document),
            featured: document.id == featuredDocumentID,
            stacked: traitCollection.preferredContentSizeCategory.isAccessibilityCategory,
            canResume: canResume(document),
            resumeEnabled: !importer.hasActiveJob,
            menu: documentMenu(document, sourceView: cell),
            onDelete: canDelete ? { [weak self, weak cell] in self?.confirmDeletion(document, sourceView: cell) } : nil,
            onOpen: { [weak self, id = document.id] in self?.openDocument(id) },
            onResume: { [weak self] in self?.resume(document) }
        )
        return cell
    }

    private func subtitle(for document: ReadingDocument) -> String {
        if importer.isRemovingDocument(document.id) { return "\(document.format.displayName) · Eliminando…" }
        let importProgress = document.importTotal > 0 ? "\(document.importCursor) de \(document.importTotal)" : nil
        let state = switch document.importState {
        case .importing: ["Importando", importProgress].compactMap { $0 }.joined(separator: " · ")
        case .partial: ["Importación incompleta", importProgress].compactMap { $0 }.joined(separator: " · ")
        case .failed: "Importación con error"
        case .ready: document.resumableParagraphID != nil ? "Continuar lectura" : "Sin empezar"
        }
        return "\(document.format.displayName) · \(state)"
    }
}

// MARK: - Delegate

extension LibraryViewController: UITableViewDelegate {
    /// Opening a document is the row's NavigationLink equivalent.
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if let document = documentAtRow(indexPath) { openDocument(document.id) }
    }

    private func openDocument(_ documentID: UUID) {
        guard !importer.isRemovingDocument(documentID) else { return }
        onOpenReader(documentID)
    }

    func tableView(
        _ tableView: UITableView,
        leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard let document = documentAtRow(indexPath), canResume(document) else { return nil }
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
        guard let document = documentAtRow(indexPath), !importer.isRemovingDocument(document.id) else { return nil }
        let action = UIContextualAction(style: .destructive, title: "Eliminar") { [weak self] _, _, completion in
            self?.confirmDeletion(document, sourceView: tableView.cellForRow(at: indexPath))
            completion(false)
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
        guard let document = documentAtRow(indexPath), !importer.isRemovingDocument(document.id) else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self, weak tableView] _ in
            self?.documentMenu(document, sourceView: tableView?.cellForRow(at: indexPath))
        })
    }

    private func documentMenu(_ document: ReadingDocument, sourceView: UIView?) -> UIMenu {
        guard !importer.isRemovingDocument(document.id) else { return UIMenu(children: []) }
        var actions: [UIMenuElement] = []
        if canResume(document) {
            // Cells keep their menu while the importer changes state.
            actions.append(UIDeferredMenuElement.uncached { [weak self, weak document] complete in
                guard let self, let document, self.canResume(document) else {
                    complete([])
                    return
                }
                complete([UIAction(
                    title: "Continuar importación",
                    attributes: self.importer.hasActiveJob ? [.disabled] : []
                ) { [weak self, weak document] _ in
                    guard let document else { return }
                    self?.resume(document)
                }])
            })
        }
        actions.append(UIAction(title: "Eliminar", attributes: .destructive) { [weak self, weak sourceView] _ in
            self?.confirmDeletion(document, sourceView: sourceView)
        })
        return UIMenu(children: actions)
    }

    private func canResume(_ document: ReadingDocument) -> Bool {
        !importer.isRemovingDocument(document.id)
            && (document.importState == .partial || document.importState == .failed)
            && document.storedSourceURL != nil
    }
}

// MARK: - Changes

extension LibraryViewController: NSFetchedResultsControllerDelegate {
    func controllerDidChangeContent(_ controller: NSFetchedResultsController<NSFetchRequestResult>) {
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
        let options = ImportOptionsViewController.instantiate(fileName: url.lastPathComponent)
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

    private typealias Style = MargenTheme.Companion
    @IBOutlet private var row: UIStackView!
    @IBOutlet private var summary: UIStackView!
    @IBOutlet private var cover: UIImageView!
    @IBOutlet private var featureLabel: UILabel!
    @IBOutlet private var menuButton: UIButton!
    @IBOutlet private var featureAction: UIButton!
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var subtitleLabel: UILabel!
    @IBOutlet private var resumeButton: UIButton!
    @IBOutlet private var resumeContainer: UIView!
    @IBOutlet private var compactMenuWidth: NSLayoutConstraint?
    private let artwork = CompanionDocumentArtworkView()
    private var artworkWidth: NSLayoutConstraint?
    private var artworkHeight: NSLayoutConstraint?
    private var onResume: (() -> Void)?
    private var onOpen: (() -> Void)?

    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        isAccessibilityElement = true
        accessibilityTraits.insert(.button)
        contentView.preservesSuperviewLayoutMargins = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        contentView.directionalLayoutMargins = .init(
            top: 0, leading: Style.Typography.margin, bottom: 0, trailing: Style.Typography.margin
        )
        row.accessibilityIdentifier = "Biblioteca.Tarjeta"
        row.isLayoutMarginsRelativeArrangement = true
        row.layer.cornerRadius = 17
        row.layer.cornerCurve = .continuous

        featureAction.backgroundColor = .clear
        featureAction.configuration = Style.primary("Continuar leyendo")
        featureAction.accessibilityIdentifier = "Biblioteca.Continuar"
        featureAction.contentHorizontalAlignment = .leading
        Style.Typography.style(featureLabel, as: .caption1, weight: .semibold)
        featureLabel.textColor = Style.warningText
        Style.Typography.style(subtitleLabel, as: .footnote)
        subtitleLabel.accessibilityIdentifier = "Biblioteca.Metadatos"
        subtitleLabel.textColor = Style.muted
        titleLabel.textColor = Style.text

        menuButton.setTitle(nil, for: .normal)
        menuButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menuButton.tintColor = Style.muted
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.accessibilityIdentifier = "Biblioteca.AccionesObra"

        // Covers are loaded asynchronously from the assigned book. The real
        // cover asset in the XIB is only visible on the Interface Builder canvas.
        cover.image = nil
        cover.addSubview(artwork)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        let snug = artwork.trailingAnchor.constraint(equalTo: cover.trailingAnchor)
        snug.priority = .defaultHigh
        let artWidth = artwork.widthAnchor.constraint(equalToConstant: 48)
        let artHeight = artwork.heightAnchor.constraint(equalToConstant: 64)
        artworkWidth = artWidth
        artworkHeight = artHeight
        NSLayoutConstraint.activate([
            artWidth, artHeight,
            artwork.leadingAnchor.constraint(equalTo: cover.leadingAnchor),
            artwork.topAnchor.constraint(equalTo: cover.topAnchor),
            artwork.bottomAnchor.constraint(equalTo: cover.bottomAnchor),
            artwork.trailingAnchor.constraint(lessThanOrEqualTo: cover.trailingAnchor),
            snug,
        ])
    }

    @IBAction private func openDocument() { onOpen?() }

    @IBAction private func resumeDocument() { onResume?() }

    override func layoutSubviews() {
        let inset = Style.Typography.columnInset(for: bounds.width)
        if contentView.directionalLayoutMargins.leading != inset {
            contentView.directionalLayoutMargins = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
        }
        super.layoutSubviews()
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        row.alpha = highlighted ? 0.72 : 1
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        artwork.resetPreview()
        onOpen = nil
        onResume = nil
        menuButton.menu = nil
        accessibilityCustomActions = nil
        resumeContainer.isHidden = true
    }

    func configure(
        document: ReadingDocument,
        subtitle: String,
        featured: Bool,
        stacked: Bool,
        canResume: Bool,
        resumeEnabled: Bool,
        menu: UIMenu,
        onDelete: (() -> Void)?,
        onOpen: @escaping () -> Void,
        onResume: @escaping () -> Void
    ) {
        Style.Typography.style(titleLabel, as: featured ? .title2 : .headline, weight: featured ? .bold : .semibold)
        titleLabel.text = document.title
        titleLabel.lineBreakMode = .byWordWrapping
        subtitleLabel.text = subtitle
        let hasSavedPosition = document.resumableParagraphID != nil
        featureLabel.isHidden = !featured
        featureLabel.text = hasSavedPosition ? "Lectura actual" : "En tu biblioteca"
        featureAction.isHidden = !featured
        featureAction.configuration = Style.primary(hasSavedPosition ? "Continuar leyendo" : "Comenzar a leer")
        self.onOpen = onOpen
        artwork.configure(document)
        if stacked {
            compactMenuWidth?.isActive = false
            summary.axis = .vertical
            summary.alignment = .fill
        } else {
            summary.alignment = .center
            summary.axis = .horizontal
            compactMenuWidth?.isActive = true
        }
        menuButton.menu = menu
        menuButton.isEnabled = !menu.children.isEmpty
        menuButton.accessibilityLabel = "Acciones de \(document.title)"
        artworkWidth?.constant = featured ? 110 : 76
        artworkHeight?.constant = featured ? 147 : 102
        row.backgroundColor = featured ? Style.inset : .clear
        row.directionalLayoutMargins = .init(
            top: featured ? 12 : 8, leading: featured ? 10 : 0,
            bottom: featured ? 12 : 10, trailing: featured ? 10 : 0
        )
        resumeButton.configuration = Style.link("Continuar importación", symbol: "arrow.clockwise")
        self.onResume = onResume
        resumeContainer.isHidden = !canResume
        resumeButton.isEnabled = resumeEnabled
        resumeButton.accessibilityLabel = "Continuar importación de \(document.title)"
        accessibilityLabel = [document.title, subtitle].joined(separator: ". ")
        var actions: [UIAccessibilityCustomAction] = []
        if canResume && resumeEnabled {
            actions.append(UIAccessibilityCustomAction(name: "Continuar importación") { [weak self] _ in
                guard let action = self?.onResume else { return false }
                action()
                return true
            })
        }
        if let onDelete {
            actions.append(UIAccessibilityCustomAction(name: "Eliminar documento") { _ in
                onDelete()
                return true
            })
        }
        accessibilityCustomActions = actions
    }
}

/// A reusable shelf row. Each work has independent native open and menu
/// buttons, so a two-column row never redirects an action to its neighbor.
private final class LibrarySpreadCell: UITableViewCell {
    static let reuseIdentifier = "LibrarySpreadCell"
    private let tiles = [LibraryShelfTile(), LibraryShelfTile()]

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        let row = UIStackView(arrangedSubviews: tiles)
        row.alignment = .top
        row.distribution = .fillEqually
        row.spacing = 16
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.insetsLayoutMarginsFromSafeArea = false
        contentView.addSubview(row)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14).withFallbackPriority(),
        ])
        accessibilityIdentifier = "Biblioteca.Estante"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func layoutSubviews() {
        let inset = MargenTheme.Companion.Typography.columnInset(for: bounds.width)
        if contentView.directionalLayoutMargins.leading != inset {
            contentView.directionalLayoutMargins = .init(top: 0, leading: inset, bottom: 0, trailing: inset)
        }
        super.layoutSubviews()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        for tile in tiles { tile.reset() }
    }

    func configure(_ documents: [ReadingDocument], configureTile: (LibraryShelfTile, ReadingDocument) -> Void) {
        for (index, tile) in tiles.enumerated() {
            if documents.indices.contains(index) {
                tile.alpha = 1
                tile.isUserInteractionEnabled = true
                tile.accessibilityElementsHidden = false
                configureTile(tile, documents[index])
            } else {
                tile.reset()
                tile.alpha = 0
                tile.isUserInteractionEnabled = false
                tile.accessibilityElementsHidden = true
            }
        }
    }
}

private final class LibraryShelfTile: UIView {
    private typealias Style = MargenTheme.Companion
    private let artwork = CompanionDocumentArtworkView()
    private let title = UILabel()
    private let metadata = UILabel()
    private let openButton = UIButton(type: .system)
    private let menuButton = UIButton(type: .system)
    private var open: (() -> Void)?

    init() {
        super.init(frame: .zero)
        Style.Typography.style(title, as: .headline, weight: .semibold)
        title.lineBreakMode = .byWordWrapping
        Style.Typography.style(metadata, as: .footnote)
        metadata.lineBreakMode = .byWordWrapping
        title.textColor = Style.text
        metadata.textColor = Style.muted
        metadata.accessibilityIdentifier = "Biblioteca.Metadatos"

        let cover = UIView()
        cover.addSubview(artwork)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        let preferredCover = artwork.widthAnchor.constraint(equalTo: cover.widthAnchor)
        preferredCover.priority = .defaultHigh
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(lessThanOrEqualTo: cover.widthAnchor),
            artwork.widthAnchor.constraint(lessThanOrEqualToConstant: 153),
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 4.0 / 3.0),
            artwork.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
            artwork.topAnchor.constraint(equalTo: cover.topAnchor, constant: 6),
            artwork.bottomAnchor.constraint(equalTo: cover.bottomAnchor, constant: -4),
            preferredCover,
        ])
        let face = UIStackView(arrangedSubviews: [cover, title])
        face.axis = .vertical
        face.spacing = 4
        face.setCustomSpacing(9, after: cover)
        face.isUserInteractionEnabled = false
        face.accessibilityElementsHidden = true
        face.translatesAutoresizingMaskIntoConstraints = false
        openButton.addSubview(face)
        openButton.accessibilityIdentifier = "Biblioteca.AbrirObra"
        openButton.addAction(UIAction { [weak self] _ in self?.open?() }, for: .primaryActionTriggered)
        menuButton.accessibilityIdentifier = "Biblioteca.AccionesObra"
        menuButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        menuButton.tintColor = Style.muted
        menuButton.showsMenuAsPrimaryAction = true
        metadata.isAccessibilityElement = false
        let footer = UIStackView(arrangedSubviews: [metadata, menuButton])
        footer.alignment = .center
        footer.spacing = 4
        let tile = UIStackView(arrangedSubviews: [openButton, footer, Style.divider()])
        tile.axis = .vertical
        tile.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tile)
        NSLayoutConstraint.activate([
            menuButton.widthAnchor.constraint(equalToConstant: 44),
            menuButton.heightAnchor.constraint(equalToConstant: 44),
            face.leadingAnchor.constraint(equalTo: openButton.leadingAnchor),
            face.trailingAnchor.constraint(equalTo: openButton.trailingAnchor),
            face.topAnchor.constraint(equalTo: openButton.topAnchor),
            face.bottomAnchor.constraint(equalTo: openButton.bottomAnchor),
            tile.leadingAnchor.constraint(equalTo: leadingAnchor),
            tile.trailingAnchor.constraint(equalTo: trailingAnchor),
            tile.topAnchor.constraint(equalTo: topAnchor),
            tile.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func configure(_ document: ReadingDocument, subtitle: String, menu: UIMenu, open: @escaping () -> Void) {
        artwork.configure(document)
        title.text = document.title
        metadata.text = subtitle
        openButton.accessibilityLabel = [document.title, subtitle].joined(separator: ". ")
        menuButton.accessibilityLabel = "Acciones de \(document.title)"
        menuButton.menu = menu
        menuButton.isEnabled = !menu.children.isEmpty
        self.open = open
    }

    func reset() {
        artwork.resetPreview()
        title.text = nil
        metadata.text = nil
        openButton.accessibilityLabel = nil
        menuButton.menu = nil
        open = nil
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

    private enum RemovalError: Error {
        case invalidDocument
    }

    private struct RemovalPlan {
        let documentID: UUID
        let relativePath: String?
        let audioDigests: [String]
        let deletedObjectIDs: [NSManagedObjectID]
    }

    private static let timing = OSLog(subsystem: "app.margen", category: "Library deletion")
    private static let logger = Logger(subsystem: "app.margen", category: "Library deletion")

    @MainActor
    static func perform(
        _ objectID: NSManagedObjectID,
        in context: NSManagedObjectContext,
        onCommitted: () -> Void = {}
    ) async -> Outcome {
        guard !objectID.isTemporaryID, let coordinator = context.persistentStoreCoordinator else {
            return .failed("No se pudo eliminar el documento. Inténtalo de nuevo.")
        }
        let worker = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        worker.persistentStoreCoordinator = coordinator
        worker.undoManager = nil
        let mergesCascades = context.automaticallyMergesChangesFromParent

        let plan: RemovalPlan
        do {
            plan = try await worker.perform {
                let trace = OSSignpostID(log: timing)
                os_signpost(.begin, log: timing, name: "Document deletion commit", signpostID: trace)
                defer { os_signpost(.end, log: timing, name: "Document deletion commit", signpostID: trace) }
                guard let document = try worker.existingObject(with: objectID) as? ReadingDocument else {
                    throw RemovalError.invalidDocument
                }
                let relativePath = document.sourceRelativePath
                let documentID = document.id
                let digests = hasCachedAudio() ? try audioDigests(document: document, in: worker) : []
                worker.delete(document)
                worker.processPendingChanges()
                // The main store already merges writer saves for related
                // objects. Merge the row explicitly without enumerating a
                // large cascade a second time in the interactive context.
                let deletedIDs = mergesCascades ? [objectID] : worker.deletedObjects.map(\.objectID)
                try worker.save()
                return RemovalPlan(
                    documentID: documentID,
                    relativePath: relativePath,
                    audioDigests: digests,
                    deletedObjectIDs: deletedIDs.contains(objectID) ? deletedIDs : deletedIDs + [objectID]
                )
            }
        } catch {
            logger.error("Document deletion could not be committed (\((error as NSError).code, privacy: .public)).")
            return .failed("No se pudo eliminar el documento. Se conserva en tu biblioteca. Inténtalo de nuevo.")
        }

        NSManagedObjectContext.mergeChanges(
            fromRemoteContextSave: [NSDeletedObjectsKey: plan.deletedObjectIDs],
            into: [context]
        )
        await context.perform(schedule: .enqueued) {}
        onCommitted()
        ReadingReminder.cancel(for: plan.documentID)

        let updatedIDs: [NSManagedObjectID] = await worker.perform {
            let trace = OSSignpostID(log: timing)
            os_signpost(.begin, log: timing, name: "Document deletion cleanup", signpostID: trace)
            defer { os_signpost(.end, log: timing, name: "Document deletion cleanup", signpostID: trace) }
            DocumentStorage.deleteSource(relativePath: plan.relativePath)
            DocumentStorage.deleteImages(documentID: plan.documentID)
            SpeechAudioCache.remove(digests: plan.audioDigests)

            // Chunks shared by another book can be fetched again through
            // its own consent. Only manifests for the affected keys change.
            var updatedIDs: [NSManagedObjectID] = []
            for start in stride(from: 0, to: plan.audioDigests.count, by: 128) {
                let batch = plan.audioDigests[start..<min(start + 128, plan.audioDigests.count)]
                do {
                    updatedIDs += try BookAudioPreparation.reconcileMissingCachedAudio(context: worker, digests: batch)
                } catch {
                    worker.rollback()
                    logger.error("A shared audio cache manifest could not be updated (\((error as NSError).code, privacy: .public)).")
                }
            }
            return updatedIDs
        }
        if !updatedIDs.isEmpty {
            NSManagedObjectContext.mergeChanges(fromRemoteContextSave: [NSUpdatedObjectsKey: updatedIDs], into: [context])
            await context.perform(schedule: .enqueued) {}
        }
        return .deleted
    }

    private static func hasCachedAudio() -> Bool {
        [SpeechAudioCache.ephemeralDirectory, SpeechAudioCache.preparedDirectory].contains { directory in
            let files = FileManager.default.enumerator(atPath: directory.path)
            return files?.nextObject() != nil
        }
    }

    /// Prepared digests come from their manifest. On-demand passages use
    /// the same block and chunk boundaries as the playback path.
    static func audioDigests(document: ReadingDocument, in context: NSManagedObjectContext) throws -> [String] {
        let manifest = NSFetchRequest<PreparedAudioChunk>(entityName: "PreparedAudioChunk")
        manifest.predicate = NSPredicate(format: "document == %@", document)
        manifest.fetchBatchSize = 128
        var digests = Set(try context.fetch(manifest).lazy.map(\.digestHex).filter { !$0.isEmpty })

        let paragraphs = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        paragraphs.predicate = NSPredicate(format: "document == %@", document)
        paragraphs.fetchBatchSize = 128
        for paragraph in try context.fetch(paragraphs) where paragraph.kind != .image {
            for chunk in BookAudioPreparation.playbackChunks(for: paragraph.text) {
                digests.insert(SpeechAudioCache.digest(of: chunk.text, language: chunk.language))
            }
        }
        return Array(digests)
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

    @IBOutlet private var stateIcon: UIImageView! = UIImageView()
    private let artwork = MargiView(context: .importing)
    @IBOutlet private var previewCopy: UIStackView! = UIStackView()
    @IBOutlet private var previewCard: UIStackView! = UIStackView()
    @IBOutlet private var stateLabel: UILabel! = UILabel()
    @IBOutlet private var titleLabel: UILabel! = UILabel()
    @IBOutlet private var progressBar: UIProgressView! = UIProgressView(progressViewStyle: .default)
    @IBOutlet private var progressLabel: UILabel! = UILabel()
    @IBOutlet private var spinner: UIActivityIndicatorView! = UIActivityIndicatorView(style: .medium)
    @IBOutlet private var detailLabel: UILabel! = UILabel()
    @IBOutlet private var primaryButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var secondaryButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var cancelButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var contentStack: UIStackView! = UIStackView()

    @IBOutlet private var artworkHost: UIView?
    @IBOutlet private var previewArtwork: UIImageView?
    private var primaryAction: (() -> Void)?
    private var secondaryAction: (() -> Void)?

    private let consumeFirstAnimation: ((UUID) -> Bool)?
    private var isShowingProgress = false
    private var lastAnimatedJobID: UUID?
    private var cancellables: Set<AnyCancellable> = []

    static func instantiate(
        importer: ImportCoordinator, context: NSManagedObjectContext,
        consumeFirstAnimation: ((UUID) -> Bool)? = nil,
        onOpen: @escaping (UUID) -> Void
    ) -> ImportProgressViewController {
        if Bundle.main.url(forResource: "Importacion", withExtension: "storyboardc") == nil {
            return ImportProgressViewController(
                importer: importer, context: context,
                consumeFirstAnimation: consumeFirstAnimation, onOpen: onOpen
            )
        }
        return UIStoryboard(name: "Importacion", bundle: nil)
            .instantiateViewController(identifier: "ImportProgressViewController") { coder in
                ImportProgressViewController(
                    coder: coder, importer: importer, context: context,
                    consumeFirstAnimation: consumeFirstAnimation, onOpen: onOpen
                )
            }
    }

    private init?(
        coder: NSCoder, importer: ImportCoordinator, context: NSManagedObjectContext,
        consumeFirstAnimation: ((UUID) -> Bool)?,
        onOpen: @escaping (UUID) -> Void
    ) {
        self.importer = importer
        self.context = context
        self.onOpen = onOpen
        self.consumeFirstAnimation = consumeFirstAnimation
        super.init(coder: coder)
        title = "Importar"
    }

    init(
        importer: ImportCoordinator, context: NSManagedObjectContext,
        consumeFirstAnimation: ((UUID) -> Bool)? = nil,
        onOpen: @escaping (UUID) -> Void
    ) {
        self.importer = importer
        self.context = context
        self.onOpen = onOpen
        self.consumeFirstAnimation = consumeFirstAnimation
        super.init(nibName: nil, bundle: nil)
        title = "Importar"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use the initializer that receives the import job.") }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShowingProgress = true
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShowingProgress = false
        artwork.stopGesture()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        importer.endManualPresentation()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        configureLayout()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        center.publisher(for: UIScene.didActivateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self, let scene = notification.object as? UIScene,
                      self.viewIfLoaded?.window?.windowScene === scene else { return }
                self.render()
            }
            .store(in: &cancellables)
        render()
    }

    private func configureLayout() {
        view.backgroundColor = Theme.canvas
        artwork.accessibilityIdentifier = "Importación.Margi"
        if let artworkHost {
            previewArtwork?.removeFromSuperview()
            artwork.translatesAutoresizingMaskIntoConstraints = false
            artworkHost.addSubview(artwork)
            NSLayoutConstraint.activate([
                artwork.leadingAnchor.constraint(equalTo: artworkHost.leadingAnchor),
                artwork.trailingAnchor.constraint(equalTo: artworkHost.trailingAnchor),
                artwork.topAnchor.constraint(equalTo: artworkHost.topAnchor),
                artwork.bottomAnchor.constraint(equalTo: artworkHost.bottomAnchor),
                previewCopy.widthAnchor.constraint(lessThanOrEqualTo: previewCard.layoutMarginsGuide.widthAnchor),
            ])
        } else {
            buildLegacyLayout()
        }

        let buttons: [UIButton] = [primaryButton, secondaryButton, cancelButton]
        for button in buttons {
            button.setTitle(nil, for: .normal)
            button.backgroundColor = .clear
        }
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
        contentStack.setCustomSpacing(6, after: progressBar)

        updateLayoutForTextSize()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ImportProgressViewController, _) in
            controller.updateLayoutForTextSize()
        }
    }

    /// The old callers remain available until Importacion is copied into the target.
    private func buildLegacyLayout() {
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
        previewCopy.addArrangedSubview(state)
        previewCopy.addArrangedSubview(titleLabel)
        previewCopy.axis = .vertical
        previewCopy.spacing = 5
        artwork.accessibilityIdentifier = "Importación.Margi"
        previewCard.addArrangedSubview(previewCopy)
        previewCard.addArrangedSubview(artwork)
        previewCard.alignment = .center
        previewCard.spacing = 10
        let buttons: [UIButton] = [primaryButton, secondaryButton, cancelButton]
        for button in buttons {
            let height = button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            height.priority = UILayoutPriority(999)
            height.isActive = true
        }
        primaryButton.addTarget(self, action: #selector(primaryTapped), for: .primaryActionTriggered)
        secondaryButton.addTarget(self, action: #selector(secondaryTapped), for: .primaryActionTriggered)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .primaryActionTriggered)

        contentStack.addArrangedSubview(previewCard)
        contentStack.addArrangedSubview(progressBar)
        contentStack.addArrangedSubview(spinner)
        contentStack.addArrangedSubview(progressLabel)
        contentStack.addArrangedSubview(detailLabel)
        contentStack.addArrangedSubview(primaryButton)
        contentStack.addArrangedSubview(secondaryButton)
        contentStack.addArrangedSubview(cancelButton)
        let artworkHeight = artwork.heightAnchor.constraint(equalToConstant: 122)
        artworkHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            artwork.widthAnchor.constraint(equalToConstant: 112),
            artworkHeight,
            previewCopy.widthAnchor.constraint(lessThanOrEqualTo: previewCard.layoutMarginsGuide.widthAnchor),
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

    @IBAction private func primaryTapped() { primaryAction?() }
    @IBAction private func secondaryTapped() { secondaryAction?() }

    @IBAction private func cancelTapped() {
        guard importer.job?.state == .importing else { return }
        artwork.stopGesture()
        importer.cancel()
    }

    private func updateLayoutForTextSize() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        previewCard.axis = large ? .vertical : .horizontal
        previewCard.alignment = large ? .leading : .center
    }

    private func render() {
        guard let job = importer.job else {
            artwork.stopGesture()
            detailLabel.text = "No hay ninguna importación en curso."
            previewCard.isHidden = true
            progressBar.isHidden = true
            spinner.isHidden = true
            spinner.stopAnimating()
            progressLabel.isHidden = true
            setButton(primaryButton, title: nil)
            setButton(secondaryButton, title: nil)
            cancelButton.isHidden = true
            return
        }

        previewCard.isHidden = false
        titleLabel.text = job.title
        updateArtwork(for: job)

        switch job.state {
        case .importing:
            applyHeader(symbol: "arrow.down.circle", text: "Importando", color: .label)
            if job.total > 0 {
                progressBar.isHidden = false
                progressBar.setProgress(Float(job.fraction), animated: !UIAccessibility.isReduceMotionEnabled)
                spinner.isHidden = true
                spinner.stopAnimating()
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

        case .ready:
            applyHeader(symbol: "checkmark.circle.fill", text: "Listo", color: .label)
            progressBar.isHidden = true
            spinner.isHidden = true
            spinner.stopAnimating()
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
            spinner.stopAnimating()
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
            detailLabel.text = job.errorMessage ?? "Selecciona otro archivo para volver a intentar la importación."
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

    private func updateArtwork(for job: ImportCoordinator.Job) {
        let pose: MargiContext = switch job.state {
        case .importing: .importing
        case .ready: .reading
        case .failed, .partial: .reviewResult(hasMistakes: true)
        }
        artwork.setContext(pose, animated: isShowingProgress)
        guard job.state == .importing else {
            artwork.stopGesture()
            return
        }
        guard isShowingProgress, let window = viewIfLoaded?.window,
              UIApplication.shared.applicationState == .active,
              window.windowScene.map({ $0.activationState == .foregroundActive }) ?? true,
              lastAnimatedJobID != job.id else { return }
        lastAnimatedJobID = job.id
        if consumeFirstAnimation?(job.id) ?? true { artwork.play(.pageTurn) }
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
        if button === primaryButton {
            primaryAction = action
        } else {
            secondaryAction = action
        }
        button.isHidden = title == nil
        button.configuration?.title = title
    }
}
