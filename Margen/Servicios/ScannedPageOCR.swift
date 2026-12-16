import CoreData
import PDFKit
import UIKit
import Vision

/// Best-effort, entirely on-device OCR for already imported scanned PDF pages
/// that have no selectable text. Callers pass a small bounded group of pages.
enum ScannedPageOCR {
    static let maxPagesPerBatch = 5

    static func nextGroup(from missingPages: [Int], limit: Int = maxPagesPerBatch) -> [Int] {
        Array(missingPages.sorted().prefix(max(1, limit)))
    }

    static func recognize(
        pdfURL: URL,
        pages: [Int],
        progress: @escaping @Sendable (Int, Int) async -> Void
    ) async throws -> [Int: [String]] {
        guard let pdf = PDFDocument(url: pdfURL) else {
            throw DocumentImporter.ImportError.invalidPDF
        }
        guard !pdf.isLocked else {
            throw DocumentImporter.ImportError.lockedPDF
        }

        var results: [Int: [String]] = [:]
        let total = pages.count
        for (offset, pageIndex) in pages.enumerated() {
            if Task.isCancelled { throw CancellationError() }
            guard let page = pdf.page(at: pageIndex) else {
                await progress(offset + 1, total)
                continue
            }
            let paragraphs = try paragraphs(from: page)
            if !paragraphs.isEmpty {
                results[pageIndex] = paragraphs
            }
            await progress(offset + 1, total)
        }
        return results
    }

    /// Inserts recognized paragraphs at their page position. Existing later
    /// paragraphs are shifted so reading order stays stable, and the covered
    /// pages are removed from the missing-page list.
    static func save(
        _ results: [Int: [String]],
        documentID: UUID,
        into context: NSManagedObjectContext
    ) async throws {
        guard !results.isEmpty else { return }
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else {
                throw DocumentImporter.ImportError.missingSource
            }

            var missing = Set(document.missingPages)
            var insertedCount = 0
            let pages = results.keys.sorted(by: >)
            for pageIndex in pages {
                guard missing.contains(pageIndex), let texts = results[pageIndex], !texts.isEmpty else { continue }

                let boundary = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
                boundary.predicate = NSPredicate(format: "document == %@ AND sectionIndex > %lld", document, Int64(pageIndex))
                boundary.sortDescriptors = [NSSortDescriptor(key: "position", ascending: true)]
                boundary.fetchLimit = 1
                let insertionPosition: Int64
                if let next = try context.fetch(boundary).first {
                    insertionPosition = next.position
                } else {
                    let maxRequest = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
                    maxRequest.predicate = NSPredicate(format: "document == %@", document)
                    maxRequest.sortDescriptors = [NSSortDescriptor(key: "position", ascending: false)]
                    maxRequest.fetchLimit = 1
                    insertionPosition = try (context.fetch(maxRequest).first?.position ?? -1) + 1
                }

                if insertionPosition < Int64.max - Int64(texts.count) {
                    let shift = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
                    shift.predicate = NSPredicate(
                        format: "document == %@ AND position >= %lld",
                        document,
                        insertionPosition
                    )
                    for paragraph in try context.fetch(shift) {
                        paragraph.position += Int64(texts.count)
                    }
                }

                for (order, text) in texts.enumerated() {
                    let paragraph = ReadingParagraph(context: context)
                    paragraph.id = StableIdentifier.make(
                        documentID: documentID,
                        key: "section/\(pageIndex)/paragraph/\(order)"
                    )
                    paragraph.position = insertionPosition + Int64(order)
                    paragraph.text = text
                    paragraph.sectionIndex = Int64(pageIndex)
                    paragraph.orderInSection = Int64(order)
                    paragraph.kindRaw = ParagraphKind.body.rawValue
                    paragraph.sectionTitle = "Página \(pageIndex + 1)"
                    paragraph.document = document
                    insertedCount += 1
                }
                missing.remove(pageIndex)
            }

            document.paragraphCount += Int64(insertedCount)
            document.missingPagesData = missing.isEmpty ? nil : try? JSONEncoder().encode(missing.sorted())
            try context.save()
        }
    }

    private static func paragraphs(from page: PDFPage) throws -> [String] {
        guard let image = render(page) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        if let languages = try? request.supportedRecognitionLanguages() {
            let preferred = languages.filter { $0.hasPrefix("es") || $0.hasPrefix("en") }
            if !preferred.isEmpty { request.recognitionLanguages = preferred }
        }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        struct Line {
            let text: String
            let top: CGFloat
            let bottom: CGFloat
            let height: CGFloat
        }
        let lines: [Line] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return Line(
                text: text,
                top: observation.boundingBox.maxY,
                bottom: observation.boundingBox.minY,
                height: observation.boundingBox.height
            )
        }.sorted {
            if abs($0.top - $1.top) > 0.01 { return $0.top > $1.top }
            return $0.text < $1.text
        }

        var paragraphs: [String] = []
        var current: [String] = []
        var previousBottom: CGFloat?
        var previousHeight: CGFloat = 0
        for line in lines {
            let gap = previousBottom.map { $0 - line.top } ?? 0
            let startsNewParagraph = previousBottom != nil
                && gap > max(0.012, previousHeight * 0.75)
            if startsNewParagraph, !current.isEmpty {
                paragraphs.append(current.joined(separator: " "))
                current.removeAll(keepingCapacity: true)
            }
            current.append(line.text)
            previousBottom = line.bottom
            previousHeight = line.height
        }
        if !current.isEmpty {
            paragraphs.append(current.joined(separator: " "))
        }
        return paragraphs
    }

    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let maxDimension: CGFloat = 2_200
        let scale = min(3, maxDimension / max(bounds.width, bounds.height))
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.saveGState()
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: context)
            context.restoreGState()
        }
        return image.cgImage
    }
}
