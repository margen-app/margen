import CoreData
import UIKit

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

    @IBOutlet private var closeButton: UIBarButtonItem!
    @IBOutlet private var searchBar: UISearchBar!
    @IBOutlet private var table: UITableView!
    @IBOutlet private var emptyState: ReaderListEmptyStateView!
    @IBOutlet private var tablePreviewBottom: NSLayoutConstraint!
    private var results: [SearchResult] = []

    static let maxResults = 80

    init(documentID: UUID, context: NSManagedObjectContext, initialQuery: String? = nil) {
        self.documentID = documentID
        self.context = context
        super.init(nibName: "BookSearchView", bundle: nil)
        title = "Buscar en el libro"
        self.initialQuery = initialQuery
    }

    init?(coder: NSCoder, documentID: UUID, context: NSManagedObjectContext, initialQuery: String? = nil) {
        self.documentID = documentID
        self.context = context
        super.init(coder: coder)
        title = "Buscar en el libro"
        self.initialQuery = initialQuery
    }

    static func fromStoryboard(documentID: UUID, context: NSManagedObjectContext, initialQuery: String? = nil) -> BookSearchViewController {
        UIStoryboard(name: "Busqueda", bundle: nil)
            .instantiateViewController(identifier: "BookSearchViewController") { coder in
                BookSearchViewController(coder: coder, documentID: documentID, context: context, initialQuery: initialQuery)
            }
    }


    private var initialQuery: String?

    // Dependencies must be supplied by the typed creator above.
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = closeButton
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)

        searchBar.tintColor = MargenTheme.Companion.marginal
        searchBar.searchTextField.font = MargenTheme.TabContent.font(.callout)
        searchBar.searchTextField.adjustsFontForContentSizeCategory = true
        searchBar.searchTextField.backgroundColor = MargenTheme.Companion.inset
        searchBar.searchTextField.accessibilityLabel = "Buscar en el libro"

        table.separatorColor = MargenTheme.Companion.rule
        table.separatorInset = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        table.tableFooterView = UIView(frame: .zero)
        table.register(UINib(nibName: "ReaderTextCell", bundle: nil), forCellReuseIdentifier: "ReaderTextCell")
        emptyState.removeFromSuperview()
        emptyState.translatesAutoresizingMaskIntoConstraints = true
        tablePreviewBottom.isActive = false
        table.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor).isActive = true

        if let initialQuery, !initialQuery.isEmpty {
            searchBar.text = initialQuery
            search(for: initialQuery)
        } else {
            search(for: "")
        }
    }

    @IBAction private func closeSearch() { dismiss(animated: true) }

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
            emptyState.update(
                title: "Busca en el libro", detail: "Escribe una palabra o frase para buscar.", symbol: "magnifyingglass"
            )
            table.backgroundView = emptyState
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
        if results.isEmpty {
            emptyState.update(
                title: "Sin resultados", detail: "Prueba otra palabra o frase en este libro.", symbol: "text.magnifyingglass"
            )
            table.backgroundView = emptyState
        } else {
            table.backgroundView = nil
        }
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
        let cell = tableView.dequeueReusableCell(withIdentifier: "ReaderTextCell", for: indexPath)
        // Search results had no disclosure accessory in the original UIKit view.
        cell.accessoryType = .none
        cell.backgroundColor = .clear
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
