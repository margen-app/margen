import CoreData
import UIKit

final class NoteEditorViewController: UIViewController {
    var onSave: ((String) -> Void)?

    @IBOutlet private var textView: UITextView!
    @IBOutlet private var textPreviewBottom: NSLayoutConstraint!
    @IBOutlet private var saveButton: UIBarButtonItem!
    @IBOutlet private var cancelButton: UIBarButtonItem!
    private let initialText: String

    init(note: String) {
        initialText = note
        super.init(nibName: "NoteEditorView", bundle: nil)
        title = "Nota"
    }

    init?(coder: NSCoder, note: String) {
        initialText = note
        super.init(coder: coder)
        title = "Nota"
    }

    static func fromStoryboard(note: String) -> NoteEditorViewController {
        UIStoryboard(name: "Notas", bundle: nil)
            .instantiateViewController(identifier: "NoteEditorViewController") { coder in
                NoteEditorViewController(coder: coder, note: note)
            }
    }


    // Dependencies must be supplied by the typed creator above.
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
        navigationItem.leftBarButtonItem = cancelButton
        navigationItem.rightBarButtonItem = saveButton

        textView.font = MargenTheme.TabContent.font(.body)
        textView.text = initialText
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = MargenTheme.Companion.text
        textView.tintColor = MargenTheme.Companion.marginal
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        MargenTheme.Interface.card(textView, fill: MargenTheme.Companion.surface)
        textPreviewBottom.isActive = false
        textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -12).isActive = true
    }

    @IBAction private func cancelEditing() {
        dismiss(animated: true)
    }

    private var didSave = false

    @IBAction private func saveNote() {
        guard !didSave else { return }
        let text = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        didSave = true
        saveButton.isEnabled = false
        dismiss(animated: true) { self.onSave?(text) }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        textView.becomeFirstResponder()
    }
}
