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
        // The iterator preserves the sequence of elements but currently emits
        // body roles. An ID selector can omit the originating tag entirely.
        // Read a bounded XHTML resource for semantic metadata only.
        var textStructure = EPUBTextStructure()
        let length = (try? await resource.estimatedLength().get()) ?? nil
        if let length, let byteCount = Int(exactly: length), byteCount > 0, byteCount <= Self.maxStructureBytes,
           let xhtml = try? await resource.read().get(), xhtml.count <= Self.maxStructureBytes {
            textStructure = EPUBTextStructure(xhtml: xhtml)
        }
        try Task.checkCancellation()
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
            let kind: ParagraphKind
            switch textElement.role {
            case .heading:
                kind = .heading
            case .quote:
                kind = .quote
            case .footnote:
                kind = .footnote
            case .body:
                kind = textStructure.kind(forSelector: selector)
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
    private static let maxStructureBytes = 1_024 * 1_024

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

/// Resolves the presentation role of Readium's selectors without changing its
/// text, order, or persisted paragraph keys. Invalid XHTML falls back to the
/// semantic tag names that the iterator still includes in path selectors.
struct EPUBTextStructure {
    private let rolesByIDSelector: [String: ParagraphKind]

    init(xhtml: Data? = nil) {
        guard let xhtml else {
            rolesByIDSelector = [:]
            return
        }
        let index = Index()
        let parser = XMLParser(data: xhtml)
        parser.delegate = index
        parser.shouldResolveExternalEntities = false
        rolesByIDSelector = parser.parse() ? index.roles : [:]
    }

    func kind(forSelector selector: String) -> ParagraphKind {
        for component in selector.components(separatedBy: " > ").reversed() {
            if let role = rolesByIDSelector[component] { return role }
            let tag = component.prefix { $0.isLetter || $0.isNumber || $0 == "|" }
            if let role = Self.kind(forTag: tag.split(separator: "|").last ?? tag) { return role }
        }
        return .body
    }

    private static func kind(forTag tag: Substring) -> ParagraphKind? {
        switch tag.lowercased() {
        case "h1", "h2", "h3", "h4", "h5", "h6": .heading
        case "blockquote": .quote
        default: nil
        }
    }

    private final class Index: NSObject, XMLParserDelegate {
        private var ancestors: [ParagraphKind?] = []
        private(set) var roles: [String: ParagraphKind] = [:]

        func parser(
            _ parser: XMLParser, didStartElement elementName: String,
            namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String]
        ) {
            let tag = elementName.split(separator: ":").last ?? ""
            let epubTypes = attributes["epub:type"]?.split(whereSeparator: \.isWhitespace) ?? []
            let ariaRoles = attributes["role"]?.split(whereSeparator: \.isWhitespace) ?? []
            let isFootnote = epubTypes.contains("footnote") || epubTypes.contains("endnote")
                || ariaRoles.contains("doc-footnote") || ariaRoles.contains("doc-endnote")
            let inherited = ancestors.last ?? nil
            let role = (isFootnote ? ParagraphKind.footnote : EPUBTextStructure.kind(forTag: tag)) ?? inherited
            ancestors.append(role)

            if let id = attributes["id"], !id.isEmpty, let role {
                let selector = "#" + id.map { character in
                    character.isLetter || character.isNumber || character == "-" || character == "_"
                        ? String(character) : "\\\(character)"
                }.joined()
                if roles[selector] == nil { roles[selector] = role }
            }
        }

        func parser(
            _ parser: XMLParser, didEndElement elementName: String,
            namespaceURI: String?, qualifiedName qName: String?
        ) {
            _ = ancestors.popLast()
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
