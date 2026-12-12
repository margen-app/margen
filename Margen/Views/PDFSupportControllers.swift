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
        PageToolStyle.styleNavigation(navigationItem)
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
        view.backgroundColor = PageToolStyle.canvas
        workingProgress.progressTintColor = PageToolStyle.olive
        workingProgress.trackTintColor = PageToolStyle.inset
        workingLabel.textColor = PageToolStyle.text
        MargenTheme.TabContent.style(workingLabel, as: .subheadline, weight: .semibold)
        MargenTheme.TabContent.style(failedLabel, as: .subheadline)
        failedLabel.textColor = PageToolStyle.destructiveText

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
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
        stack.alignment = .fill
        stack.spacing = 14

        let illustration = UIImageView(image: UIImage(named: "ImportPapers"))
        illustration.contentMode = .scaleAspectFit
        illustration.accessibilityElementsHidden = true
        illustration.heightAnchor.constraint(equalToConstant: 66).isActive = true
        illustration.widthAnchor.constraint(equalToConstant: 116).isActive = true

        let heading = headline("Reconocimiento en el dispositivo", symbol: "text.viewfinder", horizontalPadding: 24)
        let list = pages.map { String($0 + 1) }.joined(separator: ", ")
        let pending = UILabel()
        MargenTheme.TabContent.style(pending, as: .footnote, weight: .semibold)
        pending.textAlignment = .center
        pending.textColor = PageToolStyle.muted
        pending.text = pages.count == 1 ? "Página pendiente: \(list)" : "Páginas pendientes: \(list)"
        let hero = UIStackView(arrangedSubviews: [heading, pending, illustration])
        hero.axis = .vertical
        hero.alignment = .center
        hero.spacing = 10
        hero.isLayoutMarginsRelativeArrangement = true
        hero.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 12, bottom: 16, trailing: 12)
        MargenTheme.Interface.card(hero, fill: PageToolStyle.journal)
        phaseWidthConstraints.append(pending.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor, constant: -24))
        stack.addArrangedSubview(hero)

        stack.addArrangedSubview(noteLabel(
            "El iPhone reconoce el texto sin conexión. Las imágenes se quedan en el dispositivo."
        ))
        let recognize = prominentButton("Reconocer texto") { [weak self] in self?.recognize() }
        recognize.configuration?.image = UIImage(systemName: "text.viewfinder")
        recognize.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
        stack.addArrangedSubview(recognize)
        stack.addArrangedSubview(warning("El reconocimiento puede contener errores. Revisa el resultado antes de guardar."))
        return stack
    }

    private func workingContent(done: Int, total: Int) -> UIView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12

        workingProgress.setProgress(
            total > 0 ? Float(done) / Float(max(total, 1)) : 0,
            animated: !UIAccessibility.isReduceMotionEnabled
        )
        workingLabel.text = total == 1 ? "Reconociendo la página…"
            : "Página \(min(done + 1, total)) de \(total)…"
        phaseWidthConstraints.append(workingProgress.widthAnchor.constraint(equalTo: contentStack.widthAnchor))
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
            title.font = MargenTheme.TabContent.font(.caption1, weight: .semibold)
            title.textColor = PageToolStyle.olive
            title.accessibilityTraits = .header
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
            stack.addArrangedSubview(noteLabel(silentPages.count == 1
                ? "Página sin texto reconocido: \(list)" : "Páginas sin texto reconocido: \(list)"))
        }

        stack.addArrangedSubview(warning("Revisa el texto antes de añadirlo al documento."))
        let actions = UIStackView()
        actions.axis = .vertical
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
        let row = UIStackView(arrangedSubviews: [icon("exclamationmark.circle", 14, PageToolStyle.destructiveText), failedLabel])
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

    private func warning(_ message: String) -> UIView {
        let label = UILabel()
        MargenTheme.TabContent.style(label, as: .footnote)
        label.text = message
        label.textColor = PageToolStyle.warningText
        let row = UIStackView(arrangedSubviews: [
            icon("exclamationmark.triangle", 14, PageToolStyle.warningText), label,
        ])
        row.alignment = .top
        row.spacing = 8
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 12)
        MargenTheme.Interface.card(row, fill: PageToolStyle.warningFill, radius: 14)
        phaseWidthConstraints.append(row.widthAnchor.constraint(equalTo: contentStack.widthAnchor))
        return row
    }

    private func headline(_ text: String, symbol: String, horizontalPadding: CGFloat = 0) -> UIView {
        let label = UILabel()
        label.text = text
        label.textColor = PageToolStyle.text
        label.accessibilityTraits = .header
        label.font = MargenTheme.TabContent.font(.headline, weight: .bold)
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        phaseWidthConstraints.append(label.widthAnchor.constraint(
            lessThanOrEqualTo: contentStack.widthAnchor, constant: -22 - horizontalPadding
        ))
        let row = UIStackView(arrangedSubviews: [icon(symbol, 14, PageToolStyle.marginal), label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        return row
    }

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
        button.configuration = MargenTheme.Interface.action(
            title, fill: PageToolStyle.marker, foreground: PageToolStyle.ink
        )
        phaseWidthConstraints.append(button.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor))
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }

    private func borderButton(_ title: String, destructive: Bool, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.configuration = MargenTheme.Interface.action(
            title, fill: PageToolStyle.inset,
            foreground: destructive ? PageToolStyle.destructiveText : PageToolStyle.text
        )
        phaseWidthConstraints.append(button.widthAnchor.constraint(lessThanOrEqualTo: contentStack.widthAnchor))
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
    private var lastViewport: CGSize = .zero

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
        view.backgroundColor = PageToolStyle.inset
        PageToolStyle.styleNavigation(navigationItem)
        let close = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        close.accessibilityLabel = "Cerrar vista previa"
        navigationItem.rightBarButtonItem = close

        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.accessibilityIdentifier = "pdf.preview.viewport"
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Página \(pageIndex + 1) del PDF"
        imageView.accessibilityIdentifier = "pdf.preview.page"
        scrollView.addSubview(imageView)

        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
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
                let crop = page.bounds(for: .cropBox).size
                let rotated = page.rotation % 180 != 0
                let width = rotated ? crop.height : crop.width
                let height = rotated ? crop.width : crop.height
                guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
                let scale = min(1_400 / width, 1_800 / height)
                let size = CGSize(width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
                return page.thumbnail(of: size, for: .cropBox)
            }()
            DispatchQueue.main.async {
                guard let self else { return }
                self.spinner.stopAnimating()
                self.spinner.isHidden = true
                if let rendered {
                    self.imageView.image = rendered
                    self.fitPageIfNeeded()
                } else {
                    self.presentUnavailable("La página no está disponible o el PDF está protegido.")
                }
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitPageIfNeeded()
    }

    private func fitPageIfNeeded() {
        let viewport = scrollView.bounds.size
        guard let image = imageView.image,
              image.size.width > 0, image.size.height > 0,
              viewport.width > 28, viewport.height > 28,
              viewport != lastViewport else { return }
        lastViewport = viewport
        let fit = min((viewport.width - 28) / image.size.width, (viewport.height - 28) / image.size.height)
        scrollView.setZoomScale(1, animated: false)
        let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        imageView.frame = CGRect(origin: .zero, size: size)
        scrollView.contentSize = size
        centerPage()
        scrollView.contentOffset = CGPoint(x: -scrollView.contentInset.left, y: -scrollView.contentInset.top)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerPage()
    }

    private func centerPage() {
        let viewport = scrollView.bounds.size
        let size = imageView.frame.size
        let horizontal = max(0, (viewport.width - size.width) / 2)
        let vertical = max(0, (viewport.height - size.height) / 2)
        scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    private func presentUnavailable(_ message: String) {
        let state = MargenTheme.Interface.emptyState(title: "Página no disponible", detail: message, symbol: "doc.questionmark")
        state.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(state)
        NSLayoutConstraint.activate([
            state.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            state.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            state.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            state.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        scrollView.isHidden = true
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}
