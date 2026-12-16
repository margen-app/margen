import CoreData
import Foundation
import os
import PDFKit

struct ImportUpdate: Sendable {
    let documentID: UUID?
    let title: String
    let completed: Int
    let total: Int
    let state: ImportState
    let error: String?
}

/// Imports one document in bounded batches on a private Core Data context.
/// The first batch is saved as soon as it exists; the caller can open the
/// document while the remaining chapters or pages continue to arrive.
enum ImportEngine {
    private static let timing = OSLog(subsystem: "Margen", category: .pointsOfInterest)

    private struct Job {
        let id: UUID
        var title: String
        let format: ReadingFormat
        var cursor: Int
        var total: Int
        var sections: [DocumentSection]
        var missingPages: [Int]
        let sourceRelativePath: String

        var sourceURL: URL? {
            let url = DocumentStorage.sourceURL(relativePath: sourceRelativePath)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }

        var sectionTitlesByIndex: [Int: String] {
            Dictionary(sections.map { ($0.index, $0.title) }, uniquingKeysWith: { first, _ in first })
        }
    }

    static func importDocument(
        from sourceURL: URL,
        format: ReadingFormat,
        into context: NSManagedObjectContext,
        batchSize: Int = 5,
        preferredDocumentID: UUID? = nil,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws -> UUID {
        let trace = OSSignpostID(log: timing)
        os_signpost(.begin, log: timing, name: "Import document", signpostID: trace)
        defer { os_signpost(.end, log: timing, name: "Import document", signpostID: trace) }
        try Task.checkCancellation()
        // Bundled default examples pass a fixed identity so every launch
        // addresses the same record; ordinary imports generate a new one.
        let documentID = preferredDocumentID ?? UUID()
        let sourceAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if sourceAccess { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let sourceName = sourceURL.lastPathComponent
        let relativePath: String
        do {
            relativePath = try DocumentStorage.storeCopy(
                of: sourceURL,
                documentID: documentID,
                extension: format.rawValue
            )
        } catch {
            throw DocumentImporter.ImportError.missingSource
        }
        let storedURL = DocumentStorage.sourceURL(relativePath: relativePath)

        do {
            try Task.checkCancellation()
            switch format {
            case .txt:
                let imported = try DocumentImporter.read(storedURL)
                try Task.checkCancellation()
                let title = Self.displayTitle(for: sourceName)
                let job = try await createJob(
                    id: documentID,
                    title: title,
                    format: .txt,
                    originalText: imported.original,
                    cursor: 0,
                    total: 1,
                    sections: [DocumentSection(index: 0, title: title)],
                    missingPages: [],
                    sourceName: sourceName,
                    sourceRelativePath: relativePath,
                    context: context
                )
                await progress(update(job, completed: 0, state: .importing, error: nil))
                try Task.checkCancellation()
                try await persist(
                    job: job,
                    seeds: imported.paragraphs,
                    sectionTitlesByIndex: job.sectionTitlesByIndex,
                    cursor: 1,
                    state: .ready,
                    context: context
                )
                await progress(update(job, completed: 1, state: .ready, error: nil))
                return documentID

            case .pdf:
                let job = try await makePDFJob(
                    id: documentID,
                    sourceName: sourceName,
                    sourceRelativePath: relativePath,
                    storedURL: storedURL,
                    context: context
                )
                await progress(update(job, completed: job.cursor, state: job.cursor == 0 ? .importing : .partial, error: nil))
                try await runPDF(job: job, storedURL: storedURL, batchSize: batchSize, context: context, progress: progress)
                return documentID

            case .epub:
                let session = try await EPUBExtractionSession.open(
                    at: storedURL,
                    fallbackTitle: Self.displayTitle(for: sourceName)
                )
                defer { session.close() }
                let job = try await createJob(
                    id: documentID,
                    title: session.title,
                    format: .epub,
                    originalText: "",
                    cursor: 0,
                    total: session.readingOrderCount,
                    sections: session.sections,
                    missingPages: [],
                    sourceName: sourceName,
                    sourceRelativePath: relativePath,
                    context: context
                )
                await progress(update(job, completed: 0, state: .importing, error: nil))
                try await runEPUB(
                    job: job,
                    session: session,
                    context: context,
                    progress: progress
                )
                return documentID
            }
        } catch {
            let created = (try? await documentExists(documentID, context: context)) ?? false
            if !created {
                DocumentStorage.deleteSource(relativePath: relativePath)
                DocumentStorage.deleteImages(documentID: documentID)
            }
            if isCancellation(error) {
                try? await mark(documentID: documentID, state: .partial, error: DocumentImporter.ImportError.cancelled.localizedDescription, context: context)
            } else {
                try? await mark(documentID: documentID, state: .failed, error: error.localizedDescription, context: context)
            }
            throw error
        }
    }

    static func resume(
        documentID: UUID,
        into context: NSManagedObjectContext,
        batchSize: Int = 5,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws {
        let trace = OSSignpostID(log: timing)
        os_signpost(.begin, log: timing, name: "Resume import", signpostID: trace)
        defer { os_signpost(.end, log: timing, name: "Resume import", signpostID: trace) }
        guard let job = try await loadJob(documentID: documentID, context: context) else {
            throw DocumentImporter.ImportError.missingSource
        }
        guard let storedURL = job.sourceURL else {
            try? await mark(documentID: documentID, state: .failed, error: DocumentImporter.ImportError.missingSource.localizedDescription, context: context)
            throw DocumentImporter.ImportError.missingSource
        }

        do {
            try Task.checkCancellation()
            switch job.format {
            case .txt:
                if job.cursor < job.total {
                    let imported = try DocumentImporter.read(storedURL)
                    try Task.checkCancellation()
                    try await persist(
                        job: job,
                        seeds: imported.paragraphs,
                        sectionTitlesByIndex: job.sectionTitlesByIndex,
                        cursor: job.total,
                        state: .ready,
                        context: context
                    )
                } else {
                    try await mark(documentID: documentID, state: .ready, error: nil, context: context)
                }
                await progress(update(job, completed: job.total, state: .ready, error: nil))
            case .pdf:
                await progress(update(job, completed: job.cursor, state: .importing, error: nil))
                try await runPDF(job: job, storedURL: storedURL, batchSize: batchSize, context: context, progress: progress)
            case .epub:
                let session = try await EPUBExtractionSession.open(
                    at: storedURL,
                    fallbackTitle: job.title
                )
                defer { session.close() }
                var job = job
                if session.readingOrderCount > job.total {
                    job.total = session.readingOrderCount
                }
                await progress(update(job, completed: job.cursor, state: .importing, error: nil))
                try await runEPUB(job: job, session: session, context: context, progress: progress)
                let paragraphCount = try await fetchParagraphCount(documentID: documentID, context: context)
                if paragraphCount == 0 {
                    throw DocumentImporter.ImportError.missingTextEPUB
                }
            }
        } catch {
            if isCancellation(error) {
                try? await mark(documentID: documentID, state: .partial, error: DocumentImporter.ImportError.cancelled.localizedDescription, context: context)
            } else {
                try? await mark(documentID: documentID, state: .failed, error: error.localizedDescription, context: context)
            }
            throw error
        }
    }

    // MARK: - PDF

    private static func makePDFJob(
        id: UUID,
        sourceName: String,
        sourceRelativePath: String,
        storedURL: URL,
        context: NSManagedObjectContext
    ) async throws -> Job {
        guard let pdf = PDFDocument(url: storedURL) else {
            throw DocumentImporter.ImportError.invalidPDF
        }
        guard !pdf.isLocked else {
            throw DocumentImporter.ImportError.lockedPDF
        }
        let title = Self.displayTitle(for: sourceName)
        let sections = (0..<pdf.pageCount).map { DocumentSection(index: $0, title: "Página \($0 + 1)") }
        return try await createJob(
            id: id,
            title: title,
            format: .pdf,
            originalText: "",
            cursor: 0,
            total: pdf.pageCount,
            sections: sections,
            missingPages: [],
            sourceName: sourceName,
            sourceRelativePath: sourceRelativePath,
            context: context
        )
    }

    private static func runPDF(
        job: Job,
        storedURL: URL,
        batchSize: Int,
        context: NSManagedObjectContext,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws {
        guard let pdf = PDFDocument(url: storedURL) else {
            throw DocumentImporter.ImportError.invalidPDF
        }
        guard !pdf.isLocked else {
            throw DocumentImporter.ImportError.lockedPDF
        }

        var job = job
        job.total = min(job.total == 0 ? pdf.pageCount : job.total, pdf.pageCount)
        let pageCount = job.total
        guard job.cursor < pageCount else {
            try await finish(job: job, context: context, progress: progress)
            return
        }

        let sectionTitlesByIndex = job.sectionTitlesByIndex
        while job.cursor < pageCount {
            if Task.isCancelled { throw CancellationError() }
            let upper = min(job.cursor + max(1, batchSize), pageCount)
            var seeds: [ImportedParagraph] = []
            var missing = Set(job.missingPages)

            for pageIndex in job.cursor..<upper {
                if Task.isCancelled { throw CancellationError() }
                let texts = DocumentImporter.paragraphsOnPage(pdf, pageIndex: pageIndex)
                if texts.isEmpty {
                    missing.insert(pageIndex)
                } else {
                    missing.remove(pageIndex)
                    for (order, text) in texts.enumerated() {
                        seeds.append(ImportedParagraph(
                            text: text,
                            sectionIndex: pageIndex,
                            orderInSection: order,
                            kind: .body
                        ))
                    }
                }
            }

            job.missingPages = missing.sorted()
            let next = upper
            try await persist(
                job: job,
                seeds: seeds,
                sectionTitlesByIndex: sectionTitlesByIndex,
                cursor: next,
                state: next >= pageCount ? .ready : .importing,
                context: context
            )
            job.cursor = next
            await progress(update(
                job,
                completed: next,
                state: next >= pageCount ? .ready : .importing,
                error: nil
            ))
        }

        try await finish(job: job, context: context, progress: progress)
    }

    // MARK: - EPUB

    private static func runEPUB(
        job: Job,
        session: EPUBExtractionSession,
        context: NSManagedObjectContext,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws {
        var job = job
        job.total = session.readingOrderCount
        guard job.cursor < job.total else {
            try await finish(job: job, context: context, progress: progress)
            return
        }

        let sectionOffsets = Dictionary(
            job.sections.enumerated().map { ($0.element.index, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        while job.cursor < job.total {
            if Task.isCancelled { throw CancellationError() }
            let index = job.cursor
            let sectionOffset = sectionOffsets[index]
            let fallbackTitle = sectionOffset.map { job.sections[$0].title }
            let result = try await session.extractSection(at: index, documentID: job.id)
            let extractedTitle = result.heading?.trimmingCharacters(in: .whitespacesAndNewlines)
            let currentTitle = session.sectionTitle(at: index, fallback: fallbackTitle)
            var title = currentTitle

            if let extractedTitle, !extractedTitle.isEmpty, currentTitle.hasPrefix("Sección ") {
                if let sectionOffset {
                    job.sections[sectionOffset] = DocumentSection(index: index, title: extractedTitle)
                    title = extractedTitle
                }
            }

            let next = index + 1
            try await persist(
                job: job,
                seeds: result.paragraphs,
                sectionTitle: title,
                cursor: next,
                state: next >= job.total ? .ready : .importing,
                context: context
            )
            job.cursor = next
            await progress(update(
                job,
                completed: next,
                state: next >= job.total ? .ready : .importing,
                error: nil
            ))
        }

        let paragraphCount = try await fetchParagraphCount(documentID: job.id, context: context)
        if paragraphCount == 0 {
            throw DocumentImporter.ImportError.missingTextEPUB
        }
        try await finish(job: job, context: context, progress: progress)
    }

    // MARK: - Persistence helpers

    private static func createJob(
        id: UUID,
        title: String,
        format: ReadingFormat,
        originalText: String,
        cursor: Int,
        total: Int,
        sections: [DocumentSection],
        missingPages: [Int],
        sourceName: String,
        sourceRelativePath: String,
        context: NSManagedObjectContext
    ) async throws -> Job {
        let sectionsData = try? JSONEncoder().encode(sections)
        let missingData = missingPages.isEmpty ? nil : try? JSONEncoder().encode(missingPages)
        try await context.perform {
            let document = ReadingDocument(context: context)
            document.id = id
            document.title = title
            document.importedAt = .now
            document.originalText = originalText
            document.formatRaw = format.rawValue
            document.sourceFileName = sourceName
            document.sourceRelativePath = sourceRelativePath
            document.importStateRaw = ImportState.importing.rawValue
            document.importCursor = Int64(cursor)
            document.importTotal = Int64(total)
            document.importError = nil
            document.paragraphCount = 0
            document.sectionsData = sectionsData
            document.missingPagesData = missingData
            try context.save()
        }
        return Job(
            id: id,
            title: title,
            format: format,
            cursor: cursor,
            total: total,
            sections: sections,
            missingPages: missingPages,
            sourceRelativePath: sourceRelativePath
        )
    }

    private static func persist(
        job: Job,
        seeds: [ImportedParagraph],
        sectionTitle: String? = nil,
        sectionTitlesByIndex: [Int: String] = [:],
        cursor: Int,
        state: ImportState,
        context: NSManagedObjectContext
    ) async throws {
        let trace = OSSignpostID(log: timing)
        os_signpost(.begin, log: timing, name: "Save import batch", signpostID: trace)
        defer { os_signpost(.end, log: timing, name: "Save import batch", signpostID: trace) }
        let sectionsData = try? JSONEncoder().encode(job.sections)
        let missingData = job.missingPages.isEmpty ? nil : try? JSONEncoder().encode(job.missingPages)
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", job.id as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else {
                throw DocumentImporter.ImportError.missingSource
            }

            let maxRequest = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
            maxRequest.predicate = NSPredicate(format: "document == %@", document)
            maxRequest.sortDescriptors = [NSSortDescriptor(key: "position", ascending: false)]
            maxRequest.fetchLimit = 1
            var nextPosition = try (context.fetch(maxRequest).first?.position ?? -1) + 1

            for seed in seeds {
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = StableIdentifier.make(
                    documentID: job.id,
                    key: "section/\(seed.sectionIndex)/paragraph/\(seed.orderInSection)"
                )
                paragraph.position = nextPosition
                paragraph.text = seed.text
                paragraph.sectionIndex = Int64(seed.sectionIndex)
                paragraph.orderInSection = Int64(seed.orderInSection)
                paragraph.sectionTitle = sectionTitle ?? sectionTitlesByIndex[seed.sectionIndex]
                paragraph.kindRaw = seed.kind.rawValue
                paragraph.document = document
                nextPosition += 1
            }

            let firstContentBatch = document.paragraphCount == 0 && !seeds.isEmpty
            document.paragraphCount += Int64(seeds.count)
            document.importCursor = Int64(cursor)
            document.importTotal = Int64(job.total)
            document.importStateRaw = state.rawValue
            document.importError = state == .failed ? document.importError : nil
            document.sectionsData = sectionsData
            document.missingPagesData = missingData
            try context.save()
            if firstContentBatch {
                os_signpost(.event, log: timing, name: "First import content saved")
            }
        }
    }

    private static func finish(
        job: Job,
        context: NSManagedObjectContext,
        progress: @escaping @Sendable (ImportUpdate) async -> Void
    ) async throws {
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", job.id as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else {
                throw DocumentImporter.ImportError.missingSource
            }
            document.importCursor = Int64(job.total)
            document.importTotal = Int64(job.total)
            document.importStateRaw = ImportState.ready.rawValue
            document.importError = nil
            document.sectionsData = try? JSONEncoder().encode(job.sections)
            document.missingPagesData = job.missingPages.isEmpty ? nil : try? JSONEncoder().encode(job.missingPages)
            try context.save()
        }
        await progress(update(job, completed: job.total, state: .ready, error: nil))
    }

    private static func mark(
        documentID: UUID,
        state: ImportState,
        error: String?,
        context: NSManagedObjectContext
    ) async throws {
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else { return }
            document.importStateRaw = state.rawValue
            document.importError = error
            try context.save()
        }
    }

    private static func loadJob(documentID: UUID, context: NSManagedObjectContext) async throws -> Job? {
        let snapshot = try await context.perform { () -> (String, String, String, Int64, Int64, Data?, Data?, String?)? in
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            guard let document = try context.fetch(request).first else { return nil }
            return (
                document.title,
                document.formatRaw ?? ReadingFormat.txt.rawValue,
                document.sourceRelativePath ?? "",
                document.importCursor,
                document.importTotal,
                document.sectionsData,
                document.missingPagesData,
                document.importError
            )
        }
        guard let snapshot else { return nil }
        let (title, formatRaw, relativePath, cursor, total, sectionsData, missingData, _) = snapshot
        guard !relativePath.isEmpty else { return nil }
        let format = ReadingFormat(rawValue: formatRaw) ?? .txt
        let sections = sectionsData.flatMap { try? JSONDecoder().decode([DocumentSection].self, from: $0) } ?? []
        let missing = missingData.flatMap { try? JSONDecoder().decode([Int].self, from: $0) } ?? []
        return Job(
            id: documentID,
            title: title,
            format: format,
            cursor: Int(cursor),
            total: Int(total),
            sections: sections,
            missingPages: missing,
            sourceRelativePath: relativePath
        )
    }

    private static func displayTitle(for fileName: String) -> String {
        let name = (fileName as NSString).deletingPathExtension
        return name.isEmpty ? fileName : name
    }

    private static func documentExists(_ documentID: UUID, context: NSManagedObjectContext) async throws -> Bool {
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            return try !context.fetch(request).isEmpty
        }
    }

    private static func fetchParagraphCount(documentID: UUID, context: NSManagedObjectContext) async throws -> Int64 {
        try await context.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            return try context.fetch(request).first?.paragraphCount ?? 0
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let importError = error as? DocumentImporter.ImportError {
            return importError == .cancelled
        }
        return false
    }

    private static func update(_ job: Job, completed: Int, state: ImportState, error: String?) -> ImportUpdate {
        ImportUpdate(
            documentID: job.id,
            title: job.title,
            completed: completed,
            total: job.total,
            state: state,
            error: error
        )
    }
}

