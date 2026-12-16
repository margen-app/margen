import Combine
import CoreData
import UIKit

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
        view.backgroundColor = MargenTheme.Companion.canvas
        MargenTheme.Companion.styleNavigation(navigationItem)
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
        textView.textColor = MargenTheme.Companion.text
        textView.tintColor = MargenTheme.Companion.marginal
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 14, right: 12)
        MargenTheme.Interface.card(textView, fill: MargenTheme.Companion.surface)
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
