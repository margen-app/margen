import Combine
import CoreData
import UIKit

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
    @IBOutlet private var coverHost: UIImageView!
    @IBOutlet private var listeningHost: UIImageView!
    @IBOutlet private var summary: UIStackView!
    @IBOutlet private var identity: UIStackView!
    @IBOutlet private var book: UIStackView!
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var stateLabel: UILabel!
    @IBOutlet private var disclosure: UIStackView!
    @IBOutlet private var statusLabel: UILabel!
    @IBOutlet private var disclosureTitle: UILabel!
    @IBOutlet private var disclosureLabel: UILabel!
    @IBOutlet private var divider: UIView!
    @IBOutlet private var progressView: UIProgressView!
    @IBOutlet private var progressLabel: UILabel!
    @IBOutlet private var errorLabel: UILabel!
    @IBOutlet private var prepareButton: UIButton!
    @IBOutlet private var continueButton: UIButton!
    @IBOutlet private var pauseButton: UIButton!
    @IBOutlet private var retryButton: UIButton!
    @IBOutlet private var deleteButton: UIButton!
    @IBOutlet private var spinner: UIActivityIndicatorView!

    static func instantiate(
        documentID: UUID,
        context: NSManagedObjectContext,
        client: ReaderAPI,
        preparation: BookAudioPreparation
    ) -> BookAudioSheetViewController {
        UIStoryboard(name: "Lector", bundle: nil).instantiateViewController(identifier: "BookAudioSheetViewController") { coder in
            BookAudioSheetViewController(coder: coder, documentID: documentID, context: context, client: client, preparation: preparation)
        }
    }

    private init?(coder: NSCoder, documentID: UUID, context: NSManagedObjectContext, client: ReaderAPI, preparation: BookAudioPreparation) {
        self.documentID = documentID
        self.context = context
        self.client = client
        self.preparation = preparation
        super.init(coder: coder)
        title = "Audio del libro"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        let palette = MargenTheme.TabContent.self
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)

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
            button.setTitle(nil, for: .normal)
            button.backgroundColor = .clear
            button.configuration = Style.action(
                title, symbol: symbol, fill: prominent ? Style.marker : Style.inset,
                foreground: prominent ? Style.ink : Style.text
            )
        }
        styled(prepareButton, title: "Preparar audio del libro", symbol: "arrow.down.circle", prominent: true)
        styled(continueButton, title: "Continuar preparación", symbol: "arrow.right", prominent: true)
        styled(pauseButton, title: "Pausar", symbol: "pause")
        styled(retryButton, title: "Reintentar fragmentos fallidos", symbol: "arrow.clockwise")
        styled(deleteButton, title: "Eliminar audio preparado", symbol: "trash")
        deleteButton.configuration?.baseForegroundColor = Style.destructiveText

        coverHost.image = nil
        listeningHost.image = nil
        installSheetContent(cover, in: coverHost)
        installSheetContent(listeningArt, in: listeningHost)
        let identityStack: UIStackView = identity
        let fullTitleWidth = book.widthAnchor.constraint(equalTo: identityStack.widthAnchor)
        let arrangeIdentity = { (category: UIContentSizeCategory) in
            let stacked = category.isAccessibilityCategory
            identityStack.axis = stacked ? .vertical : .horizontal
            identityStack.alignment = stacked ? .leading : .center
            fullTitleWidth.isActive = stacked
        }
        arrangeIdentity(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (sheet: BookAudioSheetViewController, _) in
            arrangeIdentity(sheet.traitCollection.preferredContentSizeCategory)
        }
        summary.setCustomSpacing(13, after: identity)
        summary.isLayoutMarginsRelativeArrangement = true
        summary.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 19, bottom: 20, trailing: 19)
        MargenTheme.Interface.card(summary, fill: Style.transport, radius: 14)
        disclosureTitle.font = palette.font(.subheadline, weight: .bold)
        disclosureTitle.textColor = Style.olive
        disclosureTitle.accessibilityTraits = .header
        disclosure.isLayoutMarginsRelativeArrangement = true
        disclosure.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 0, bottom: 4, trailing: 0)
        divider.backgroundColor = Style.rule
        divider.isAccessibilityElement = false

        preparation.$progress
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)

        render()
    }

    @IBAction private func closeAudio() { dismiss(animated: true) }

    @IBAction private func prepareAudio() {
        preparation.beginPreparation(documentID: documentID, context: context, client: client)
        render()
    }

    @IBAction private func continueAudio() {
        preparation.resumePreparation(documentID: documentID, context: context, client: client)
        render()
    }

    @IBAction private func pauseAudio() {
        preparation.pause(documentID: documentID)
        render()
    }

    @IBAction private func retryAudio() {
        preparation.retryFailed(documentID: documentID, context: context, client: client)
    }

    @IBAction private func deleteAudio() {
        preparation.deletePreparedAudio(documentID: documentID, context: context)
        render()
    }

    private func installSheetContent(_ content: UIView, in host: UIView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            content.topAnchor.constraint(equalTo: host.topAnchor),
            content.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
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
