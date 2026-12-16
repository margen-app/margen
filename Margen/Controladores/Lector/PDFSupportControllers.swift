import CoreData
import PDFKit
import UIKit

private typealias PageToolStyle = MargenTheme.Companion

/// Bounded, optional, on-device recognition for a small group of already
/// imported scanned PDF pages: preview, then keep or discard. No camera, no
/// server, and a cancel path at every stage.
final class ScannedPagesViewController: UIViewController {
    private enum Phase {
        case ready
        case working(done: Int, total: Int)
        case preview([Int: [String]])
        case saving
        case failed(String)
    }

    let documentID: UUID
    let pdfURL: URL
    let pages: [Int]
    let context: NSManagedObjectContext

    private var phase: Phase = .ready
    private var task: Task<Void, Never>?

    @IBOutlet private var contentStack: UIStackView!
    @IBOutlet private var readyView: UIView!
    @IBOutlet private var workingView: UIView!
    @IBOutlet private var previewView: UIStackView!
    @IBOutlet private var savingView: UIStackView!
    @IBOutlet private var failedView: UIStackView!
    @IBOutlet private var readyScene: MargiSectionScene!
    @IBOutlet private var workingScene: MargiSectionScene!
    @IBOutlet private var previewScene: MargiSectionScene!
    @IBOutlet private var failedScene: MargiSectionScene!
    @IBOutlet private var workingProgress: UIProgressView!
    @IBOutlet private var workingLabel: UILabel!
    @IBOutlet private var previewWarning: UIStackView!
    @IBOutlet private var previewActions: UIStackView!
    @IBOutlet private var savingSpinner: UIActivityIndicatorView!
    @IBOutlet private var savingLabel: UILabel!
    @IBOutlet private var readyNote: UILabel!
    @IBOutlet private var readyWarning: UIStackView!
    @IBOutlet private var readyWarningIcon: UIImageView!
    @IBOutlet private var readyWarningLabel: UILabel!
    @IBOutlet private var recognizeButton: UIButton!
    @IBOutlet private var cancelButton: UIButton!
    @IBOutlet private var saveButton: UIButton!
    @IBOutlet private var discardButton: UIButton!
    @IBOutlet private var retryButton: UIButton!
    @IBOutlet private var closeButton: UIButton!
    @IBOutlet private var failedIcon: UIImageView!
    @IBOutlet private var previewWarningIcon: UIImageView!
    @IBOutlet private var previewWarningLabel: UILabel!
    @IBOutlet private var failedLabel: UILabel!
    private var phaseWidthConstraints: [NSLayoutConstraint] = []

    static func instantiate(documentID: UUID, pdfURL: URL, pages: [Int], context: NSManagedObjectContext) -> ScannedPagesViewController {
        let storyboard = UIStoryboard(name: "Lector", bundle: .main)
        return storyboard.instantiateViewController(identifier: "ScannedPagesViewController") { coder in
            ScannedPagesViewController(coder: coder, documentID: documentID, pdfURL: pdfURL, pages: pages, context: context)
        }
    }

    private init?(coder: NSCoder, documentID: UUID, pdfURL: URL, pages: [Int], context: NSManagedObjectContext) {
        self.documentID = documentID
        self.pdfURL = pdfURL
        self.pages = pages
        self.context = context
        super.init(coder: coder)
        title = "Reconocer páginas"
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        task?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        PageToolStyle.styleNavigation(navigationItem)
        configureStoryboardLayout()
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed {
            task?.cancel()
        }
    }

    private func configureStoryboardLayout() {
        view.backgroundColor = PageToolStyle.canvas
        workingProgress.progressTintColor = PageToolStyle.olive
        workingProgress.trackTintColor = PageToolStyle.inset
        workingLabel.textColor = PageToolStyle.text
        MargenTheme.TabContent.style(workingLabel, as: .subheadline, weight: .semibold)
        MargenTheme.TabContent.style(failedLabel, as: .subheadline)
        failedLabel.textColor = PageToolStyle.destructiveText
        savingLabel.textColor = PageToolStyle.muted
        MargenTheme.TabContent.style(savingLabel, as: .footnote)
        styleIcon(failedIcon, symbol: "exclamationmark.circle", color: PageToolStyle.destructiveText)
        styleIcon(readyWarningIcon, symbol: "exclamationmark.triangle", color: PageToolStyle.warningText)
        MargenTheme.TabContent.style(readyNote, as: .footnote)
        readyNote.textColor = PageToolStyle.muted
        savingLabel.text = "Guardando el texto reconocido…"
        let warnings: [(UIStackView, UILabel)] = [(readyWarning, readyWarningLabel), (previewWarning, previewWarningLabel)]
        for (row, label) in warnings {
            MargenTheme.TabContent.style(label, as: .footnote)
            label.textColor = PageToolStyle.warningText
            row.isLayoutMarginsRelativeArrangement = true
            row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 12)
            MargenTheme.Interface.card(row, fill: PageToolStyle.warningFill, radius: 14)
        }
        styleIcon(previewWarningIcon, symbol: "exclamationmark.triangle", color: PageToolStyle.warningText)
        for (button, title, prominent, destructive, symbol) in [
            (recognizeButton, "Reconocer texto", true, false, "text.viewfinder"),
            (cancelButton, "Cancelar", false, false, nil),
            (saveButton, "Guardar texto", true, false, nil),
            (discardButton, "Descartar", false, true, nil),
            (retryButton, "Reintentar", false, false, nil),
            (closeButton, "Cerrar", false, false, nil),
        ] as [(UIButton, String, Bool, Bool, String?)] {
            styleButton(button, title: title, prominent: prominent, destructive: destructive, symbol: symbol)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
    }

    private func render() {
        NSLayoutConstraint.deactivate(phaseWidthConstraints)
        phaseWidthConstraints.removeAll()
        savingSpinner.stopAnimating()
        contentStack.arrangedSubviews.forEach { view in
            contentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let current: UIView
        switch phase {
        case .ready: current = readyStoryboardContent()
        case let .working(done, total): current = workingStoryboardContent(done: done, total: total)
        case let .preview(results): current = previewStoryboardContent(results)
        case .saving:
            savingSpinner.startAnimating()
            current = savingView
        case let .failed(message): current = failedStoryboardContent(message)
        }
        contentStack.addArrangedSubview(current)
        NSLayoutConstraint.activate(phaseWidthConstraints)
    }

    // MARK: - Phases

    private func readyStoryboardContent() -> UIView {
        let list = pages.map { String($0 + 1) }.joined(separator: ", ")
        let detail = pages.count == 1 ? "Página pendiente: \(list)" : "Páginas pendientes: \(list)"
        readyScene.update(title: "Reconocimiento en el dispositivo", detail: detail, context: .scanning, fill: PageToolStyle.inset)
        readyNote.text = "El iPhone reconoce el texto sin conexión. Las imágenes se quedan en el dispositivo."
        readyWarningLabel.text = "El reconocimiento puede contener errores. Revisa el resultado antes de guardar."
        phaseWidthConstraints += [readyScene.widthAnchor.constraint(equalTo: contentStack.widthAnchor), readyNote.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor), readyWarning.widthAnchor.constraint(equalTo: contentStack.widthAnchor), recognizeButton.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor)]
        return readyView
    }

    private func workingStoryboardContent(done: Int, total: Int) -> UIView {
        workingProgress.setProgress(total > 0 ? Float(done) / Float(max(total, 1)) : 0, animated: !UIAccessibility.isReduceMotionEnabled)
        workingScene.update(title: "Reconociendo el texto…", detail: nil, context: .scanning, fill: PageToolStyle.inset)
        workingLabel.text = total == 1 ? "Reconociendo la página…" : "Página \(min(done + 1, total)) de \(total)…"
        phaseWidthConstraints += [workingScene.widthAnchor.constraint(equalTo: contentStack.widthAnchor), workingProgress.widthAnchor.constraint(equalTo: contentStack.widthAnchor), workingLabel.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor), cancelButton.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor)]
        return workingView
    }

    private func previewStoryboardContent(_ results: [Int: [String]]) -> UIView {
        for view in previewView.arrangedSubviews where view !== previewScene && view !== previewWarning && view !== previewActions {
            previewView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        previewScene.update(title: "Texto reconocido", detail: "Vista previa", context: .reviewResult(hasMistakes: false), fill: PageToolStyle.successFill)
        previewWarningLabel.text = "Revisa el texto antes de añadirlo al documento."
        phaseWidthConstraints += [previewScene.widthAnchor.constraint(equalTo: previewView.widthAnchor), previewWarning.widthAnchor.constraint(equalTo: previewView.widthAnchor), contentsWidthLimit(for: saveButton), contentsWidthLimit(for: discardButton)]
        var insertion = previewView.arrangedSubviews.firstIndex(where: { $0 === previewWarning }) ?? previewView.arrangedSubviews.count
        for page in results.keys.sorted() {
            let column = UIStackView()
            column.axis = .vertical
            column.alignment = .leading
            column.spacing = 6
            let title = UILabel()
            title.text = "Página \(page + 1)"
            title.font = MargenTheme.TabContent.font(.caption1, weight: .semibold)
            title.textColor = PageToolStyle.olive
            title.accessibilityTraits = .header
            title.adjustsFontForContentSizeCategory = true
            column.addArrangedSubview(title)
            for paragraph in results[page] ?? [] { column.addArrangedSubview(serifLabel(paragraph)) }
            previewView.insertArrangedSubview(column, at: insertion)
            phaseWidthConstraints.append(column.widthAnchor.constraint(equalTo: previewView.widthAnchor))
            insertion += 1
        }
        let silentPages = pages.filter { (results[$0] ?? []).isEmpty }
        if !silentPages.isEmpty {
            let list = silentPages.map { String($0 + 1) }.joined(separator: ", ")
            let note = noteLabel(silentPages.count == 1 ? "Página sin texto reconocido: \(list)" : "Páginas sin texto reconocido: \(list)")
            previewView.insertArrangedSubview(note, at: insertion)
            phaseWidthConstraints.append(note.widthAnchor.constraint(lessThanOrEqualTo: previewView.widthAnchor))
        }
        return previewView
    }

    private func failedStoryboardContent(_ message: String) -> UIView {
        failedScene.update(title: "Revisa el reconocimiento", detail: nil, context: .reviewResult(hasMistakes: true), fill: PageToolStyle.warningFill)
        failedLabel.text = message
        phaseWidthConstraints += [failedScene.widthAnchor.constraint(equalTo: failedView.widthAnchor), failedLabel.widthAnchor.constraint(lessThanOrEqualTo: failedView.widthAnchor, constant: -22), contentsWidthLimit(for: retryButton), contentsWidthLimit(for: closeButton)]
        return failedView
    }

    private func contentsWidthLimit(for control: UIView) -> NSLayoutConstraint {
        control.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor)
    }

    // MARK: - Actions

    @IBAction private func closeOCR() {
        task?.cancel()
        dismiss(animated: true)
    }

    @IBAction private func cancelRecognition() {
        task?.cancel(); task = nil; phase = .ready; render()
    }

    @IBAction private func savePreview() {
        guard case let .preview(results) = phase else { return }
        save(results)
    }

    @IBAction private func discardPreview() { phase = .ready; render() }
    @IBAction private func closeFailure() { dismiss(animated: true) }
    @IBAction private func recognize() {
        task?.cancel()
        guard !pages.isEmpty else { return }
        phase = .working(done: 0, total: pages.count)
        render()
        task = Task { [weak self] in
            guard let self else { return }
            let progress: @Sendable (Int, Int) async -> Void = { done, total in
                await MainActor.run { [weak self] in
                    self?.phase = .working(done: done, total: total)
                    self?.render()
                }
            }
            do {
                let results = try await ScannedPageOCR.recognize(
                    pdfURL: self.pdfURL,
                    pages: self.pages,
                    progress: progress
                )
                try Task.checkCancellation()
                await MainActor.run {
                    if results.isEmpty {
                        self.phase = .failed("No se reconoció texto en estas páginas.")
                    } else {
                        self.phase = .preview(results)
                    }
                    self.render()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.phase = .ready
                    self.render()
                }
            } catch {
                await MainActor.run {
                    self.phase = .failed(error.localizedDescription)
                    self.render()
                }
            }
        }
    }

    private func save(_ results: [Int: [String]]) {
        task?.cancel()
        phase = .saving
        render()
        task = Task { [weak self] in
            guard let self else { return }
            let background = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            background.persistentStoreCoordinator = self.context.persistentStoreCoordinator
            background.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
            do {
                try await ScannedPageOCR.save(results, documentID: self.documentID, into: background)
                await MainActor.run {
                    self.dismiss(animated: true)
                }
            } catch {
                await MainActor.run {
                    self.phase = .failed(error.localizedDescription)
                    self.render()
                }
            }
        }
    }

    // MARK: - Builders

    private func noteLabel(_ text: String, style: UIFont.TextStyle = .footnote) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.TabContent.font(style)
        label.textColor = PageToolStyle.muted
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        // The outer stack aligns to the leading edge, so a long note needs an
        // explicit width cap to wrap instead of running off the screen.
        phaseWidthConstraints.append(label.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor))
        return label
    }

    private func serifLabel(_ text: String) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: MargenTheme.serif(.callout),
                .foregroundColor: UIColor.label,
            ]
        )
        view.translatesAutoresizingMaskIntoConstraints = false
        phaseWidthConstraints.append(view.widthAnchor.constraint(equalTo: contentStack.widthAnchor))
        return view
    }

    private func styleIcon(_ view: UIImageView, symbol: String, color: UIColor) {
        view.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14))
        view.tintColor = color
        view.contentMode = .center
        view.accessibilityElementsHidden = true
    }

    private func styleButton(_ button: UIButton, title: String, prominent: Bool = false, destructive: Bool = false, symbol: String? = nil) {
        button.setTitle(nil, for: .normal)
        button.backgroundColor = .clear
        button.configuration = MargenTheme.Interface.action(title, fill: prominent ? PageToolStyle.marker : PageToolStyle.inset, foreground: prominent ? PageToolStyle.ink : (destructive ? PageToolStyle.destructiveText : PageToolStyle.text))
        if let symbol { button.configuration?.image = UIImage(systemName: symbol) }
    }

}
