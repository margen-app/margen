import ImageIO
import UIKit

/// In-memory cache for exported document images so flipping between pages or
/// scrolling past a figure does not re-decode the file.
final class StoredImageCache: @unchecked Sendable {
    static let shared = StoredImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 32
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage?, forKey key: String) {
        guard let image, let pixels = image.cgImage else { return }
        let (cost, overflow) = pixels.bytesPerRow.multipliedReportingOverflow(by: pixels.height)
        guard !overflow, cost <= cache.totalCostLimit else { return }
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}

/// Shows one image paragraph: a figure exported from an EPUB at import time.
/// The file loads off the main thread, scales to fit the column, and opens a
/// full-screen preview on tap so figures stay readable in papers.
final class StoredImageView: UIView {
    let relativePath: String
    private let imageView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        label.isHidden = true
        label.accessibilityIdentifier = "reader.figure.status"
        return label
    }()

    private(set) var image: UIImage?
    private var aspectConstraint: NSLayoutConstraint?
    private var isVector: Bool { relativePath.hasSuffix(".svg") }

    init(relativePath: String) {
        self.relativePath = relativePath
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        addSubview(spinner)
        addSubview(vectorLabel)
        spinner.hidesWhenStopped = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        vectorLabel.translatesAutoresizingMaskIntoConstraints = false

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
            state(.missing)
            return
        }
        // Reserve the final height before the asynchronous decode so a
        // self-sizing row is not left at a placeholder height on first draw.
        if let ratio = Self.aspectRatio(of: url) {
            setAspectRatio(ratio)
        }
        spinner.startAnimating()
        let path = url.path
        let key = relativePath
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let decoded = UIImage(contentsOfFile: path)
            DispatchQueue.main.async {
                StoredImageCache.shared.store(decoded, forKey: key)
                guard let self else { return }
                if let decoded { self.apply(decoded) } else { self.state(.missing) }
            }
        }
    }

    /// Reads only the image header, so the figure can be measured without
    /// decoding its pixels on the main thread.
    private static func aspectRatio(of url: URL) -> CGFloat? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0 else { return nil }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let rotated = (5...8).contains(orientation)
        let ratio = rotated ? width / height : height / width
        return max(0.05, min(ratio, 6))
    }

    private func setAspectRatio(_ ratio: CGFloat) {
        aspectConstraint?.isActive = false
        let constraint = imageView.heightAnchor.constraint(
            equalTo: imageView.widthAnchor,
            multiplier: ratio
        )
        // One point below required so a page's height cap can win when a very
        // tall figure would overflow the fixed page; scroll rows have no
        // competing constraint and still self-size to the ratio.
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        aspectConstraint = constraint
    }

    private enum DisplayState { case vector, missing, image }
    private func state(_ display: DisplayState) {
        spinner.stopAnimating()
        spinner.isHidden = true
        imageView.isHidden = display != .image
        vectorLabel.isHidden = display == .image
        switch display {
        case .vector:
            vectorLabel.text = "Figura vectorial del documento"
            accessibilityLabel = vectorLabel.text
            accessibilityHint = "Vista previa no disponible"
            layer.borderWidth = 0
        case .missing:
            vectorLabel.text = "No se pudo mostrar la imagen"
            accessibilityLabel = vectorLabel.text
            layer.borderWidth = 0
        case .image:
            layer.borderWidth = 1
        }
    }

    private func apply(_ image: UIImage) {
        self.image = image
        let ratio = image.size.height / max(image.size.width, 1)
        setAspectRatio(max(0.05, min(ratio, 6)))
        state(.image)
        imageView.image = image
        isAccessibilityElement = true
        setNeedsLayout()
    }

    @objc private func openPreview() {
        guard let image else { return }
        guard let presenter = findViewController()
            ?? (superview?.window as? UIWindow)?.rootViewController else { return }
        guard presenter.presentedViewController == nil else { return }
        let preview = ImagePreviewViewController(image: image)
        preview.modalPresentationStyle = .overFullScreen
        presenter.present(preview, animated: true)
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
    private var marks: [NSRange] = []
    private var speechHighlight: NSRange?
    private(set) var isUpdatingSpeechHighlight = false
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

    func render(text: String, kind: ParagraphKind, highlight: NSRange?, annotationRanges: [NSRange] = []) {
        marks = annotationRanges
        speechHighlight = nil
        attributedText = Self.attributed(
            text: text,
            kind: kind,
            highlight: nil,
            annotationRanges: annotationRanges
        )
        updateSpeechHighlight(highlight)
    }

    func updateSpeechHighlight(_ highlight: NSRange?) {
        guard let text else { return }
        let visible: NSRange? = highlight.flatMap { range in
            range.length > 0 && Range(range, in: text) != nil ? range : nil
        }
        guard visible != speechHighlight else { return }
        isUpdatingSpeechHighlight = true
        textStorage.beginEditing()
        if let previous = speechHighlight {
            textStorage.removeAttribute(.backgroundColor, range: previous)
            for mark in marks {
                let overlap = NSIntersectionRange(mark, previous)
                if overlap.length > 0 {
                    textStorage.addAttribute(.backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.28), range: overlap)
                }
            }
        }
        if let visible {
            textStorage.addAttribute(.backgroundColor, value: MargenTheme.Companion.marker.withAlphaComponent(0.44), range: visible)
        }
        speechHighlight = visible
        textStorage.endEditing()
        isUpdatingSpeechHighlight = false
    }

    static func attributed(
        text: String,
        kind: ParagraphKind,
        highlight: NSRange?,
        annotationRanges: [NSRange] = []
    ) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = ReaderSettings.current().spacing.lineSpacing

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
        // Reader highlights persist behind the spoken-word highlight, so the
        // current word stays readable while both are visible.
        let limit = text.utf16.count
        for range in annotationRanges where range.length > 0 && range.location >= 0 && range.location + range.length <= limit {
            attributed.addAttribute(
                .backgroundColor,
                value: UIColor.systemYellow.withAlphaComponent(0.28),
                range: range
            )
            attributed.addAttribute(
                .underlineStyle,
                value: NSUnderlineStyle.single.rawValue,
                range: range
            )
        }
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
    static let horizontalPadding: CGFloat = 12

    var block: ReadingBlock?
    var kind: ParagraphKind = .body

    private let contentStack = UIStackView()
    private let textView = BlockTextView()
    var readingTextView: BlockTextView? { textView.isHidden ? nil : textView }
    private var imageView: StoredImageView?
    private let actionsRow = UIStackView()
    private let listenButton = UIButton(type: .system)
    let understandButton = UIButton(type: .system)
    private let statusRow = UIStackView()
    private let statusIcon = UIImageView()
    private let statusLabel = UILabel()

    /// True while this block draws the speaking status or highlight.
    private(set) var isShowingSpeech = false

    /// Selection survives speech-state updates so the block keeps its quiet
    /// highlight while its actions stay visible.
    private var isSelected = false

    var onSelect: (() -> Void)?
    var onSelectParagraph: (() -> Void)?
    private var onListenDevice: (() -> Void)?
    private var onListenCloud: (() -> Void)?
    private var onUnderstand: (() -> Void)?
    /// Precise-range selection inside the block (paragraph-space range), so
    /// the reader gets highlight, note, copy, share, and search actions.
    /// A whole-block tap never reports itself as a selection.
    var onSelectionChanged: ((ReadingBlock, NSRange?) -> Void)?
    private var annotationRanges: [NSRange] = []
    private var preferredVoice = "device"

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentStack.axis = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentStack)

        contentStack.addArrangedSubview(textView)
        // Selection changes surface the reader's text actions for the exact
        // range; the measurement path never sets a delegate.
        textView.delegate = self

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
        understandButton.addAction(UIAction { [weak self] _ in
            self?.onUnderstand?()
        }, for: .primaryActionTriggered)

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

        // The actions and the speaking status are hidden states of the same
        // block, so they must live in the stack to take part in its height.
        contentStack.addArrangedSubview(actionsRow)
        contentStack.addArrangedSubview(statusRow)
        actionsRow.isHidden = true
        statusRow.isHidden = true

        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.horizontalPadding),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.horizontalPadding),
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
        annotationRanges: [NSRange] = [],
        preferredVoice: String = "device",
        showsInlineActions: Bool = true,
        showsInlineSpeechStatus: Bool = true,
        onSelect: @escaping () -> Void,
        onListenDevice: @escaping () -> Void,
        onListenCloud: @escaping () -> Void,
        onUnderstand: @escaping () -> Void
    ) {
        self.block = block
        self.kind = kind
        self.onSelect = onSelect
        textView.accessibilityCustomActions = kind == .image ? nil : [
            UIAccessibilityCustomAction(name: "Seleccionar párrafo") { [weak self] _ in
                guard let self else { return false }
                self.onSelectParagraph?()
                return true
            }
        ]
        self.onListenDevice = onListenDevice
        self.onListenCloud = onListenCloud
        self.onUnderstand = onUnderstand
        self.annotationRanges = annotationRanges
        self.preferredVoice = preferredVoice

        if kind == .image {
            if imageView?.relativePath != block.text {
                imageView?.removeFromSuperview()
                let view = StoredImageView(relativePath: block.text)
                view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                contentStack.insertArrangedSubview(view, at: 0)
                view.widthAnchor.constraint(equalTo: contentStack.widthAnchor).isActive = true
                imageView = view
            }
            textView.isHidden = true
            layer.cornerRadius = 0
            backgroundColor = nil
            actionsRow.isHidden = true
            statusRow.isHidden = true
            self.isSelected = false
            isShowingSpeech = false
            return
        }

        imageView?.removeFromSuperview()
        imageView = nil
        textView.isHidden = false
        textView.render(
            text: block.text,
            kind: kind,
            highlight: isSpeaking ? wordRange : nil,
            annotationRanges: annotationRanges
        )
        textView.accessibilityTraits = kind == .heading ? .header : .none

        rebuildListenMenu()
        actionsRow.isHidden = !isSelected || !showsInlineActions
        statusRow.isHidden = !isSpeaking || !showsInlineSpeechStatus
        self.isSelected = isSelected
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

    func updateSpeech(
        wordRange: NSRange?,
        speechState: (label: String, symbol: String)?,
        showsInlineStatus: Bool = true
    ) {
        guard block != nil, kind != .image else { return }
        let speaking = speechState != nil
        isShowingSpeech = speaking
        textView.updateSpeechHighlight(speaking ? wordRange : nil)
        statusRow.isHidden = !speaking || !showsInlineStatus
        if let speechState {
            statusIcon.image = UIImage(systemName: speechState.symbol)
            statusLabel.text = speechState.label
        }
        if speaking {
            backgroundColor = MargenTheme.accent.withAlphaComponent(0.14)
        } else if isSelected {
            backgroundColor = UIColor.label.withAlphaComponent(0.05)
        } else {
            backgroundColor = nil
        }
        layer.cornerRadius = (speaking || isSelected) ? MargenTheme.cardRadius : 0
    }

    /// The reader's remembered voice ("device" or "cloud") drives the order
    /// and checkmark of the Escuchar menu, so the last choice stays one tap
    /// away.
    private func rebuildListenMenu() {
        let device = UIAction(
            title: "Voz del iPhone",
            image: UIImage(systemName: "speaker.wave.2"),
            state: preferredVoice == "device" ? .on : .off
        ) { [weak self] _ in
            self?.onListenDevice?()
        }
        let cloud = UIAction(
            title: "Deepgram (nube)",
            image: UIImage(systemName: "waveform"),
            state: preferredVoice == "cloud" ? .on : .off
        ) { [weak self] _ in
            self?.onListenCloud?()
        }
        listenButton.menu = UIMenu(children: preferredVoice == "cloud" ? [cloud, device] : [device, cloud])
        listenButton.showsMenuAsPrimaryAction = true
    }
}

/// Reports precise text selections out of the block so the reader can offer
/// highlight, note, search, copy, and share on the exact range.
extension ReaderBlockContentView: UITextViewDelegate {
    func textView(
        _ textView: UITextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        guard kind != .image, range.length > 0 else { return nil }
        let fragment = UIAction(title: "Elegir fragmento", image: UIImage(systemName: "text.cursor")) { [weak self] _ in
            self?.onSelect?()
        }
        let paragraph = UIAction(title: "Seleccionar párrafo", image: UIImage(systemName: "text.alignleft")) { [weak self] _ in
            self?.onSelectParagraph?()
        }
        return UIMenu(children: suggestedActions + [fragment, paragraph])
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard let block, kind != .image, !self.textView.isUpdatingSpeechHighlight else { return }
        let selected = textView.selectedRange
        guard selected.length > 0, selected.location != NSNotFound,
              selected.location + selected.length <= block.text.utf16.count
        else {
            onSelectionChanged?(block, nil)
            return
        }
        onSelectionChanged?(block, selected)
    }
}
