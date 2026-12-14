import PDFKit
import ReadiumShared
import ReadiumStreamer
import UIKit

/// Shared by Inicio and Biblioteca. The typographic jacket stays in place
/// while the app's retained source is read on a utility task.
final class CompanionDocumentArtworkView: UIView {
    private typealias Style = MargenTheme.Companion
    private let coverTitle = UILabel()
    private let imprintLabel = UILabel()
    private let imageView = UIImageView()
    private let jacket = UIStackView()
    private var previewTask: Task<Void, Never>?
    private var source: CompanionArtworkSource?

    var hasPreview: Bool { imageView.image != nil }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 7
        layer.cornerCurve = .continuous
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        accessibilityIdentifier = "Companion.Cubierta"

        coverTitle.textColor = Style.text
        coverTitle.lineBreakMode = .byTruncatingTail
        coverTitle.setContentHuggingPriority(.required, for: .vertical)
        coverTitle.accessibilityIdentifier = "Companion.TítuloCubierta"
        imprintLabel.text = "Margen"
        imprintLabel.textColor = Style.muted
        imprintLabel.setContentHuggingPriority(.required, for: .vertical)
        imprintLabel.accessibilityIdentifier = "Companion.CubiertaTipográfica"
        for child in [Style.divider(), coverTitle, UIView(), imprintLabel] {
            jacket.addArrangedSubview(child)
        }
        jacket.axis = .vertical
        jacket.spacing = 3
        jacket.directionalLayoutMargins = .init(top: 6, leading: 5, bottom: 5, trailing: 5)
        jacket.isLayoutMarginsRelativeArrangement = true
        imageView.contentMode = .scaleAspectFit
        for child in [jacket, imageView] {
            addSubview(child)
            child.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
                child.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
                child.topAnchor.constraint(equalTo: topAnchor, constant: 3),
                child.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            ])
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        // The jacket is decorative artwork. The adjacent real title retains
        // its Dynamic Type sizing and remains the accessibility name.
        let titleSize = max(8, min(14, floor(bounds.width / 7)))
        let imprintSize = max(7, min(9, floor(bounds.width / 11)))
        if coverTitle.font.pointSize != titleSize {
            coverTitle.font = Style.Typography.unscaledFont(titleSize, weight: .bold)
        }
        if imprintLabel.font.pointSize != imprintSize {
            imprintLabel.font = Style.Typography.unscaledFont(imprintSize, weight: .semibold)
        }
        let titleRoom = bounds.height - 6 - 11 - 3 * jacket.spacing - 1 - ceil(imprintLabel.font.lineHeight)
        let maxLines = max(1, Int(floor(titleRoom / ceil(coverTitle.font.lineHeight))))
        if coverTitle.numberOfLines != maxLines { coverTitle.numberOfLines = maxLines }
    }

    deinit {
        previewTask?.cancel()
    }

    func configure(_ document: ReadingDocument) {
        coverTitle.text = document.title
        switch document.format {
        case .epub: backgroundColor = Style.lilac
        case .pdf: backgroundColor = Style.formatPDF
        case .txt: backgroundColor = Style.formatTXT
        }

        let next = CompanionArtworkSource(document)
        guard next != source else { return }
        resetPreview()
        source = next
        guard let next else { return }

        previewTask = Task { [weak self] in
            let data = await CompanionArtworkLoader.shared.preview(for: next)
            guard !Task.isCancelled, let self, self.source == next,
                  let data, let image = UIImage(data: data) else { return }
            self.imageView.image = image
            self.jacket.isHidden = true
        }
    }

    func resetPreview() {
        previewTask?.cancel()
        previewTask = nil
        source = nil
        imageView.image = nil
        jacket.isHidden = false
    }
}

private struct CompanionArtworkSource: Hashable, Sendable {
    let url: URL
    let isEPUB: Bool

    @MainActor
    init?(_ document: ReadingDocument) {
        guard document.importState == .ready,
              document.format != .txt,
              let relativePath = document.sourceRelativePath else { return nil }
        url = DocumentStorage.sourceURL(relativePath: relativePath)
        isEPUB = document.format == .epub
    }
}

private actor CompanionArtworkLoader {
    static let shared = CompanionArtworkLoader()

    private let cache: NSCache<NSURL, NSData> = {
        let cache = NSCache<NSURL, NSData>()
        cache.countLimit = 64
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()
    private var pending: [CompanionArtworkSource: Task<Data?, Never>] = [:]

    func preview(for source: CompanionArtworkSource) async -> Data? {
        let key = source.url as NSURL
        if let stored = cache.object(forKey: key) {
            return stored.length == 0 ? nil : stored as Data
        }
        if let existing = pending[source] {
            return await existing.value
        }
        let task = Task.detached(priority: .utility) { await Self.render(source) }
        pending[source] = task
        let data = await task.value
        pending[source] = nil
        cache.setObject((data ?? Data()) as NSData, forKey: key, cost: data?.count ?? 0)
        return data
    }

    private static func render(_ source: CompanionArtworkSource) async -> Data? {
        let size = CGSize(width: 216, height: 288)
        if !source.isEPUB {
            guard let document = PDFDocument(url: source.url),
                  let page = document.page(at: 0) else { return nil }
            return page.thumbnail(of: size, for: .cropBox).jpegData(compressionQuality: 0.85)
        }

        guard let fileURL = FileURL(url: source.url) else { return nil }
        let http = OfflineCoverHTTPClient()
        let assets = AssetRetriever(httpClient: http)
        let opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: http, assetRetriever: assets, pdfFactory: DefaultPDFDocumentFactory()
            )
        )
        guard let asset = try? await assets.retrieve(url: fileURL).get(),
              let publication = try? await opener.open(asset: asset, allowUserInteraction: false).get()
        else { return nil }
        defer { publication.close() }
        guard !publication.isRestricted,
              let cover = try? await publication.coverFitting(maxSize: size).get() else { return nil }
        return cover.jpegData(compressionQuality: 0.85)
    }
}

/// A remotely linked resource in an EPUB resolves to the local jacket.
private struct OfflineCoverHTTPClient: HTTPClient {
    func stream(
        request: HTTPRequestConvertible,
        consume: @escaping (Data, Double?) -> HTTPResult<Void>
    ) async -> HTTPResult<HTTPResponse> {
        .failure(.malformedResponse(nil))
    }
}

/// Presentation follows real application state. Multiple contexts may use
/// the same pose while the feature retains its own status and accessibility.
enum MargiContext: Equatable {
    case reading
    case welcome
    case resuming
    case emptyLibrary
    case importing
    case listening
    case hint
    case clarity
    case selfExplanation
    case reviewPreparation
    case reviewResult(hasMistakes: Bool)
    case nightWelcome
    case scanning
    case resting

    var assetName: String {
        switch self {
        case .reading: "MargiPresentation"
        case .welcome: "MargiWelcome"
        case .resuming: "MargiResume"
        case .emptyLibrary: "MargiLibrary"
        case .importing: "MargiImporting"
        case .listening: "MargiListening"
        case .hint: "MargiThinking"
        case .clarity: "MargiCurious"
        case .selfExplanation, .reviewPreparation: "MargiStudying"
        case .reviewResult(let hasMistakes): hasMistakes ? "MargiEncouraging" : "MargiCelebrating"
        case .nightWelcome: "MargiSleeping"
        case .scanning: "MargiScanning"
        case .resting: "MargiResting"
        }
    }
}

/// Decorative artwork with one image loaded per context. The transparent
/// original is the fallback for assets omitted from any build.
final class MargiView: UIImageView {
    private(set) var context: MargiContext
    private var staticArtwork: UIImage?
    private var gestureFrame: CGImage?
    private lazy var gesturePlayer = MargiGesturePlayer(owner: self)

    override var intrinsicContentSize: CGSize { staticArtwork?.size ?? super.intrinsicContentSize }
    var activeGesture: MargiGesture? { gesturePlayer.gesture }

    init(context: MargiContext = .reading) {
        self.context = context
        staticArtwork = Self.artwork(for: context)
        super.init(image: staticArtwork)
        contentMode = .scaleAspectFit
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func setContext(_ context: MargiContext, animated: Bool = true) {
        guard context != self.context else { return }
        stopGesture()
        let previousAsset = self.context.assetName
        self.context = context
        guard previousAsset != context.assetName else { return }
        let artwork = Self.artwork(for: context)
        staticArtwork = artwork
        invalidateIntrinsicContentSize()
        guard animated, MargenMotion.permitsAnimation(in: self) else {
            image = artwork
            return
        }
        UIView.transition(with: self, duration: MargenMotion.context, options: [.transitionCrossDissolve, .beginFromCurrentState]) {
            self.image = artwork
        }
    }

    func play(_ gesture: MargiGesture) {
        gesturePlayer.play(gesture)
    }

    func stopGesture() {
        gesturePlayer.stop()
    }

    func showGestureFrame(_ frame: CGImage?) {
        guard frame != nil || gestureFrame != nil else { return }
        gestureFrame = frame
        // Updating the displayed bitmap leaves the UIImageView's image and
        // intrinsic layout alone while a gesture advances.
        updateGestureContents(frame ?? staticArtwork?.cgImage)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let gestureFrame { updateGestureContents(gestureFrame) }
    }

    private func updateGestureContents(_ contents: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = contents
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopGesture() }
    }

    private static func artwork(for context: MargiContext) -> UIImage? {
        UIImage(named: context.assetName) ?? UIImage(named: "MargiPresentation") ?? UIImage(named: "MargiOfficial")
    }
}
