import Combine
import CoreData
import UIKit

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
    var onDeleteAnnotation: ((AnnotationRow) -> Bool)?

    private let bookmarkRows: [BookmarkRow]
    private var annotationRows: [AnnotationRow]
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

    func updateAnnotations(_ rows: [AnnotationRow]) {
        annotationRows = rows
        if isViewLoaded, segment == .annotations { table.reloadData() }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)

        selector.spacing = 4
        selector.translatesAutoresizingMaskIntoConstraints = false
        selector.accessibilityIdentifier = "reader.contents.segments"
        selector.isLayoutMarginsRelativeArrangement = true
        selector.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)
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
        table.separatorStyle = .singleLine
        table.separatorColor = MargenTheme.Companion.rule
        table.separatorInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        table.tableFooterView = UIView(frame: .zero)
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
                fill: selected ? MargenTheme.Companion.selection : .clear,
                foreground: MargenTheme.Companion.text
            )
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4)
            configuration.titleAlignment = .center
            configuration.cornerStyle = .fixed
            configuration.background.cornerRadius = 8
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
        configuration.textProperties.color = MargenTheme.Companion.text
        configuration.secondaryTextProperties.font = MargenTheme.TabContent.font(.footnote)
        configuration.secondaryTextProperties.color = MargenTheme.Companion.muted
        configuration.textToSecondaryTextVerticalPadding = 5

        let isCurrent = segment == .index && sections[indexPath.row].index == currentIndex
        configuration.imageProperties.tintColor = MargenTheme.Companion.marginal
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
        background.backgroundColor = isCurrent ? MargenTheme.Companion.selection : .clear
        background.cornerRadius = 7
        background.backgroundInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        cell.backgroundConfiguration = background
        cell.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        if segment == .annotations {
            cell.accessibilityHint = annotationRows[indexPath.row].annotation.noteText != nil
                ? "Abre el contenido de la nota" : "Abre el fragmento resaltado"
        } else {
            cell.accessibilityHint = nil
        }
        return cell
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard segment == .annotations, annotationRows.indices.contains(indexPath.row) else { return nil }
        let row = annotationRows[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Eliminar") { [weak self] _, _, completion in
            completion(self?.onDeleteAnnotation?(row) ?? false)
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
