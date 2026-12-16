import CoreData
import UIKit

final class ReaderNoteDetailViewController: UIViewController {
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onJump: (() -> Void)?
    private let quote: String
    private var noteText: String
    @IBOutlet private var note: UILabel!
    @IBOutlet private var quoteHeading: UILabel!
    @IBOutlet private var quoteLabel: UILabel!
    @IBOutlet private var quoteRule: UIView!
    @IBOutlet private var quotation: UIStackView!
    @IBOutlet private var stack: UIStackView!
    @IBOutlet private var jump: UIButton!
    @IBOutlet private var delete: UIButton!
    @IBOutlet private var editButton: UIBarButtonItem!
    private let canLocateQuote: Bool

    init(note text: String, quote: String, canLocateQuote: Bool) {
        self.quote = quote
        self.canLocateQuote = canLocateQuote
        self.noteText = text
        super.init(nibName: "ReaderNoteDetailView", bundle: nil)
        title = "Nota"
    }

    init?(coder: NSCoder, note text: String, quote: String, canLocateQuote: Bool) {
        self.quote = quote
        self.canLocateQuote = canLocateQuote
        self.noteText = text
        super.init(coder: coder)
        title = "Nota"
    }

    static func fromStoryboard(note: String, quote: String, canLocateQuote: Bool) -> ReaderNoteDetailViewController {
        UIStoryboard(name: "Notas", bundle: nil)
            .instantiateViewController(identifier: "ReaderNoteDetailViewController") { coder in
                ReaderNoteDetailViewController(coder: coder, note: note, quote: quote, canLocateQuote: canLocateQuote)
            }
    }


    // Dependencies must be supplied by the typed creator above.
    required init?(coder: NSCoder) { return nil }

    func setNote(_ text: String) {
        noteText = text
        if isViewLoaded { note.text = text }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = editButton

        quoteHeading.font = MargenTheme.TabContent.font(.subheadline, weight: .semibold)
        quoteHeading.textColor = MargenTheme.Companion.text
        quoteHeading.accessibilityTraits = .header

        quoteLabel.text = quote
        quoteLabel.font = MargenTheme.serif(.body)
        quoteLabel.textColor = MargenTheme.Companion.text
        quoteRule.backgroundColor = MargenTheme.Companion.marginal

        note.text = noteText
        note.font = MargenTheme.TabContent.font(.title3)
        note.textColor = MargenTheme.Companion.text
        note.accessibilityIdentifier = "reader.note.detail"

        jump.applyVillaSheetConfiguration(MargenTheme.Companion.primary("Ver en el texto", symbol: "arrow.turn.down.right"))
        jump.isEnabled = canLocateQuote

        var deleteConfiguration = MargenTheme.Companion.link("Eliminar nota", symbol: "trash")
        deleteConfiguration.baseForegroundColor = MargenTheme.Companion.destructiveText
        delete.applyVillaSheetConfiguration(deleteConfiguration)

        stack.setCustomSpacing(24, after: note)
        stack.setCustomSpacing(20, after: quotation)
    }

    @IBAction private func editRequested() { onEdit?() }
    @IBAction private func jumpRequested() {
        guard canLocateQuote else { return }
        onJump?()
    }

    @IBAction private func confirmDeletion() {
        let alert = UIAlertController(title: "¿Eliminar la nota?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        alert.addAction(UIAlertAction(title: "Eliminar", style: .destructive) { [weak self] _ in self?.onDelete?() })
        present(alert, animated: true)
    }
}
