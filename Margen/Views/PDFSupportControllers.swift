import CoreData
import PDFKit
import UIKit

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

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let readyView = UIView()
    private let workingView = UIView()
    private let previewView = UIView()
    private let savingView = UIView()
    private let failedView = UIView()
    private let workingProgress = UIProgressView(progressViewStyle: .default)
    private let workingLabel = UILabel()
    private let previewStack = UIStackView()
    private let failedLabel = UILabel()
    private var phaseWidthConstraints: [NSLayoutConstraint] = []

    init(documentID: UUID, pdfURL: URL, pages: [Int], context: NSManagedObjectContext) {
        self.documentID = documentID
        self.pdfURL = pdfURL
        self.pages = pages
        self.context = context
        super.init(nibName: nil, bundle: nil)
        title = "Reconocer páginas"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    deinit {
        task?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            self.task?.cancel()
            self.dismiss(animated: true)
        })
        buildLayout()
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed {
            task?.cancel()
        }
    }

    private func buildLayout() {
        view.backgroundColor = .systemBackground

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 16
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        // A page of recognized text is often taller than the phone, so the
        // preview must scroll to keep "Guardar texto" reachable. The guide
        // width is pinned to the frame to avoid sideways scrolling.
        let preferredWidth = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor,
            constant: -44
        )
        preferredWidth.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 22),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -22),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 620),
            preferredWidth,
        ])
    }

    private func render() {
        NSLayoutConstraint.deactivate(phaseWidthConstraints)
        phaseWidthConstraints.removeAll()
        contentStack.arrangedSubviews.forEach {
            contentStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        switch phase {
        case .ready:
            contentStack.addArrangedSubview(readyContent())
        case let .working(done, total):
            contentStack.addArrangedSubview(workingContent(done: done, total: total))
        case let .preview(results):
            contentStack.addArrangedSubview(previewContent(results))
        case .saving:
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            let label = noteLabel("Guardando el texto reconocido…")
            let row = UIStackView(arrangedSubviews: [spinner, label])
            row.axis = .horizontal
            row.spacing = 8
            contentStack.addArrangedSubview(row)
        case let .failed(message):
            contentStack.addArrangedSubview(failedContent(message))
        }

        // Phase content must share an ancestor with contentStack before activating widths.
        NSLayoutConstraint.activate(phaseWidthConstraints)
    }

    // MARK: - Phases

    private func readyContent() -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 14

        stack.addArrangedSubview(headline("Reconocimiento en el dispositivo", symbol: "text.viewfinder"))
        let list = pages.map { String($0 + 1) }.joined(separator: ", ")
        stack.addArrangedSubview(noteLabel(
            "Se procesarán \(pages.count) página(s): \(list). El OCR usa Vision sin conexión y no envía imágenes a un servidor. Puedes cancelar o detenerte después de este grupo."
        ))
        stack.addArrangedSubview(prominentButton("Reconocer texto") { [weak self] in self?.recognize() })
        stack.addArrangedSubview(noteLabel("El texto reconocido puede tener errores. Revísalo antes de guardarlo.", style: .caption1))
        return stack
    }

    private func workingContent(done: Int, total: Int) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        workingProgress.setProgress(
            total > 0 ? Float(done) / Float(max(total, 1)) : 0,
            animated: true
        )
        workingLabel.text = "Página \(min(done + 1, total)) de \(total)…"
        stack.addArrangedSubview(workingProgress)
        stack.addArrangedSubview(workingLabel)
        stack.addArrangedSubview(borderButton("Cancelar", destructive: true) { [weak self] in
            guard let self else { return }
            self.task?.cancel()
            self.task = nil
            self.phase = .ready
            self.render()
        })
        return stack
    }

    private func previewContent(_ results: [Int: [String]]) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 16

        stack.addArrangedSubview(headline("Texto reconocido", symbol: "checkmark.circle"))
        for page in results.keys.sorted() {
            let column = UIStackView()
            column.axis = .vertical
            column.alignment = .leading
            column.spacing = 6

            let title = UILabel()
            title.text = "Página \(page + 1)"
            title.font = MargenTheme.sans(.caption1, weight: .semibold)
            title.textColor = .secondaryLabel
            title.adjustsFontForContentSizeCategory = true
            column.addArrangedSubview(title)

            for paragraph in results[page] ?? [] {
                column.addArrangedSubview(serifLabel(paragraph))
            }
            stack.addArrangedSubview(column)
        }

        let silentPages = pages.filter { (results[$0] ?? []).isEmpty }
        if !silentPages.isEmpty {
            let list = silentPages.map { String($0 + 1) }.joined(separator: ", ")
            stack.addArrangedSubview(noteLabel("Páginas sin texto reconocido: \(list)"))
        }

        let actions = UIStackView()
        actions.axis = .horizontal
        actions.spacing = MargenTheme.Spacing.l
        actions.addArrangedSubview(prominentButton("Guardar texto") { [weak self] in
            self?.save(results)
        })
        actions.addArrangedSubview(borderButton("Descartar", destructive: true) { [weak self] in
            self?.phase = .ready
            self?.render()
        })
        stack.addArrangedSubview(actions)
        return stack
    }

    private func failedContent(_ message: String) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        failedLabel.text = message
        let row = UIStackView(arrangedSubviews: [icon("exclamationmark.circle", 14, .systemRed), failedLabel])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 6
        stack.addArrangedSubview(row)
        phaseWidthConstraints.append(failedLabel.widthAnchor.constraint(
            lessThanOrEqualTo: contentStack.widthAnchor, constant: -22
        ))
        stack.addArrangedSubview(borderButton("Reintentar", destructive: false) { [weak self] in self?.recognize() })
        stack.addArrangedSubview(borderButton("Cerrar", destructive: false) { [weak self] in
            self?.dismiss(animated: true)
        })
        return stack
    }

    // MARK: - Actions

    private func recognize() {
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

    private func headline(_ text: String, symbol: String) -> UIView {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.sans(.headline)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        phaseWidthConstraints.append(label.widthAnchor.constraint(
            lessThanOrEqualTo: contentStack.widthAnchor, constant: -22
        ))
        let row = UIStackView(arrangedSubviews: [icon(symbol, 14, .label), label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        return row
    }

    private func noteLabel(_ text: String, style: UIFont.TextStyle = .footnote) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = MargenTheme.sans(style)
        label.textColor = .secondaryLabel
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

    private func icon(_ symbol: String, _ size: CGFloat, _ color: UIColor) -> UIImageView {
        let view = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: size)
        ))
        view.tintColor = color
        view.contentMode = .center
        view.accessibilityElementsHidden = true
        return view
    }

    private func prominentButton(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = .borderedProminent()
        button.configuration?.title = title
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }

    private func borderButton(_ title: String, destructive: Bool, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = .bordered()
        button.configuration?.title = title
        if destructive {
            button.configuration?.baseForegroundColor = .systemRed
        }
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }
}

/// One rendered PDF page in a zoomable, pannable preview sheet.
final class PDFPageImageViewController: UIViewController, UIScrollViewDelegate {
    let url: URL
    let pageIndex: Int

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var image: UIImage?

    init(url: URL, pageIndex: Int) {
        self.url = url
        self.pageIndex = pageIndex
        super.init(nibName: nil, bundle: nil)
        title = "Página \(pageIndex + 1)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let close = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        close.accessibilityLabel = "Cerrar vista previa"
        navigationItem.rightBarButtonItem = close

        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Página \(pageIndex + 1) del PDF"
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerYAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        load()
    }

    private func load() {
        let source = url
        let index = pageIndex
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rendered: UIImage? = {
                guard let pdf = PDFDocument(url: source),
                      !pdf.isLocked,
                      let page = pdf.page(at: index)
                else { return nil }
                return page.thumbnail(of: CGSize(width: 1_400, height: 1_800), for: .cropBox)
            }()
            DispatchQueue.main.async {
                guard let self else { return }
                self.spinner.stopAnimating()
                self.spinner.isHidden = true
                if let rendered {
                    self.image = rendered
                    self.imageView.image = rendered
                } else {
                    self.presentUnavailable("La página no está disponible o el PDF está protegido.")
                }
            }
        }
    }

    private func presentUnavailable(_ message: String) {
        let icon = UIImageView(image: UIImage(systemName: "doc.questionmark"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .center
        let label = UILabel()
        label.text = message
        label.font = MargenTheme.sans(.subheadline)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.heightAnchor.constraint(equalToConstant: 44),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: MargenTheme.Spacing.xl),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -MargenTheme.Spacing.xl),
        ])
        scrollView.isHidden = true
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}
