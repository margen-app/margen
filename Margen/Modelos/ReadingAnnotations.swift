import CoreData
import Foundation
import NaturalLanguage

/// Local store for reader-placed bookmarks and annotations (highlights and
/// notes). Everything persists in Core Data against stable source identity:
/// the document, the paragraph UUID, the section, and a UTF-16 range inside
/// the parent paragraph, plus the quoted source text for validation.
///
/// Imported text is never modified. A mark that no longer matches its
/// paragraph (for example after an OCR batch replaces page text) is surfaced
/// as stale instead of silently pointing at different characters.
@MainActor
final class AnnotationsStore: ObservableObject {
    @Published private(set) var bookmarksByDocument: [UUID: [ReaderBookmark]] = [:]
    @Published private(set) var annotationsByParagraph: [UUID: [ReaderAnnotation]] = [:]
    private var documentID: UUID?
    private weak var context: NSManagedObjectContext?

    func start(context: NSManagedObjectContext, documentID: UUID) {
        self.context = context
        self.documentID = documentID
        refresh()
    }

    func refresh() {
        guard let context, let documentID else { return }
        let bookmarkRequest = NSFetchRequest<ReaderBookmark>(entityName: "ReaderBookmark")
        bookmarkRequest.predicate = NSPredicate(format: "document.id == %@", documentID as CVarArg)
        bookmarkRequest.sortDescriptors = [
            NSSortDescriptor(key: "sectionIndex", ascending: true),
            NSSortDescriptor(key: "createdAt", ascending: true),
        ]
        let bookmarks = (try? context.fetch(bookmarkRequest)) ?? []

        let documentRequest = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        documentRequest.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
        documentRequest.fetchLimit = 1
        var annotations: [ReaderAnnotation] = []
        if let document = try? context.fetch(documentRequest).first {
            annotations = document.annotations.sorted { $0.createdAt < $1.createdAt }
        }

        bookmarksByDocument[documentID] = bookmarks
        var byParagraph: [UUID: [ReaderAnnotation]] = [:]
        for annotation in annotations {
            byParagraph[annotation.paragraphID, default: []].append(annotation)
        }
        annotationsByParagraph = byParagraph
    }

    // MARK: - Bookmarks

    /// Adds a bookmark for the block the reader is on. Returns nil when the
    /// exact location was already bookmarked; the reader sees "Quitar
    /// marcador" instead of a duplicate.
    @discardableResult
    func addBookmark(
        document: ReadingDocument,
        sectionIndex: Int,
        sectionTitle: String?,
        paragraphID: UUID,
        blockIndex: Int,
        label: String?,
        at date: Date = .now
    ) throws -> ReaderBookmark? {
        guard let context else { return nil }
        let request = NSFetchRequest<ReaderBookmark>(entityName: "ReaderBookmark")
        request.predicate = NSPredicate(
            format: "document == %@ AND paragraphID == %@ AND blockIndex == %lld",
            document,
            paragraphID as CVarArg,
            Int64(blockIndex)
        )
        request.fetchLimit = 1
        if (try? context.fetch(request).first) != nil { return nil }

        let bookmark = ReaderBookmark(context: context)
        bookmark.id = UUID()
        bookmark.createdAt = date
        bookmark.sectionIndex = Int64(sectionIndex)
        bookmark.sectionTitle = sectionTitle
        bookmark.paragraphID = paragraphID
        bookmark.blockIndex = Int64(blockIndex)
        bookmark.label = label
        bookmark.document = document
        try context.save()
        refresh()
        return bookmark
    }

    /// Removes the bookmark at this exact location, if present. Returns true
    /// when one was removed.
    @discardableResult
    func removeBookmark(
        document: ReadingDocument,
        paragraphID: UUID,
        blockIndex: Int
    ) -> Bool {
        guard let context else { return false }
        let request = NSFetchRequest<ReaderBookmark>(entityName: "ReaderBookmark")
        request.predicate = NSPredicate(
            format: "document == %@ AND paragraphID == %@ AND blockIndex == %lld",
            document,
            paragraphID as CVarArg,
            Int64(blockIndex)
        )
        guard let bookmark = try? context.fetch(request).first else { return false }
        context.delete(bookmark)
        do {
            try context.save()
        } catch {
            context.refresh(bookmark, mergeChanges: false)
            return false
        }
        refresh()
        return true
    }

    func isBookmarked(paragraphID: UUID, blockIndex: Int) -> Bool {
        guard let documentID else { return false }
        return bookmarksByDocument[documentID]?.contains {
            $0.paragraphID == paragraphID && $0.blockIndex == Int64(blockIndex)
        } ?? false
    }

    // MARK: - Highlights and notes

    /// Saves a highlight (and optional note) over an exact paragraph range.
    /// The quoted source text is stored for validation; the range is clamped
    /// to the paragraph and never crosses its bounds.
    @discardableResult
    func addAnnotation(
        document: ReadingDocument,
        paragraphID: UUID,
        sectionIndex: Int,
        paragraphText: String,
        range: NSRange,
        note: String?,
        at date: Date = .now
    ) throws -> ReaderAnnotation? {
        guard let context else { return nil }
        let length = paragraphText.utf16.count
        let location = max(0, min(range.location, length))
        let bounded = NSRange(location: location, length: max(0, min(range.length, length - location)))
        guard bounded.length > 0,
              let quoted = Range(bounded, in: paragraphText).map({ String(paragraphText[$0]) })
        else { return nil }

        let annotation = ReaderAnnotation(context: context)
        annotation.id = UUID()
        annotation.createdAt = date
        annotation.updatedAt = date
        annotation.sectionIndex = Int64(sectionIndex)
        annotation.paragraphID = paragraphID
        annotation.rangeLocation = Int64(bounded.location)
        annotation.rangeLength = Int64(bounded.length)
        annotation.quotedText = quoted
        annotation.noteText = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        if annotation.noteText?.isEmpty == true { annotation.noteText = nil }
        annotation.document = document
        try context.save()
        refresh()
        return annotation
    }

    /// Removes annotations of one paragraph that overlap the selection, so a
    /// re-highlight replaces the mark it covers instead of stacking.
    func removeAnnotations(
        document: ReadingDocument,
        paragraphID: UUID,
        overlapping range: NSRange
    ) {
        guard let context else { return }
        let request = NSFetchRequest<ReaderAnnotation>(entityName: "ReaderAnnotation")
        request.predicate = NSPredicate(
            format: "document == %@ AND paragraphID == %@",
            document,
            paragraphID as CVarArg
        )
        let matches = (try? context.fetch(request))?.filter { annotation in
            let mark = annotation.paragraphRange
            return NSIntersectionRange(mark, range).length > 0
        } ?? []
        guard !matches.isEmpty else { return }
        matches.forEach { context.delete($0) }
        try? context.save()
        refresh()
    }

    func remove(_ annotation: ReaderAnnotation) throws {
        guard let context, annotation.managedObjectContext === context, !annotation.isDeleted
        else { throw CocoaError(.managedObjectReferentialIntegrity) }
        context.delete(annotation)
        do {
            try context.save()
        } catch {
            context.refresh(annotation, mergeChanges: false)
            throw error
        }
        refresh()
    }

    func updateNote(_ annotation: ReaderAnnotation, note: String) throws {
        guard let context, annotation.managedObjectContext === context, !annotation.isDeleted
        else { throw CocoaError(.managedObjectReferentialIntegrity) }
        let previousText = annotation.noteText
        let previousDate = annotation.updatedAt
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        annotation.noteText = trimmed.isEmpty ? nil : trimmed
        annotation.updatedAt = .now
        do {
            try context.save()
        } catch {
            annotation.noteText = previousText
            annotation.updatedAt = previousDate
            throw error
        }
        refresh()
    }

    /// Block-local ranges of the paragraph's annotations that intersect the
    /// block, in paragraph space minus the block start. Empty when none.
    ///
    /// Before rendering, each mark's saved `quotedText` is validated against
    /// the current characters at its saved range. A mark whose quote no
    /// longer matches (the source changed, for example after an OCR batch)
    /// is stale: it stays out of the rendering instead of re-attaching
    /// itself to unrelated characters.
    func localRanges(forParagraph paragraphID: UUID, block: ReadingBlock, paragraphText: String) -> [NSRange] {
        let annotations = annotationsByParagraph[paragraphID] ?? []
        let blockRange = NSRange(
            location: block.startUTF16,
            length: block.endUTF16 - block.startUTF16
        )
        return annotations.compactMap { annotation in
            guard !isStale(annotation, paragraphText: paragraphText) else { return nil }
            let intersection = NSIntersectionRange(annotation.paragraphRange, blockRange)
            guard intersection.length > 0 else { return nil }
            return NSRange(
                location: intersection.location - block.startUTF16,
                length: intersection.length
            )
        }
    }

    /// True when the mark's saved quote no longer matches the current
    /// characters at its saved range. Such a mark is hidden from rendering
    /// so it can never sit over text it was not made on.
    func isStale(_ annotation: ReaderAnnotation, paragraphText: String) -> Bool {
        let range = annotation.paragraphRange
        guard range.length > 0,
              let current = Range(range, in: paragraphText).map({ String(paragraphText[$0]) })
        else { return true }
        return current != annotation.quotedText
    }

    /// True when the selection overlaps at least one existing annotation.
    func hasAnnotation(
        inParagraph paragraphID: UUID,
        overlapping range: NSRange
    ) -> Bool {
        let annotations = annotationsByParagraph[paragraphID] ?? []
        return annotations.contains {
            NSIntersectionRange($0.paragraphRange, range).length > 0
        }
    }
}
