import Foundation
import ReadiumShared
import ReadiumStreamer

/// An open reflowable EPUB. The publication is opened once per import run and
/// each reading-order resource is extracted independently, keeping memory
/// proportional to one chapter.
final class EPUBExtractionSession {
    private let publication: Publication
    private let tocTitles: [String: String]
    let title: String
    let readingOrderCount: Int

    private init(publication: Publication, tocTitles: [String: String], title: String) {
        self.publication = publication
        self.tocTitles = tocTitles
        self.title = title
        readingOrderCount = publication.readingOrder.count
    }

    static func open(at url: URL, fallbackTitle: String? = nil) async throws -> EPUBExtractionSession {
        guard let fileURL = FileURL(url: url) else {
            throw DocumentImporter.ImportError.invalidEPUB
        }
        let httpClient = DefaultHTTPClient()
        let retriever = AssetRetriever(httpClient: httpClient)
        let opener = PublicationOpener(
            parser: DefaultPublicationParser(
                httpClient: httpClient,
                assetRetriever: retriever,
                pdfFactory: DefaultPDFDocumentFactory()
            )
        )

        let publication: Publication
        do {
            let asset = try await retriever.retrieve(url: fileURL).get()
            publication = try await opener.open(asset: asset, allowUserInteraction: false).get()
        } catch {
            try Task.checkCancellation()
            throw DocumentImporter.ImportError.invalidEPUB
        }

        guard !publication.isRestricted else {
            publication.close()
            throw DocumentImporter.ImportError.protectedEPUB
        }
        if publication.metadata.layout == .fixed {
            publication.close()
            throw DocumentImporter.ImportError.unsupportedEPUBlayout
        }
        guard !publication.readingOrder.isEmpty else {
            publication.close()
            throw DocumentImporter.ImportError.invalidEPUB
        }

        let tocLinks = (try? await publication.tableOfContents().get()) ?? publication.manifest.tableOfContents
        var titles: [String: String] = [:]
        for link in flatten(tocLinks) {
            guard let value = link.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty
            else { continue }
            let href = normalizeHREF(link.href)
            if titles[href] == nil { titles[href] = value }
        }

        let fallback = fallbackTitle ?? url.deletingPathExtension().lastPathComponent
        let metadataTitle = publication.metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = metadataTitle?.isEmpty == false ? metadataTitle! : fallback
        return EPUBExtractionSession(publication: publication, tocTitles: titles, title: title)
    }

    var sections: [DocumentSection] {
        publication.readingOrder.enumerated().map { index, link in
            DocumentSection(index: index, title: sectionTitle(at: index))
        }
    }

    func sectionTitle(at index: Int, fallback: String? = nil) -> String {
        guard publication.readingOrder.indices.contains(index) else {
            return fallback ?? "Sección \(index + 1)"
        }
        let link = publication.readingOrder[index]
        return tocTitles[Self.normalizeHREF(link.href)]
            ?? link.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? fallback
            ?? "Sección \(index + 1)"
    }

    func extractSection(at index: Int, documentID: UUID) async throws -> (paragraphs: [ImportedParagraph], heading: String?) {
        guard publication.readingOrder.indices.contains(index) else { return ([], nil) }
        let link = publication.readingOrder[index]
        guard link.mediaType?.isHTML != false,
              let resource = publication.get(link)
        else {
            return ([], nil)
        }
        let locator = Locator(
            href: link.url(),
            mediaType: link.mediaType ?? MediaType("application/xhtml+xml")!,
            title: link.title
        )

        try Task.checkCancellation()

        let iterator = HTMLResourceContentIterator(
            resource: resource,
            totalProgressionRange: { nil },
            locator: locator
        )
        var paragraphs: [ImportedParagraph] = []
        var heading: String?
        while let element = try await iterator.next() {
            try Task.checkCancellation()
            // Embedded images become their own `.image` paragraph in reading
            // order, so figures keep their place between the surrounding text.
            if let image = element as? ImageContentElement {
                if var paragraph = await exportImage(image, sectionIndex: index, documentID: documentID) {
                    paragraph = ImportedParagraph(
                        text: paragraph.text,
                        sectionIndex: paragraph.sectionIndex,
                        orderInSection: paragraphs.count,
                        kind: paragraph.kind
                    )
                    paragraphs.append(paragraph)
                }
                continue
            }
            guard let textElement = element as? TextContentElement,
                  let rawText = textElement.text
            else { continue }

            let text = Self.normalizeBlock(rawText)
            guard !text.isEmpty else { continue }

            let selector = textElement.locator.locations.otherLocations["cssSelector"]?.string ?? ""
            var kind: ParagraphKind
            switch textElement.role {
            case .heading:
                kind = .heading
            case .quote:
                kind = .quote
            case .footnote:
                kind = .footnote
            case .body:
                kind = .body
                if selector.contains("h1") || selector.contains("h2") || selector.contains("h3") {
                    kind = .heading
                } else if selector.contains("blockquote") {
                    kind = .quote
                }
            @unknown default:
                kind = .body
            }
            if kind == .heading, heading == nil { heading = text }

            paragraphs.append(ImportedParagraph(
                text: text,
                sectionIndex: index,
                orderInSection: paragraphs.count,
                kind: kind
            ))
        }
        return (paragraphs, heading)
    }

    func close() {
        publication.close()
    }

    // MARK: - Images

    /// Exports one embedded image into the app container. A image that cannot
    /// be read, exceeds the size cap, or fails to store is skipped: importing
    /// the readable text never fails because of one broken figure.
    private func exportImage(
        _ element: ImageContentElement,
        sectionIndex: Int,
        documentID: UUID
    ) async -> ImportedParagraph? {
        let link = element.embeddedLink
        if let mediaType = link.mediaType, !mediaType.type.lowercased().hasPrefix("image") {
            return nil
        }
        guard let resource = publication.get(link) else { return nil }

        let length = (try? await resource.estimatedLength().get()) ?? nil
        guard let length, length > 0, Int(length) <= Self.maxImageBytes else { return nil }

        let data: Data
        do {
            data = try await resource.read().get()
        } catch {
            return nil
        }
        guard !data.isEmpty else { return nil }

        let relativePath = (try? DocumentStorage.storeImage(
            data,
            documentID: documentID,
            fileExtension: Self.fileExtension(for: link.mediaType)
        )) ?? ""
        guard !relativePath.isEmpty else { return nil }

        return ImportedParagraph(
            text: relativePath,
            sectionIndex: sectionIndex,
            orderInSection: 0,
            kind: .image
        )
    }

    private static let maxImageBytes = 10 * 1_024 * 1_024

    private static func fileExtension(for mediaType: MediaType?) -> String {
        switch mediaType?.subtype.lowercased() {
        case "jpeg", "jpg": "jpg"
        case "png": "png"
        case "gif": "gif"
        case "webp": "webp"
        case "svg+xml", "svg": "svg"
        default: "img"
        }
    }

    private static func flatten(_ links: [Link]) -> [Link] {
        links.flatMap { [$0] + flatten($0.children) }
    }

    private static func normalizeHREF(_ href: String) -> String {
        String(href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0])
            .components(separatedBy: "?").first ?? href
    }

    private static func normalizeBlock(_ text: String) -> String {
        text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
