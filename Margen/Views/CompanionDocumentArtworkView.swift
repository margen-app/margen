import PDFKit
import ReadiumShared
import ReadiumStreamer
import UIKit

/// Shared by Inicio and Biblioteca. The typographic jacket stays in place
/// while the app's retained source is read on a utility task.
final class CompanionDocumentArtworkView: UIView {
    private typealias Style = MargenTheme.Companion
    private let initialLabel = UILabel()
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

        initialLabel.font = Style.Typography.unscaledFont(27, weight: .bold)
        initialLabel.textColor = Style.text
        initialLabel.textAlignment = .center
        initialLabel.adjustsFontSizeToFitWidth = true
        initialLabel.minimumScaleFactor = 0.5
        imprintLabel.text = "Margen"
        imprintLabel.font = Style.Typography.unscaledFont(9, weight: .semibold)
        imprintLabel.textColor = Style.text
        imprintLabel.textAlignment = .center
        imprintLabel.accessibilityIdentifier = "Companion.CubiertaTipográfica"
        jacket.addArrangedSubview(initialLabel)
        jacket.addArrangedSubview(imprintLabel)
        jacket.axis = .vertical
        jacket.distribution = .fill
        jacket.directionalLayoutMargins = .init(top: 4, leading: 2, bottom: 5, trailing: 2)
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

    deinit {
        previewTask?.cancel()
    }

    func configure(_ document: ReadingDocument) {
        initialLabel.text = document.title.first.map { String($0).uppercased() } ?? "–"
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
