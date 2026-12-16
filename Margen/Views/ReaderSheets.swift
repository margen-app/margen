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
    let onListenDevice: () -> Void
    let onListenCloud: () -> Void
    let onDismiss: () -> Void
}

final class SelectionActionsBar: UIView {
    @IBOutlet private var highlightButton: UIButton!
    @IBOutlet private var noteButton: UIButton!
    @IBOutlet private var removeButton: UIButton!
    @IBOutlet private var utilityButton: UIButton!
    @IBOutlet private var understandButton: UIButton!
    @IBOutlet private var listenButton: UIButton!
    @IBOutlet private var closeButton: UIButton!
    private var actions: SelectionActions?

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadInterface()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadInterface()
    }

    private func loadInterface() {
        let nib = UINib(nibName: "SelectionActionsBar", bundle: Bundle(for: SelectionActionsBar.self))
        guard let content = nib.instantiate(withOwner: self, options: nil).first as? UIView else {
            preconditionFailure("Missing SelectionActionsBar content")
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        func styled(_ button: UIButton, title: String, symbol: String, hint: String? = nil) {
            var configuration = MargenTheme.Interface.action(
                title, symbol: symbol,
                fill: title == "Entender" ? MargenTheme.Companion.selection : MargenTheme.Companion.inset, foreground: MargenTheme.Companion.text
            )
            configuration.imagePlacement = .leading
            configuration.imagePadding = 5
            configuration.titleAlignment = .center
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
            button.setTitle(nil, for: .normal)
            button.configuration = configuration
            button.accessibilityLabel = hint ?? title
        }

        styled(highlightButton, title: "Resaltar", symbol: "highlighter")
        styled(noteButton, title: "Nota", symbol: "note.text")
        styled(removeButton, title: "Quitar", symbol: "highlighter.slash", hint: "Quitar resaltado")
        styled(utilityButton, title: "Más", symbol: "ellipsis", hint: "Más acciones para la selección")
        utilityButton.showsMenuAsPrimaryAction = true
        utilityButton.menu = UIMenu(children: [
            UIAction(title: "Buscar en el libro", image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in self?.actions?.onSearch() },
            UIAction(title: "Copiar", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.actions?.onCopy() },
            UIAction(title: "Compartir", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.actions?.onShare() },
        ])
        styled(understandButton, title: "Entender", symbol: "text.bubble")
        styled(listenButton, title: "Escuchar", symbol: "headphones")
        styled(closeButton, title: "Cerrar", symbol: "xmark", hint: "Cerrar acciones de la selección")
        closeButton.addAction(UIAction { [weak self] _ in self?.actions?.onDismiss() }, for: .primaryActionTriggered)
        listenButton.showsMenuAsPrimaryAction = true
        listenButton.menu = UIMenu(children: [
            UIAction(title: "Voz del iPhone", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
                self?.actions?.onListenDevice()
            },
            UIAction(title: "Deepgram (nube)", image: UIImage(systemName: "waveform")) { [weak self] _ in
                self?.actions?.onListenCloud()
            },
        ])

        accessibilityIdentifier = "reader.textSelection.actions"
        MargenTheme.Interface.card(self, fill: MargenTheme.Companion.surface, radius: 20)

        highlightButton.addAction(UIAction { [weak self] _ in self?.actions?.onHighlight() }, for: .primaryActionTriggered)
        noteButton.addAction(UIAction { [weak self] _ in self?.actions?.onNote() }, for: .primaryActionTriggered)
        removeButton.addAction(UIAction { [weak self] _ in self?.actions?.onRemoveHighlight() }, for: .primaryActionTriggered)
        understandButton.addAction(UIAction { [weak self] _ in self?.actions?.onUnderstand() }, for: .primaryActionTriggered)
    }

    func configure(_ actions: SelectionActions) {
        self.actions = actions
        removeButton.isHidden = !actions.alreadyHighlighted
        highlightButton.isHidden = actions.alreadyHighlighted
        noteButton.isHidden = false
    }
}
