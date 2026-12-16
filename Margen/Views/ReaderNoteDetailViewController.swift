import Combine
import CoreData
import UIKit

/// Keeps the saved note and its quote at hand without moving the reader.
final class ReaderNoteDetailViewController: UIViewController {
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onJump: (() -> Void)?
    private let quote: String
    private let note = UILabel()
    private let canLocateQuote: Bool

    init(note text: String, quote: String, canLocateQuote: Bool) {
        self.quote = quote
        self.canLocateQuote = canLocateQuote
        super.init(nibName: nil, bundle: nil)
        note.text = text
        title = "Nota"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func setNote(_ text: String) { note.text = text }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Editar", primaryAction: UIAction { [weak self] _ in
            self?.onEdit?()
        })

        let quoteHeading = UILabel()
        quoteHeading.text = "Fragmento guardado"
        quoteHeading.font = MargenTheme.TabContent.font(.subheadline, weight: .semibold)
        quoteHeading.textColor = MargenTheme.Companion.text
        quoteHeading.adjustsFontForContentSizeCategory = true
        quoteHeading.numberOfLines = 0
        quoteHeading.accessibilityTraits = .header

        let quoteLabel = UILabel()
        quoteLabel.text = quote
        quoteLabel.font = MargenTheme.serif(.body)
        quoteLabel.textColor = MargenTheme.Companion.text
        quoteLabel.adjustsFontForContentSizeCategory = true
        quoteLabel.numberOfLines = 0
        note.font = MargenTheme.TabContent.font(.title3)
        note.textColor = MargenTheme.Companion.text
        note.adjustsFontForContentSizeCategory = true
        note.numberOfLines = 0
        note.accessibilityIdentifier = "reader.note.detail"

        let jump = UIButton(type: .system)
        jump.configuration = MargenTheme.Companion.primary("Ver en el texto", symbol: "arrow.turn.down.right")
        jump.isEnabled = canLocateQuote
        jump.addAction(UIAction { [weak self] _ in self?.onJump?() }, for: .primaryActionTriggered)

        let delete = UIButton(type: .system)
        delete.configuration = MargenTheme.Companion.link("Eliminar nota", symbol: "trash")
        delete.configuration?.baseForegroundColor = MargenTheme.Companion.destructiveText
        delete.addAction(UIAction { [weak self] _ in self?.confirmDeletion() }, for: .primaryActionTriggered)

        let quoteBody = UIStackView(arrangedSubviews: [quoteHeading, quoteLabel])
        quoteBody.axis = .vertical
        quoteBody.spacing = 6
        let margin = UIView()
        margin.backgroundColor = MargenTheme.Companion.marginal
        margin.widthAnchor.constraint(equalToConstant: 2).isActive = true
        let quotation = UIStackView(arrangedSubviews: [margin, quoteBody])
        quotation.spacing = 12
        let stack = UIStackView(arrangedSubviews: [note, quotation, jump, delete])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(24, after: note)
        stack.setCustomSpacing(20, after: quotation)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            jump.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            delete.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    private func confirmDeletion() {
        let alert = UIAlertController(title: "¿Eliminar la nota?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        alert.addAction(UIAlertAction(title: "Eliminar", style: .destructive) { [weak self] _ in self?.onDelete?() })
        present(alert, animated: true)
    }
}
