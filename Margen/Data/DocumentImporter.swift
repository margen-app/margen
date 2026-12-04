import CoreData
import PDFKit

struct DocumentImporter {
    struct ImportedText: Sendable {
        let title: String
        let original: String
        let paragraphs: [String]

        @MainActor
        func save(to context: NSManagedObjectContext) throws {
            let document = ReadingDocument(context: context)
            document.id = UUID()
            document.title = title
            document.importedAt = .now
            document.originalText = original
            document.paragraphs = Set(paragraphs.enumerated().map { index, text in
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = UUID()
                paragraph.position = Int64(index)
                paragraph.text = text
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

    enum ImportError: LocalizedError {
        case unsupportedFile, noText, unknownEncoding

        var errorDescription: String? {
            switch self {
            case .unsupportedFile: "Elige un archivo TXT o un PDF sencillo."
            case .noText: "El archivo no tiene texto seleccionable para importar."
            case .unknownEncoding: "Guarda el archivo de texto en UTF-8 o UTF-16 e inténtalo de nuevo."
            }
        }
    }

    static func read(_ url: URL) throws -> ImportedText {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess { url.stopAccessingSecurityScopedResource() }
        }

        let original: String
        switch url.pathExtension.lowercased() {
        case "txt":
            let data = try Data(contentsOf: url)
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
                guard let text = String(data: data, encoding: .utf16) else {
                    throw ImportError.unknownEncoding
                }
                original = text
            } else {
                guard let text = String(data: data, encoding: .utf8) else {
                    throw ImportError.unknownEncoding
                }
                original = text
            }
        case "pdf":
            guard let pdf = PDFDocument(url: url), let text = pdf.string else {
                throw ImportError.noText
            }
            original = text
        default:
            throw ImportError.unsupportedFile
        }

        let normalized = original
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{000C}", with: "\n\n")
        let paragraphs = splitParagraphs(normalized)
        guard !paragraphs.isEmpty else { throw ImportError.noText }

        return ImportedText(
            title: url.deletingPathExtension().lastPathComponent,
            original: original,
            paragraphs: paragraphs
        )
    }

    private static func splitParagraphs(_ text: String) -> [String] {
        var paragraphs: [String] = []
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !lines.isEmpty {
                    paragraphs.append(lines.joined(separator: "\n").trimmingCharacters(in: .whitespaces))
                    lines.removeAll(keepingCapacity: true)
                }
            } else {
                lines.append(line)
            }
        }
        if !lines.isEmpty {
            paragraphs.append(lines.joined(separator: "\n").trimmingCharacters(in: .whitespaces))
        }
        return paragraphs
    }
}
