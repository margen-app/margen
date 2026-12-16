import CoreData
import PDFKit
import UIKit

private typealias PageToolStyle = MargenTheme.Companion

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
