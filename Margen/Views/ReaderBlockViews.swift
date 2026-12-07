import UIKit

/// In-memory cache for exported document images so flipping between pages or
/// scrolling past a figure does not re-decode the file.
final class StoredImageCache: @unchecked Sendable {
    static let shared = StoredImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage?, forKey key: String) {
        guard let image else { return }
        cache.setObject(image, forKey: key as NSString)
    }
}

/// Shows one image paragraph: a figure exported from an EPUB at import time.
/// The file loads off the main thread, scales to fit the column, and opens a
/// full-screen preview on tap so figures stay readable in papers.
final class StoredImageView: UIView {
    private let relativePath: String
    private let imageView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        return view
    }()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let vectorLabel: UILabel = {
        let label = UILabel()
        label.text = "Figura vectorial del documento"
        label.font = MargenTheme.sans(.footnote)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private(set) var image: UIImage?
    private var isVector: Bool { relativePath.hasSuffix(".svg") }

    init(relativePath: String) {
        self.relativePath = relativePath
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        addSubview(spinner)
        addSubview(vectorLabel)

        layer.cornerRadius = MargenTheme.cardRadius
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.label.withAlphaComponent(0.08).cgColor
        clipsToBounds = true

        let tap = UITapGestureRecognizer(target: self, action: #selector(openPreview))
        addGestureRecognizer(tap)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: MargenTheme.Spacing.xs),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MargenTheme.Spacing.xs),

            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            spinner.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),

            vectorLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            vectorLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            vectorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: MargenTheme.Spacing.m),
            vectorLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])

        isAccessibilityElement = true
        accessibilityLabel = "Imagen del documento"
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    private func load() {
        if isVector {
            state(.vector)
            return
        }
        if let cached = StoredImageCache.shared.image(forKey: relativePath) {
            apply(cached)
            return
        }
        guard let url = DocumentStorage.imageURL(relativePath: relativePath) else {
            state(.vector)
            return
        }
        spinner.startAnimating()
        let path = url.path
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decoded = UIImage(contentsOfFile: path)
            DispatchQueue.main.async {
                StoredImageCache.shared.store(decoded, forKey: self?.relativePath ?? path)
                if let self {
                    if let decoded { self.apply(decoded) } else { self.state(.vector) }
                }
            }
        }
    }

    private enum DisplayState { case vector, image }
    private func state(_ display: DisplayState) {
        spinner.stopAnimating()
        imageView.isHidden = display == .vector
        vectorLabel.isHidden = display == .image
        if display == .vector {
            layer.borderWidth = 0
        }
    }

    private func apply(_ image: UIImage) {
        self.image = image
        state(.image)
        imageView.image = image
        isAccessibilityElement = true
    }

    @objc private func openPreview() {
        guard let image else { return }
        guard let responder = (superview?.window as? UIWindow)?.rootViewController ?? findViewController() else { return }
        let preview = ImagePreviewViewController(image: image)
        preview.modalPresentationStyle = .overFullScreen
        responder.present(preview, animated: true)
    }

    private func findViewController() -> UIViewController? {
        var responder: UIResponder? = next
        while let nextResponder = responder {
            if let viewController = nextResponder as? UIViewController {
                return viewController
            }
            responder = nextResponder.next
        }
        return nil
    }
}

/// Full-screen figure preview: tap to dismiss, pinch and zoom by dragging
/// with the standard scroll view interaction.
final class ImagePreviewViewController: UIViewController, UIScrollViewDelegate {
    private let image: UIImage
    private let scrollView = UIScrollView()
    private let imageView = UIImageView(image: nil)

    init(image: UIImage) {
        self.image = image
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.image = image
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissPreview))
        view.addGestureRecognizer(tap)

        isAccessibilityElement = true
        accessibilityLabel = "Imagen del documento"
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Cerrar") { [weak self] _ in
            self?.dismissPreview()
            return true
        }]

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerYAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func dismissPreview() -> Void {
        dismiss(animated: true)
    }
}

// MARK: - Block content

/// The exact text of one reading block, with the spoken-word highlight only
/// while that block is speaking. Selectable, like the previous SwiftUI text.
final class BlockTextView: UITextView {
    init() {
        super.init(frame: .zero, textContainer: nil)
        isEditable = false
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func render(text: String, kind: ParagraphKind, highlight: NSRange?) {
        attributedText = Self.attributed(text: text, kind: kind, highlight: highlight)
    }

    static func attributed(text: String, kind: ParagraphKind, highlight: NSRange?) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5

        var font = ReaderPageLayout.uiFont(for: kind)
        if kind == .quote, let descriptor = font.fontDescriptor.withSymbolicTraits(.traitItalic) {
            font = UIFont(descriptor: descriptor, size: font.pointSize)
        }

        let base: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: UIColor.label,
        ]
        let attributed = NSMutableAttributedString(string: text, attributes: base)
        if let highlight,
           Range(highlight, in: text) != nil,
           highlight.location + highlight.length <= text.utf16.count,
           highlight.length > 0 {
            attributed.addAttribute(
                .backgroundColor,
                value: MargenTheme.accent.withAlphaComponent(0.22),
                range: highlight
            )
        }
        return attributed
    }
}

/// One reading block: the text (or figure) plus, only when the reader tapped
/// the block, its **Escuchar** and **Entender** actions; plus the speaking
/// status while that block plays. Reading stays a quiet page of text.
final class ReaderBlockContentView: UIView {
    var block: ReadingBlock?
    var kind: ParagraphKind = .body

    private let contentStack = UIStackView()
    private let textView = BlockTextView()
    private var imageView: StoredImageView?
    private let actionsRow = UIStackView()
    private let listenButton = UIButton(type: .system)
    let understandButton = UIButton(type: .system)
    private let statusRow = UIStackView()
    private let statusIcon = UIImageView()
    private let statusLabel = UILabel()

    /// True while this block draws the speaking status or highlight.
    private(set) var isShowingSpeech = false

    private var onSelect: (() -> Void)?
    private var onListenDevice: (() -> Void)?
    private var onListenCloud: (() -> Void)?
    private var onUnderstand: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentStack.axis = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)

        contentStack.addArrangedSubview(textView)

        actionsRow.axis = .horizontal
        actionsRow.spacing = 10
        actionsRow.alignment = .center

        listenButton.menu = UIMenu(children: [
            UIAction(title: "Voz del iPhone", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
                self?.onListenDevice?()
            },
            UIAction(title: "Deepgram (nube)", image: UIImage(systemName: "waveform")) { [weak self] _ in
                self?.onListenCloud?()
            },
        ])
        listenButton.showsMenuAsPrimaryAction = true
        listenButton.setImage(UIImage(systemName: "speaker.wave.2"), for: .normal)
        listenButton.setTitle(" Escuchar", for: .normal)
        listenButton.tintColor = MargenTheme.accent
        listenButton.titleLabel?.font = MargenTheme.sans(.callout)
        listenButton.accessibilityLabel = "Escuchar este fragmento"
        listenButton.accessibilityHint = "Elige la voz del iPhone o Deepgram"
        listenButton.translatesAutoresizingMaskIntoConstraints = false
        listenButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        understandButton.setImage(UIImage(systemName: "text.bubble"), for: .normal)
        understandButton.setTitle(" Entender", for: .normal)
        understandButton.tintColor = MargenTheme.accent
        understandButton.titleLabel?.font = MargenTheme.sans(.callout)
        understandButton.accessibilityLabel = "Entender este fragmento"
        understandButton.translatesAutoresizingMaskIntoConstraints = false
        understandButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        actionsRow.addArrangedSubview(listenButton)
        actionsRow.addArrangedSubview(understandButton)

        statusRow.axis = .horizontal
        statusRow.spacing = 6
        statusRow.alignment = .center
        statusIcon.tintColor = .secondaryLabel
        statusIcon.contentMode = .center
        statusLabel.font = MargenTheme.sans(.caption1)
        statusLabel.textColor = .secondaryLabel
        statusLabel.adjustsFontForContentSizeCategory = true
        statusRow.addArrangedSubview(statusIcon)
        statusRow.addArrangedSubview(statusLabel)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.cancelsTouchesInView = true
        addGestureRecognizer(tap)

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            textView.widthAnchor.constraint(equalTo: contentStack.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    /// Rebuilds the block's visible state. Called on window changes,
    /// selection, and speech progress.
    func configure(
        block: ReadingBlock,
        kind: ParagraphKind,
        isSelected: Bool,
        isSpeaking: Bool,
        wordRange: NSRange?,
        speechState: (label: String, symbol: String)?,
        showsInlineActions: Bool = true,
        onSelect: @escaping () -> Void,
        onListenDevice: @escaping () -> Void,
        onListenCloud: @escaping () -> Void,
        onUnderstand: @escaping () -> Void
    ) {
        self.block = block
        self.kind = kind
        self.onSelect = onSelect
        self.onListenDevice = onListenDevice
        self.onListenCloud = onListenCloud
        self.onUnderstand = onUnderstand

        if kind == .image {
            if imageView?.superview == nil {
                let view = StoredImageView(relativePath: block.text)
                imageView = view
                contentStack.insertArrangedSubview(view, at: 0)
            }
            textView.isHidden = true
            layer.cornerRadius = 0
            backgroundColor = nil
            actionsRow.isHidden = true
            statusRow.isHidden = true
            return
        }

        imageView?.removeFromSuperview()
        imageView = nil
        textView.isHidden = false
        textView.render(text: block.text, kind: kind, highlight: isSpeaking ? wordRange : nil)
        if kind == .heading {
            textView.accessibilityTraits = .header
        }

        actionsRow.isHidden = !isSelected || !showsInlineActions
        statusRow.isHidden = !isSpeaking
        isShowingSpeech = isSpeaking
        if let speechState {
            statusIcon.image = UIImage(systemName: speechState.symbol)
            statusLabel.text = speechState.label
            statusRow.isAccessibilityElement = true
            statusRow.accessibilityLabel = speechState.label
        }

        backgroundColor = isSpeaking
            ? MargenTheme.accent.withAlphaComponent(0.14)
            : (isSelected ? UIColor.label.withAlphaComponent(0.05) : nil)
        layer.cornerRadius = (isSelected || isSpeaking) ? MargenTheme.cardRadius : 0
        layer.cornerCurve = .continuous
    }

    func updateSpeech(wordRange: NSRange?, speechState: (label: String, symbol: String)?) {
        guard let block, kind != .image else { return }
        let speaking = speechState != nil
        isShowingSpeech = speaking
        textView.render(text: block.text, kind: kind, highlight: speaking ? wordRange : nil)
        statusRow.isHidden = !speaking
        if let speechState {
            statusIcon.image = UIImage(systemName: speechState.symbol)
            statusLabel.text = speechState.label
        }
        if speaking, backgroundColor == nil || backgroundColor == .clear {
            backgroundColor = MargenTheme.accent.withAlphaComponent(0.14)
            layer.cornerRadius = MargenTheme.cardRadius
        } else if !speaking {
            backgroundColor = nil
            layer.cornerRadius = 0
        }
    }

    @objc private func tapped() {
        guard kind != .image else { return }
        onSelect?()
    }
}
