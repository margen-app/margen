import Combine
import CoreData
import UIKit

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
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)

        searchBar.delegate = self
        searchBar.placeholder = "Palabra o frase"
        searchBar.searchBarStyle = .minimal
        searchBar.tintColor = MargenTheme.Companion.marginal
        searchBar.searchTextField.font = MargenTheme.TabContent.font(.callout)
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.searchTextField.backgroundColor = MargenTheme.Companion.inset
        searchBar.searchTextField.accessibilityLabel = "Buscar en el libro"
        searchBar.translatesAutoresizingMaskIntoConstraints = false

        table.backgroundColor = .clear
        table.separatorStyle = .singleLine
        table.separatorColor = MargenTheme.Companion.rule
        table.separatorInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        table.tableFooterView = UIView(frame: .zero)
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
            table.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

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
            .font: MargenTheme.serif(.subheadline),
            .foregroundColor: MargenTheme.Companion.text,
        ])
        if NSMaxRange(result.snippetMatch) <= snippet.length {
            snippet.addAttributes([
                .font: MargenTheme.serif(.subheadline, weight: .semibold),
                .backgroundColor: MargenTheme.Companion.selection,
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
        configuration.secondaryTextProperties.color = MargenTheme.Companion.muted
        configuration.textProperties.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        configuration.textProperties.color = MargenTheme.Companion.marginal
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = .clear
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
