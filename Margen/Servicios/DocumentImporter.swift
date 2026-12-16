import CoreData
import PDFKit

struct ImportedParagraph: Sendable {
    let text: String
    let sectionIndex: Int
    let orderInSection: Int
    let kind: ParagraphKind
}

struct DocumentImporter {
    struct ImportedText: Sendable {
        let title: String
        let original: String
        let format: ReadingFormat
        let sections: [DocumentSection]
        let paragraphs: [ImportedParagraph]
        let missingPages: [Int]

        @MainActor
        func save(to context: NSManagedObjectContext) throws {
            let document = ReadingDocument(context: context)
            document.id = UUID()
            document.title = title
            document.importedAt = .now
            document.originalText = original
            document.formatRaw = format.rawValue
            document.importStateRaw = ImportState.ready.rawValue
            document.importCursor = 1
            document.importTotal = Int64(sections.count)
            document.paragraphCount = Int64(paragraphs.count)
            document.sectionsData = try? JSONEncoder().encode(sections)
            document.missingPagesData = missingPages.isEmpty ? nil : try? JSONEncoder().encode(missingPages)
            document.paragraphs = Set(paragraphs.enumerated().map { index, seed in
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = StableIdentifier.make(
                    documentID: document.id,
                    key: "section/\(seed.sectionIndex)/paragraph/\(seed.orderInSection)"
                )
                paragraph.position = Int64(index)
                paragraph.text = seed.text
                paragraph.sectionIndex = Int64(seed.sectionIndex)
                paragraph.orderInSection = Int64(seed.orderInSection)
                paragraph.kindRaw = seed.kind.rawValue
                paragraph.sectionTitle = sections.first { $0.index == seed.sectionIndex }?.title
                return paragraph
            })
            do {
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    enum ImportError: LocalizedError, Equatable {
        case unsupportedFile, invalidPDF, lockedPDF, noText, unknownEncoding
        case invalidEPUB, protectedEPUB, unsupportedEPUBlayout, missingTextEPUB
        case cancelled, missingSource

        var errorDescription: String? {
            switch self {
            case .unsupportedFile: "Elige un archivo TXT, EPUB o un PDF sencillo."
            case .invalidPDF: "No se pudo abrir el PDF. Comprueba que el archivo esté completo."
            case .lockedPDF: "El PDF está protegido. Importa una copia desbloqueada."
            case .noText: "El archivo no tiene texto seleccionable para importar."
            case .unknownEncoding: "Guarda el archivo de texto en UTF-8 o UTF-16 e inténtalo de nuevo."
            case .invalidEPUB: "No se pudo abrir el EPUB. Comprueba que el archivo esté completo."
            case .protectedEPUB: "El EPUB está protegido con DRM. Importa una copia sin protección."
            case .unsupportedEPUBlayout: "Este EPUB usa un diseño fijo. Margen abre EPUB refluibles."
            case .missingTextEPUB: "El EPUB no contiene texto legible para importar."
            case .cancelled: "Importación cancelada."
            case .missingSource: "No se encuentra el archivo original de este documento."
            }
        }
    }

    static func format(for url: URL) -> ReadingFormat? {
        switch url.pathExtension.lowercased() {
        case "txt": .txt
        case "pdf": .pdf
        case "epub": .epub
        default: nil
        }
    }

    /// Legacy synchronous reader kept for TXT and digital PDF. Progressive
    /// imports use `ImportEngine`; this path also backs the import tests.
    static func read(_ url: URL) throws -> ImportedText {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }

        guard let format = format(for: url) else { throw ImportError.unsupportedFile }
        switch format {
        case .txt:
            let original = try decodePlainText(Data(contentsOf: url))
            let normalized = normalize(original)
            let texts = splitParagraphs(normalized)
            guard !texts.isEmpty else { throw ImportError.noText }
            return ImportedText(
                title: url.deletingPathExtension().lastPathComponent,
                original: original,
                format: .txt,
                sections: [DocumentSection(index: 0, title: url.deletingPathExtension().lastPathComponent)],
                paragraphs: texts.enumerated().map { index, text in
                    ImportedParagraph(text: text, sectionIndex: 0, orderInSection: index, kind: .body)
                },
                missingPages: []
            )

        case .pdf:
            guard let pdf = PDFDocument(url: url) else { throw ImportError.invalidPDF }
            guard !pdf.isLocked else { throw ImportError.lockedPDF }
            let title = url.deletingPathExtension().lastPathComponent
            var paragraphs: [ImportedParagraph] = []
            var missing: [Int] = []
            for pageIndex in 0..<pdf.pageCount {
                let texts = paragraphsOnPage(pdf, pageIndex: pageIndex)
                if texts.isEmpty {
                    missing.append(pageIndex)
                } else {
                    for (order, text) in texts.enumerated() {
                        paragraphs.append(ImportedParagraph(
                            text: text,
                            sectionIndex: pageIndex,
                            orderInSection: order,
                            kind: .body
                        ))
                    }
                }
            }
            guard !paragraphs.isEmpty else { throw ImportError.noText }
            return ImportedText(
                title: title,
                original: "",
                format: .pdf,
                sections: (0..<pdf.pageCount).map { DocumentSection(index: $0, title: "Página \($0 + 1)") },
                paragraphs: paragraphs,
                missingPages: missing
            )

        case .epub:
            throw ImportError.unsupportedFile
        }
    }

    static func paragraphsOnPage(_ pdf: PDFDocument, pageIndex: Int) -> [String] {
        guard let page = pdf.page(at: pageIndex), let text = page.string else { return [] }
        let normalized = normalize(text)
        return splitParagraphs(normalized)
    }

    static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n\n")
            .replacingOccurrences(of: "\u{000C}", with: "\n\n")
    }

    static func splitParagraphs(_ text: String) -> [String] {
        var paragraphs: [String] = []
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !lines.isEmpty {
                    appendParagraph(lines, to: &paragraphs)
                    lines.removeAll(keepingCapacity: true)
                }
            } else {
                lines.append(line)
            }
        }
        if !lines.isEmpty {
            appendParagraph(lines, to: &paragraphs)
        }
        return paragraphs
    }

    private static func appendParagraph(_ lines: [String], to paragraphs: inout [String]) {
        let paragraph = lines.joined(separator: "\n").trimmingCharacters(in: .whitespaces)
        if !paragraph.isEmpty {
            paragraphs.append(paragraph)
        }
    }

    private static func decodePlainText(_ data: Data) throws -> String {
        let decoded: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            decoded = String(data: data, encoding: .utf16)
        } else if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            decoded = String(bytes: data.dropFirst(3), encoding: .utf8)
        } else {
            decoded = String(data: data, encoding: .utf8)
        }
        guard let decoded, !decoded.contains("\0") else { throw ImportError.unknownEncoding }
        return decoded
    }
}