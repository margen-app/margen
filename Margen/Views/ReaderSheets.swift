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
    private let highlightButton = UIButton(type: .system)
    private let noteButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let utilityButton = UIButton(type: .system)
    private let understandButton = UIButton(type: .system)
    private let listenButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private var actions: SelectionActions?

    override init(frame: CGRect) {
        super.init(frame: frame)

        func styled(_ button: UIButton, title: String, symbol: String, hint: String? = nil) {
            var configuration = MargenTheme.Interface.action(
                title, symbol: symbol,
                fill: title == "Entender" ? MargenTheme.Companion.selection : MargenTheme.Companion.inset, foreground: MargenTheme.Companion.text
            )
            configuration.imagePlacement = .leading
            configuration.imagePadding = 5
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

        let editRow = UIStackView(arrangedSubviews: [highlightButton, removeButton, noteButton])
        let toolsRow = UIStackView(arrangedSubviews: [understandButton, utilityButton])
        for row in [editRow, toolsRow] {
            row.distribution = .fillEqually
            row.spacing = 4
        }
        let playbackRow = UIStackView(arrangedSubviews: [listenButton, closeButton])
        playbackRow.distribution = .fillEqually
        playbackRow.spacing = 4
        let stack = UIStackView(arrangedSubviews: [editRow, playbackRow, toolsRow])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12)

        accessibilityIdentifier = "reader.textSelection.actions"
        addSubview(stack)
        MargenTheme.Interface.card(self, fill: MargenTheme.Companion.surface, radius: 20)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        highlightButton.addAction(UIAction { [weak self] _ in self?.actions?.onHighlight() }, for: .primaryActionTriggered)
        noteButton.addAction(UIAction { [weak self] _ in self?.actions?.onNote() }, for: .primaryActionTriggered)
        removeButton.addAction(UIAction { [weak self] _ in self?.actions?.onRemoveHighlight() }, for: .primaryActionTriggered)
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

// MARK: - Search within this book

/// Search over the imported paragraphs of the current document only. Results
/// return to the same paragraph, and the match range is passed along so the
/// reader lands on the exact passage.

// MARK: - Note editor


/// Keeps the saved note and its quote at hand without moving the reader.

// MARK: - Folio narration

/// Presentation of the reader's existing playback session. Returning dismisses
/// this screen without selecting a block or changing the saved position.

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

    private typealias Style = MargenTheme.Companion
    private let cover = CompanionDocumentArtworkView()
    private let listeningArt = MargiView(context: .listening)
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
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        titleLabel.font = palette.font(.title2, weight: .bold)
        titleLabel.textColor = Style.transportText
        titleLabel.accessibilityTraits = .header
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        palette.style(stateLabel, as: .footnote, weight: .bold)
        stateLabel.textColor = Style.marker
        statusLabel.font = palette.font(.subheadline)
        statusLabel.textColor = Style.transportDetail
        statusLabel.numberOfLines = 0
        statusLabel.adjustsFontForContentSizeCategory = true

        disclosureLabel.font = palette.font(.footnote)
        disclosureLabel.textColor = Style.text
        disclosureLabel.numberOfLines = 0
        disclosureLabel.adjustsFontForContentSizeCategory = true

        progressLabel.font = palette.font(.footnote)
        progressLabel.textColor = Style.transportDetail
        progressView.progressTintColor = Style.marker
        progressView.trackTintColor = Style.transportDetail.withAlphaComponent(0.25)
        spinner.color = Style.marker
        progressLabel.numberOfLines = 0
        progressLabel.adjustsFontForContentSizeCategory = true

        errorLabel.font = palette.font(.footnote)
        errorLabel.textColor = Style.destructiveText
        errorLabel.numberOfLines = 0
        errorLabel.adjustsFontForContentSizeCategory = true

        func styled(_ button: UIButton, title: String, symbol: String, prominent: Bool = false) {
            button.configuration = Style.action(
                title, symbol: symbol, fill: prominent ? Style.marker : Style.inset,
                foreground: prominent ? Style.ink : Style.text
            )
            button.translatesAutoresizingMaskIntoConstraints = false
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).withFallbackPriority().isActive = true
        }
        styled(prepareButton, title: "Preparar audio del libro", symbol: "arrow.down.circle", prominent: true)
        styled(continueButton, title: "Continuar preparación", symbol: "arrow.right", prominent: true)
        styled(pauseButton, title: "Pausar", symbol: "pause")
        styled(retryButton, title: "Reintentar fragmentos fallidos", symbol: "arrow.clockwise")
        styled(deleteButton, title: "Eliminar audio preparado", symbol: "trash")
        deleteButton.configuration?.baseForegroundColor = Style.destructiveText

        cover.widthAnchor.constraint(equalToConstant: 73).isActive = true
        cover.heightAnchor.constraint(equalToConstant: 98).isActive = true
        let book = UIStackView(arrangedSubviews: [titleLabel, stateLabel])
        book.axis = .vertical
        book.spacing = 5
        let identity = UIStackView(arrangedSubviews: [cover, book])
        identity.spacing = 14
        let fullTitleWidth = book.widthAnchor.constraint(equalTo: identity.widthAnchor)
        let arrangeIdentity = { (category: UIContentSizeCategory) in
            let stacked = category.isAccessibilityCategory
            identity.axis = stacked ? .vertical : .horizontal
            identity.alignment = stacked ? .leading : .center
            fullTitleWidth.isActive = stacked
        }
        arrangeIdentity(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (sheet: BookAudioSheetViewController, _) in
            arrangeIdentity(sheet.traitCollection.preferredContentSizeCategory)
        }
        listeningArt.widthAnchor.constraint(equalToConstant: 56).withFallbackPriority().isActive = true
        listeningArt.heightAnchor.constraint(equalToConstant: 56).withFallbackPriority().isActive = true
        let status = UIStackView(arrangedSubviews: [statusLabel, listeningArt])
        status.alignment = .center
        status.spacing = 10
        let summary = UIStackView(arrangedSubviews: [identity, status, progressView, progressLabel, spinner])
        summary.axis = .vertical
        summary.spacing = 7
        summary.setCustomSpacing(13, after: identity)
        summary.isLayoutMarginsRelativeArrangement = true
        summary.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 19, bottom: 20, trailing: 19)
        MargenTheme.Interface.card(summary, fill: Style.transport, radius: 14)

        let disclosureTitle = UILabel()
        palette.style(disclosureTitle, as: .subheadline, weight: .bold)
        disclosureTitle.text = "Antes de preparar el audio"
        disclosureTitle.accessibilityTraits = .header
        disclosure.axis = .vertical
        disclosure.spacing = 6
        disclosure.isLayoutMarginsRelativeArrangement = true
        disclosure.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 0, bottom: 4, trailing: 0)
        disclosure.addArrangedSubview(Style.divider())
        disclosure.addArrangedSubview(disclosureTitle)
        disclosure.addArrangedSubview(disclosureLabel)
        disclosureTitle.textColor = Style.olive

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
        cover.configure(document)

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
            stateLabel.textColor = counts.total > 0 && counts.ready == counts.total
                ? Style.transportText : Style.marker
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
            stateLabel.textColor = Style.marker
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
    private typealias Style = MargenTheme.Companion
    var onConfirm: ((_ wantsBookAudio: Bool) -> Void)?
    /// Runs when the sheet closes without confirming, so the import
    /// coordinator can release its manual-presentation hold.
    var onCancel: (() -> Void)?
    private var didConfirm = false

    private let titleLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .title2, weight: .bold)
        label.textColor = Style.text
        label.accessibilityTraits = .header
        return label
    }()

    private let baseLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .subheadline)
        label.textColor = Style.muted
        label.text = "El archivo se copiará a este iPhone. El texto se queda en el dispositivo salvo lo que apruebes a continuación."
        return label
    }()

    private let audioToggle = UISwitch()
    private let audioTitleLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .subheadline, weight: .semibold)
        label.textColor = Style.text
        label.isAccessibilityElement = false
        label.text = "Preparar audio de todo el libro"
        return label
    }()

    private let audioDetailLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .footnote)
        label.textColor = Style.muted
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
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        audioToggle.isOn = false
        audioToggle.accessibilityLabel = "Preparar audio de todo el libro"
        audioToggle.onTintColor = Style.olive
        audioToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        audioToggle.setContentHuggingPriority(.required, for: .horizontal)

        importButton.configuration = Style.primary("Importar", symbol: "arrow.down.doc")
        importButton.translatesAutoresizingMaskIntoConstraints = false
        importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancelButton.configuration = Style.link("Cancelar")
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let toggleRow = UIStackView(arrangedSubviews: [audioTitleLabel, audioToggle])
        toggleRow.axis = .horizontal
        toggleRow.alignment = .center
        toggleRow.spacing = MargenTheme.Spacing.m

        let stackedAudioTitle = audioTitleLabel.widthAnchor.constraint(equalTo: toggleRow.widthAnchor)
        let layoutToggle = { (category: UIContentSizeCategory) in
            let stacked = category.isAccessibilityCategory
            toggleRow.axis = stacked ? .vertical : .horizontal
            toggleRow.alignment = stacked ? .leading : .center
            stackedAudioTitle.isActive = stacked
        }
        layoutToggle(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ImportOptionsViewController, _) in
            layoutToggle(controller.traitCollection.preferredContentSizeCategory)
        }

        let file = UIStackView(arrangedSubviews: [titleLabel, baseLabel])
        file.axis = .vertical
        file.spacing = 6
        let artwork = MargiView(context: .importing)
        artwork.heightAnchor.constraint(equalToConstant: 70).isActive = true
        artwork.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let introduction = UIStackView(arrangedSubviews: [file, artwork])
        introduction.alignment = .center
        introduction.spacing = 12

        let stack = UIStackView(arrangedSubviews: [
            introduction, Style.divider(), toggleRow, audioDetailLabel, importButton, cancelButton,
        ])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = MargenTheme.Spacing.m
        stack.setCustomSpacing(MargenTheme.Spacing.l, after: audioDetailLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)

        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        preferredWidth.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 600),
            preferredWidth,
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
