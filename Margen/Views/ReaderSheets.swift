import Combine
import CoreData
import UIKit

// MARK: - Selection actions bar

/// Every action the reader can take on a precise text selection, shown while
/// the selection is active. Copy and Share use exactly the selected text;
/// Translate stays in the system selection menu, which iOS provides natively
/// without any new service or consent.
struct SelectionActions {
    let selectedText: String
    let paragraphRange: NSRange
    let block: ReadingBlock
    let alreadyHighlighted: Bool

    let onHighlight: () -> Void
    let onNote: () -> Void
    let onRemoveHighlight: () -> Void
    let onSearch: () -> Void
    let onCopy: () -> Void
    let onShare: () -> Void
    let onUnderstand: () -> Void
}

final class SelectionActionsBar: UIView {
    private let highlightButton = UIButton(type: .system)
    private let noteButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let searchButton = UIButton(type: .system)
    private let copyButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private let understandButton = UIButton(type: .system)
    private let divider = UIView()
    private var actions: SelectionActions?

    override init(frame: CGRect) {
        super.init(frame: frame)

        func styled(_ button: UIButton, title: String, symbol: String, hint: String? = nil) {
            var configuration = MargenTheme.Interface.action(
                title, symbol: symbol,
                fill: MargenTheme.TabContent.raisedSurface, foreground: MargenTheme.TabContent.text
            )
            configuration.imagePlacement = .top
            configuration.imagePadding = 3
            configuration.titleAlignment = .center
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
            button.configuration = configuration
            button.accessibilityLabel = hint ?? title
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }

        styled(highlightButton, title: "Resaltar", symbol: "highlighter")
        styled(noteButton, title: "Nota", symbol: "note.text")
        styled(removeButton, title: "Quitar", symbol: "highlighter.slash", hint: "Quitar resaltado")
        styled(searchButton, title: "Buscar", symbol: "magnifyingglass", hint: "Buscar en el libro")
        styled(copyButton, title: "Copiar", symbol: "doc.on.doc")
        styled(shareButton, title: "Compartir", symbol: "square.and.arrow.up")
        styled(understandButton, title: "Entender", symbol: "text.bubble")

        let editRow = UIStackView(arrangedSubviews: [highlightButton, removeButton, noteButton, understandButton])
        let shareRow = UIStackView(arrangedSubviews: [searchButton, copyButton, shareButton])
        for row in [editRow, shareRow] {
            row.distribution = .fillEqually
            row.spacing = 4
        }
        let stack = UIStackView(arrangedSubviews: [editRow, shareRow])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        addSubview(stack)
        layer.cornerRadius = MargenTheme.cardRadius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true

        divider.backgroundColor = .separator
        divider.isHidden = true
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)

        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.topAnchor.constraint(equalTo: topAnchor),
            divider.heightAnchor.constraint(equalToConstant: 0.5),
            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        highlightButton.addAction(UIAction { [weak self] _ in self?.actions?.onHighlight() }, for: .primaryActionTriggered)
        noteButton.addAction(UIAction { [weak self] _ in self?.actions?.onNote() }, for: .primaryActionTriggered)
        removeButton.addAction(UIAction { [weak self] _ in self?.actions?.onRemoveHighlight() }, for: .primaryActionTriggered)
        searchButton.addAction(UIAction { [weak self] _ in self?.actions?.onSearch() }, for: .primaryActionTriggered)
        copyButton.addAction(UIAction { [weak self] _ in self?.actions?.onCopy() }, for: .primaryActionTriggered)
        shareButton.addAction(UIAction { [weak self] _ in self?.actions?.onShare() }, for: .primaryActionTriggered)
        understandButton.addAction(UIAction { [weak self] _ in self?.actions?.onUnderstand() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func configure(_ actions: SelectionActions) {
        self.actions = actions
        removeButton.isHidden = !actions.alreadyHighlighted
        highlightButton.isHidden = actions.alreadyHighlighted
        noteButton.isHidden = false
    }
}

// MARK: - Contents: index, bookmarks, highlights and notes

/// The reader's contents sheet, Apple Books style: the section index, the
/// reader's explicit bookmarks, and the list of highlights and notes. Each
/// row routes back into the same document and passage.
final class ReaderContentsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    struct BookmarkRow {
        let paragraphID: UUID
        let blockIndex: Int
        let title: String
        let detail: String
    }

    struct AnnotationRow {
        let annotation: ReaderAnnotation
        let title: String
        let detail: String
    }

    private enum Segment: Int, CaseIterable {
        case index
        case bookmarks
        case annotations

        var title: String {
            switch self {
            case .index: "Índice"
            case .bookmarks: "Marcadores"
            case .annotations: "Notas"
            }
        }
    }

    let sections: [DocumentSection]
    let currentIndex: Int?
    var onSelect: ((DocumentSection) -> Void)?
    var onSelectBookmark: ((BookmarkRow) -> Void)?
    var onSelectAnnotation: ((AnnotationRow) -> Void)?
    var onDeleteAnnotation: ((AnnotationRow) -> Void)?

    private let bookmarkRows: [BookmarkRow]
    private let annotationRows: [AnnotationRow]
    private var segment = Segment.index
    private let selector = UIStackView()
    private let table = UITableView(frame: .zero, style: .plain)

    init(
        sections: [DocumentSection],
        currentIndex: Int?,
        bookmarks: [BookmarkRow],
        annotations: [AnnotationRow]
    ) {
        self.sections = sections
        self.currentIndex = currentIndex
        self.bookmarkRows = bookmarks
        self.annotationRows = annotations
        super.init(nibName: nil, bundle: nil)
        title = "Contenidos"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.TabContent.canvas
        MargenTheme.Interface.styleNavigation(navigationItem)

        selector.spacing = 4
        selector.translatesAutoresizingMaskIntoConstraints = false
        selector.accessibilityIdentifier = "reader.contents.segments"
        selector.isLayoutMarginsRelativeArrangement = true
        selector.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        MargenTheme.Interface.card(selector, fill: MargenTheme.TabContent.raisedSurface, radius: 23)
        for destination in Segment.allCases {
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = "reader.contents.segment.\(destination.rawValue)"
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self] _ in
                self?.segment = destination
                self?.reload()
            }, for: .primaryActionTriggered)
            selector.addArrangedSubview(button)
        }
        renderSelector()

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 52
        table.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(selector)
        view.addSubview(table)
        NSLayoutConstraint.activate([
            selector.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            selector.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            selector.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),

            table.topAnchor.constraint(equalTo: selector.bottomAnchor, constant: 8),
            table.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),

        ])
    }

    private func renderSelector() {
        let palette = MargenTheme.TabContent.self
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        selector.axis = stacked ? .vertical : .horizontal
        selector.distribution = stacked ? .fill : .fillEqually
        for (option, view) in zip(Segment.allCases, selector.arrangedSubviews) {
            guard let button = view as? UIButton else { continue }
            let selected = option == segment
            var configuration = MargenTheme.Interface.action(
                option.title,
                fill: selected ? palette.lavender : palette.raisedSurface,
                foreground: selected ? palette.ink : palette.text
            )
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
            configuration.titleAlignment = .center
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = palette.font(.footnote, weight: selected ? .bold : .semibold)
                return attributes
            }
            button.configuration = configuration
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    private func reload() {
        renderSelector()
        table.reloadData()
        let state: (isEmpty: Bool, title: String, detail: String, symbol: String)
        switch segment {
        case .index:
            state = (sections.isEmpty, "Sin secciones", "Este documento todavía no tiene secciones.", "list.bullet")
        case .bookmarks:
            state = (bookmarkRows.isEmpty, "Sin marcadores", "Usa «Agregar marcador» en el menú del lector.", "bookmark")
        case .annotations:
            state = (annotationRows.isEmpty, "Sin notas ni resaltados", "Selecciona texto para empezar.", "note.text")
        }
        table.backgroundView = state.isEmpty
            ? MargenTheme.Interface.emptyState(title: state.title, detail: state.detail, symbol: state.symbol)
            : nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch segment {
        case .index: return sections.count
        case .bookmarks: return bookmarkRows.count
        case .annotations: return annotationRows.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ContentsCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ContentsCell")
        var configuration = UIListContentConfiguration.subtitleCell()
        configuration.textProperties.numberOfLines = 0
        configuration.secondaryTextProperties.numberOfLines = 0
        configuration.textProperties.font = MargenTheme.TabContent.font(.body)
        configuration.secondaryTextProperties.font = MargenTheme.TabContent.font(.footnote)
        configuration.secondaryTextProperties.color = MargenTheme.TabContent.secondaryText
        configuration.textToSecondaryTextVerticalPadding = 5

        let isCurrent = segment == .index && sections[indexPath.row].index == currentIndex
        configuration.imageProperties.tintColor = MargenTheme.TabContent.accentText
        configuration.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        switch segment {
        case .index:
            let section = sections[indexPath.row]
            configuration.text = section.title
            configuration.secondaryText = isCurrent ? "Sección actual" : nil
            configuration.image = isCurrent ? UIImage(systemName: "bookmark.fill") : nil
        case .bookmarks:
            let row = bookmarkRows[indexPath.row]
            configuration.text = row.title
            configuration.textProperties.font = MargenTheme.TabContent.font(.body, weight: .semibold)
            configuration.secondaryText = row.detail
            configuration.secondaryTextProperties.font = MargenTheme.serif(.footnote)
            configuration.image = UIImage(systemName: "bookmark.fill")
        case .annotations:
            let row = annotationRows[indexPath.row]
            configuration.text = row.title
            configuration.textProperties.font = MargenTheme.TabContent.font(.body, weight: .semibold)
            configuration.secondaryText = row.detail
            configuration.secondaryTextProperties.font = MargenTheme.serif(.footnote)
            configuration.image = UIImage(systemName: row.annotation.noteText != nil ? "note.text" : "highlighter")
        }
        cell.contentConfiguration = configuration
        cell.accessoryType = isCurrent ? .none : .disclosureIndicator
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = isCurrent ? MargenTheme.Interface.selection : MargenTheme.TabContent.surface
        background.cornerRadius = 15
        background.backgroundInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        cell.backgroundConfiguration = background
        cell.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        cell.accessibilityHint = segment == .annotations ? "Abre el pasaje de esta nota" : nil
        return cell
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard segment == .annotations else { return nil }
        let delete = UIContextualAction(style: .destructive, title: "Eliminar") { [weak self] _, _, completion in
            guard let self else { return completion(true) }
            self.onDeleteAnnotation?(self.annotationRows[indexPath.row])
            completion(true)
        }
        let configuration = UISwipeActionsConfiguration(actions: [delete])
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch segment {
        case .index:
            onSelect?(sections[indexPath.row])
        case .bookmarks:
            onSelectBookmark?(bookmarkRows[indexPath.row])
        case .annotations:
            onSelectAnnotation?(annotationRows[indexPath.row])
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if isViewLoaded, previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            renderSelector()
            table.reloadData()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }
}

// MARK: - Search within this book

/// Search over the imported paragraphs of the current document only. Results
/// return to the same paragraph, and the match range is passed along so the
/// reader lands on the exact passage.
final class BookSearchViewController: UIViewController, UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate {
    struct SearchResult: Identifiable {
        let id = UUID()
        let paragraphID: UUID
        let sectionIndex: Int64
        let sectionTitle: String
        let snippet: String
        let matchRange: NSRange
        let snippetMatch: NSRange
    }

    let documentID: UUID
    private let context: NSManagedObjectContext
    var onJump: ((UUID, NSRange) -> Void)?

    private let searchBar = UISearchBar()
    private let table = UITableView(frame: .zero, style: .plain)
    private var results: [SearchResult] = []

    static let maxResults = 80

    init(documentID: UUID, context: NSManagedObjectContext, initialQuery: String? = nil) {
        self.documentID = documentID
        self.context = context
        super.init(nibName: nil, bundle: nil)
        title = "Buscar en el libro"
        self.initialQuery = initialQuery
    }

    private var initialQuery: String?

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.TabContent.canvas
        MargenTheme.Interface.styleNavigation(navigationItem)

        searchBar.delegate = self
        searchBar.placeholder = "Palabra o frase"
        searchBar.searchBarStyle = .minimal
        searchBar.tintColor = MargenTheme.TabContent.accentText
        searchBar.searchTextField.font = MargenTheme.TabContent.font(.callout)
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.searchTextField.backgroundColor = MargenTheme.TabContent.raisedSurface
        searchBar.searchTextField.accessibilityLabel = "Buscar en el libro"
        searchBar.translatesAutoresizingMaskIntoConstraints = false

        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 60
        table.keyboardDismissMode = .onDrag
        table.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchBar)
        view.addSubview(table)
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            table.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),

        ])

        if let initialQuery, !initialQuery.isEmpty {
            searchBar.text = initialQuery
            search(for: initialQuery)
        } else {
            search(for: "")
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        search(for: searchBar.text ?? "")
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            search(for: "")
        }
    }

    /// Searches the stored paragraphs of this document only, so results can
    /// never leave the source book.
    func search(for query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            table.backgroundView = MargenTheme.Interface.emptyState(
                title: "Busca en el libro", detail: "Escribe una palabra o frase para buscar.", symbol: "magnifyingglass"
            )
            table.reloadData()
            return
        }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document.id == %@ AND kindRaw != %@ AND text CONTAINS[cd] %@",
            documentID as CVarArg,
            ParagraphKind.image.rawValue,
            trimmed
        )
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true)]
        request.fetchLimit = Self.maxResults
        let matches = (try? context.fetch(request)) ?? []

        results = matches.compactMap { paragraph in
            let text = paragraph.text
            let found = (text as NSString).range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive])
            guard found.location != NSNotFound, found.length > 0 else { return nil }
            let title = paragraph.sectionTitle ?? "Sección \(paragraph.sectionIndex + 1)"
            let snippet = Self.snippet(text: text, range: found)
            return SearchResult(
                paragraphID: paragraph.id,
                sectionIndex: paragraph.sectionIndex,
                sectionTitle: title,
                snippet: snippet.text,
                matchRange: found,
                snippetMatch: snippet.match
            )
        }
        table.backgroundView = results.isEmpty
            ? MargenTheme.Interface.emptyState(
                title: "Sin resultados", detail: "Prueba otra palabra o frase en este libro.", symbol: "text.magnifyingglass"
            )
            : nil
        table.reloadData()
    }

    private static func snippet(text: String, range: NSRange) -> (text: String, match: NSRange) {
        let nsText = text as NSString
        let contextCharacters = 60
        let start = max(0, range.location - contextCharacters)
        let end = min(nsText.length, range.location + range.length + contextCharacters)
        var snippet = nsText.substring(with: NSRange(location: start, length: end - start))
            .replacingOccurrences(of: "\n", with: " ")
        if start > 0 { snippet = "…" + snippet }
        if end < nsText.length { snippet += "…" }
        return (snippet, NSRange(location: range.location - start + (start > 0 ? 1 : 0), length: range.length))
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        results.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "SearchCell")
        let result = results[indexPath.row]
        var configuration = UIListContentConfiguration.subtitleCell()
        let showSection = indexPath.row == 0 || results[indexPath.row - 1].sectionIndex != result.sectionIndex
        let snippet = NSMutableAttributedString(string: result.snippet, attributes: [
            .font: MargenTheme.TabContent.font(.subheadline),
            .foregroundColor: MargenTheme.TabContent.text,
        ])
        if NSMaxRange(result.snippetMatch) <= snippet.length {
            snippet.addAttributes([
                .font: MargenTheme.TabContent.font(.subheadline, weight: .bold),
                .backgroundColor: MargenTheme.Interface.selection,
            ], range: result.snippetMatch)
        }
        if showSection {
            configuration.text = result.sectionTitle
            configuration.secondaryAttributedText = snippet
        } else {
            configuration.attributedText = snippet
        }
        cell.accessibilityLabel = result.sectionTitle + ". " + result.snippet
        configuration.textProperties.numberOfLines = 0
        configuration.secondaryTextProperties.numberOfLines = 0
        configuration.textToSecondaryTextVerticalPadding = 5
        configuration.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)
        configuration.secondaryTextProperties.color = .secondaryLabel
        configuration.textProperties.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        configuration.textProperties.color = MargenTheme.TabContent.accentText
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = MargenTheme.TabContent.surface
        background.cornerRadius = 15
        background.backgroundInsets = NSDirectionalEdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0)
        cell.backgroundConfiguration = background
        configuration.secondaryTextProperties.font = MargenTheme.TabContent.font(.footnote)
        cell.contentConfiguration = configuration
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let result = results[indexPath.row]
        onJump?(result.paragraphID, result.matchRange)
    }
}

// MARK: - Note editor

final class NoteEditorViewController: UIViewController {
    var onSave: ((String) -> Void)?

    private let textView = UITextView()
    private let initialText: String

    init(note: String) {
        initialText = note
        super.init(nibName: nil, bundle: nil)
        title = "Nota"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.TabContent.canvas
        MargenTheme.Interface.styleNavigation(navigationItem)
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Cancelar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Guardar", primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let text = self.textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            self.dismiss(animated: true) {
                self.onSave?(text)
            }
        })

        textView.font = MargenTheme.TabContent.font(.body)
        textView.text = initialText
        textView.adjustsFontForContentSizeCategory = true
        textView.tintColor = MargenTheme.TabContent.accentText
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        MargenTheme.Interface.card(textView)
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            textView.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        textView.becomeFirstResponder()
    }
}

// MARK: - Whole-book audio sheet

/// Consent, progress, pause, retry, and deletion for a book's prepared
/// Deepgram audio. The disclosure states plainly, before any opt-in, that the
/// document text will be sent to Deepgram in chunks to generate the audio.
final class BookAudioSheetViewController: UIViewController {
    private let documentID: UUID
    private let context: NSManagedObjectContext
    private let client: ReaderAPI
    private let preparation: BookAudioPreparation
    private var cancellables: Set<AnyCancellable> = []

    private let titleLabel = UILabel()
    private let stateLabel = UILabel()
    private let disclosure = UIStackView()
    private let statusLabel = UILabel()
    private let disclosureLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let progressLabel = UILabel()
    private let errorLabel = UILabel()
    private let prepareButton = UIButton(type: .system)
    private let continueButton = UIButton(type: .system)
    private let pauseButton = UIButton(type: .system)
    private let retryButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(
        documentID: UUID,
        context: NSManagedObjectContext,
        client: ReaderAPI,
        preparation: BookAudioPreparation
    ) {
        self.documentID = documentID
        self.context = context
        self.client = client
        self.preparation = preparation
        super.init(nibName: nil, bundle: nil)
        title = "Audio del libro"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        let palette = MargenTheme.TabContent.self
        view.backgroundColor = palette.canvas
        MargenTheme.Interface.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        titleLabel.font = palette.font(.title2, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        palette.style(stateLabel, as: .footnote, weight: .bold)
        stateLabel.textColor = palette.peach
        stateLabel.accessibilityTraits = .header
        statusLabel.font = palette.font(.subheadline)
        statusLabel.textColor = MargenTheme.Interface.playerSecondary
        statusLabel.numberOfLines = 0
        statusLabel.adjustsFontForContentSizeCategory = true

        disclosureLabel.font = palette.font(.footnote)
        disclosureLabel.textColor = palette.text
        disclosureLabel.numberOfLines = 0
        disclosureLabel.adjustsFontForContentSizeCategory = true

        progressLabel.font = palette.font(.footnote)
        progressLabel.textColor = MargenTheme.Interface.playerSecondary
        progressView.progressTintColor = palette.orange
        progressView.trackTintColor = MargenTheme.Interface.playerSecondary.withAlphaComponent(0.25)
        spinner.color = palette.orange
        progressLabel.numberOfLines = 0
        progressLabel.adjustsFontForContentSizeCategory = true

        errorLabel.font = palette.font(.footnote)
        errorLabel.textColor = MargenTheme.Interface.destructiveText
        errorLabel.numberOfLines = 0
        errorLabel.adjustsFontForContentSizeCategory = true

        func styled(_ button: UIButton, title: String, symbol: String, prominent: Bool = false) {
            button.configuration = MargenTheme.Interface.action(
                title, symbol: symbol, fill: prominent ? palette.orange : palette.raisedSurface,
                foreground: prominent ? palette.ink : palette.text
            )
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).withFallbackPriority().isActive = true
        }
        styled(prepareButton, title: "Preparar audio del libro", symbol: "arrow.down.circle", prominent: true)
        styled(continueButton, title: "Continuar preparación", symbol: "arrow.right", prominent: true)
        styled(pauseButton, title: "Pausar", symbol: "pause")
        styled(retryButton, title: "Reintentar fragmentos fallidos", symbol: "arrow.clockwise")
        styled(deleteButton, title: "Eliminar audio preparado", symbol: "trash")
        deleteButton.configuration?.baseForegroundColor = MargenTheme.Interface.destructiveText

        let artwork = UIImageView(image: UIImage(named: "ListeningBook"))
        artwork.contentMode = .scaleAspectFit
        artwork.accessibilityElementsHidden = true
        artwork.heightAnchor.constraint(equalToConstant: 118).isActive = true
        let summary = UIStackView(arrangedSubviews: [artwork, stateLabel, titleLabel, statusLabel, progressView, progressLabel, spinner])
        summary.axis = .vertical
        summary.spacing = 7
        summary.setCustomSpacing(14, after: artwork)
        summary.isLayoutMarginsRelativeArrangement = true
        summary.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 19, bottom: 20, trailing: 19)
        MargenTheme.Interface.card(summary, fill: MargenTheme.Interface.player, radius: palette.radius)

        let disclosureTitle = UILabel()
        palette.style(disclosureTitle, as: .subheadline, weight: .bold)
        disclosureTitle.text = "Antes de preparar el audio"
        disclosureTitle.accessibilityTraits = .header
        disclosure.axis = .vertical
        disclosure.spacing = 6
        disclosure.isLayoutMarginsRelativeArrangement = true
        disclosure.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 13, leading: 14, bottom: 13, trailing: 14)
        disclosure.addArrangedSubview(disclosureTitle)
        disclosure.addArrangedSubview(disclosureLabel)
        MargenTheme.Interface.card(disclosure)

        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView(arrangedSubviews: [
            summary, disclosure, errorLabel, prepareButton, continueButton, pauseButton, retryButton, deleteButton,
        ])
        stack.axis = .vertical
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 600),
            preferredWidth,
        ])

        preparation.$progress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)

        prepareButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.preparation.beginPreparation(documentID: self.documentID, context: self.context, client: self.client)
            self.render()
        }, for: .primaryActionTriggered)
        continueButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            // Resumes a consented book from its persisted manifest: pending
            // chunks continue where preparation stopped, without asking for
            // the opt-in again.
            self.preparation.resumePreparation(documentID: self.documentID, context: self.context, client: self.client)
            self.render()
        }, for: .primaryActionTriggered)
        pauseButton.addAction(UIAction { [weak self] _ in
            self?.preparation.pause(documentID: self?.documentID)
            self?.render()
        }, for: .primaryActionTriggered)
        retryButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.preparation.retryFailed(documentID: self.documentID, context: self.context, client: self.client)
        }, for: .primaryActionTriggered)
        deleteButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.preparation.deletePreparedAudio(documentID: self.documentID, context: self.context)
            self.render()
        }, for: .primaryActionTriggered)

        render()
    }

    private func render() {
        guard let document = try? context.fetch(documentRequest()).first else {
            dismiss(animated: true)
            return
        }
        titleLabel.text = document.title

        let counts = preparation.counts(documentID: documentID, context: context)
        let optedIn = document.audioOptInAt != nil

        spinner.isHidden = !(preparation.isRunning && preparation.progress?.documentID == documentID)
        if spinner.isHidden == false { spinner.startAnimating() }

        if let counts {
            disclosure.isHidden = true
            prepareButton.isHidden = true
            progressView.isHidden = counts.total == 0 || counts.ready + counts.failed == 0
            if counts.total > 0 {
                progressView.setProgress(
                    Float(Double(counts.ready + counts.failed) / Double(max(1, counts.total))),
                    animated: !UIAccessibility.isReduceMotionEnabled
                )
                progressLabel.text = "\(counts.ready) de \(counts.total) fragmentos listos"
                    + (counts.failed > 0 ? " · \(counts.failed) con error" : "")
                    + (counts.pending > 0 ? " · \(counts.pending) pendientes" : "")
                progressLabel.isHidden = false
            } else {
                progressLabel.isHidden = true
            }
            // Continue is the entry point whenever stopped preparation still
            // has pending chunks: after an explicit pause and after a
            // relaunch restored a pending manifest.
            let continueOffered = BookAudioPreparation.offersContinue(counts)
            continueButton.isHidden = !continueOffered
            stateLabel.text = if counts.isRunning {
                "Preparación del libro"
            } else if continueOffered {
                "Preparación pausada"
            } else if counts.total > 0 && counts.ready == counts.total {
                "Disponible en este iPhone"
            } else {
                "Preparación incompleta"
            }
            statusLabel.text = if counts.isRunning {
                "Preparando el audio. Puedes seguir leyendo mientras termina."
            } else if continueOffered {
                "Preparación pausada. Puedes continuar cuando quieras."
            } else if counts.total > 0 && counts.ready == counts.total {
                "Audio del libro preparado y guardado en este iPhone."
            } else if counts.failed > 0 {
                "Algunos fragmentos quedaron sin audio. Puedes reintentarlos."
            } else {
                "No hay fragmentos pendientes."
            }
            pauseButton.isHidden = !counts.isRunning
            retryButton.isHidden = counts.failed == 0 || counts.isRunning
            deleteButton.isHidden = false
            errorLabel.text = counts.lastError
            errorLabel.isHidden = counts.lastError == nil
        } else {
            progressView.isHidden = true
            progressLabel.isHidden = true
            continueButton.isHidden = true
            pauseButton.isHidden = true
            retryButton.isHidden = true
            deleteButton.isHidden = true
            errorLabel.isHidden = true
            disclosure.isHidden = false
            disclosureLabel.text = "Si preparas el audio, el texto de este documento se enviará a Deepgram "
                + "por fragmentos, uno a la vez, para generar el audio en la nube. "
                + "Puedes pausar o cancelar cuando quieras, y el audio queda guardado en este iPhone."
            stateLabel.text = "Audio del libro sin preparar"
            statusLabel.text = optedIn
                ? "Elegiste preparar el audio de este libro. Empieza cuando quieras."
                : "Este libro no tiene audio preparado. Puedes escuchar fragmentos con Escuchar."
            prepareButton.isHidden = false
            let runningForOther = preparation.isRunning && preparation.progress?.documentID != nil
                && preparation.progress?.documentID != documentID
            prepareButton.isEnabled = !runningForOther
        }
    }

    private func documentRequest() -> NSFetchRequest<ReadingDocument> {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
        request.fetchLimit = 1
        return request
    }
}

// MARK: - Import options

/// The choice the reader makes before an import runs: preparing whole-book
/// audio is opt-in and off by default, with a plain statement that the text
/// will be sent to Deepgram.
final class ImportOptionsViewController: UIViewController {
    var onConfirm: ((_ wantsBookAudio: Bool) -> Void)?
    /// Runs when the sheet closes without confirming, so the import
    /// coordinator can release its manual-presentation hold.
    var onCancel: (() -> Void)?
    private var didConfirm = false

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.title3, weight: .semibold)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private let baseLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.subheadline)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.text = "El archivo se copiará a este iPhone. El texto se queda en el dispositivo salvo lo que apruebes a continuación."
        return label
    }()

    private let audioToggle = UISwitch()
    private let audioTitleLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.subheadline, weight: .semibold)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.text = "Preparar audio de todo el libro"
        return label
    }()

    private let audioDetailLabel: UILabel = {
        let label = UILabel()
        label.font = MargenTheme.sans(.footnote)
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.text = "Desactivado de forma predeterminada. Si lo activas, el texto del documento se enviará a Deepgram, "
            + "por fragmentos, para generar el audio. La importación y la lectura funcionan igual sin esta opción."
        return label
    }()

    private let importButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)

    init(fileName: String) {
        super.init(nibName: nil, bundle: nil)
        title = "Importar"
        titleLabel.text = fileName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !didConfirm else { return }
        onCancel?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        audioToggle.isOn = false
        audioToggle.accessibilityLabel = "Preparar audio de todo el libro"

        importButton.configuration = .borderedProminent()
        importButton.configuration?.title = "Importar"
        importButton.translatesAutoresizingMaskIntoConstraints = false
        importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancelButton.configuration = .bordered()
        cancelButton.configuration?.title = "Cancelar"
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let toggleRow = UIStackView(arrangedSubviews: [audioTitleLabel, audioToggle])
        toggleRow.axis = .horizontal
        toggleRow.alignment = .center
        toggleRow.spacing = MargenTheme.Spacing.m

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, baseLabel, toggleRow, audioDetailLabel, importButton, cancelButton,
        ])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = MargenTheme.Spacing.m
        stack.setCustomSpacing(MargenTheme.Spacing.l, after: audioDetailLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        importButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let wantsAudio = self.audioToggle.isOn
            self.didConfirm = true
            self.dismiss(animated: true) {
                self.onConfirm?(wantsAudio)
            }
        }, for: .primaryActionTriggered)
        cancelButton.addAction(UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        }, for: .primaryActionTriggered)
    }
}
