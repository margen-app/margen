import Combine
import CoreData
import Foundation

/// Fetches the reader in bounded windows. A long book is never loaded as one
/// SwiftUI collection or one Core Data relationship traversal.
@MainActor
final class ReaderViewModel: ObservableObject {
    static let windowSize = 40
    static let maxResident = 240

    @Published private(set) var document: ReadingDocument?
    @Published private(set) var paragraphs: [ReadingParagraph] = []
    @Published private(set) var sections: [DocumentSection] = []
    @Published var currentParagraphID: UUID?
    @Published private(set) var scrollTarget: UUID?
    @Published private(set) var isLoading = false
    @Published private(set) var hasMoreAfter = false
    @Published private(set) var hasMoreBefore = false
    @Published private(set) var tailVersion = 0
    @Published private(set) var errorMessage: String?

    private weak var context: NSManagedObjectContext?
    private var documentID: UUID?
    private var hasStarted = false
    private var knownMissingPages: Set<Int> = []

    func start(
        context: NSManagedObjectContext,
        documentID: UUID,
        initialParagraphID: UUID? = nil
    ) {
        guard !hasStarted else { return }
        hasStarted = true
        self.context = context
        self.documentID = documentID
        isLoading = true
        defer { isLoading = false }

        guard let document = fetchDocument(context: context, id: documentID) else {
            errorMessage = "No se encontró el documento."
            return
        }
        self.document = document
        document.recordOpened()
        sections = document.sections
        knownMissingPages = Set(document.missingPages)

        let target = initialParagraphID
            ?? document.resumableParagraphID
            ?? firstParagraph(in: context, document: document)?.id
        if let target, let paragraph = fetchParagraph(context: context, id: target, document: document) {
            currentParagraphID = target
            scrollTarget = target
            loadWindow(around: paragraph, context: context, document: document)
        } else {
            loadFirstWindow(context: context, document: document)
        }
        if sections.isEmpty {
            deriveSections()
        }
    }

    func didScroll(to id: UUID) {
        // SwiftUI updates the binding before notifying the reader of the change.
        currentParagraphID = id
        guard let document else { return }
        do {
            try document.savePosition(id)
        } catch {
            errorMessage = "No se pudo guardar el avance. \(error.localizedDescription)"
        }
    }

    func loadMoreAfter() {
        guard !isLoading, hasMoreAfter, let context, let document else { return }
        guard let last = paragraphs.last else { return }
        let request = paragraphRequest(document: document, ascending: true)
        request.predicate = NSPredicate(format: "document == %@ AND position > %lld", document, last.position)
        request.fetchLimit = Self.windowSize + 1
        do {
            var fetched = try context.fetch(request)
            hasMoreAfter = fetched.count > Self.windowSize
            if fetched.count > Self.windowSize { fetched.removeLast() }
            paragraphs.append(contentsOf: fetched)
            trimFromFront()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadMoreBefore() {
        guard !isLoading, hasMoreBefore, let context, let document else { return }
        guard let first = paragraphs.first else { return }
        let request = paragraphRequest(document: document, ascending: false)
        request.predicate = NSPredicate(format: "document == %@ AND position < %lld", document, first.position)
        request.fetchLimit = Self.windowSize + 1
        do {
            var fetched = try context.fetch(request)
            hasMoreBefore = fetched.count > Self.windowSize
            if fetched.count > Self.windowSize { fetched.removeLast() }
            paragraphs.insert(contentsOf: fetched.reversed(), at: 0)
            trimFromBack()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func jump(to section: DocumentSection) {
        guard let context, let document else { return }
        let request = paragraphRequest(document: document, ascending: true)
        request.predicate = NSPredicate(format: "document == %@ AND sectionIndex == %lld", document, Int64(section.index))
        request.fetchLimit = 1
        guard let paragraph = try? context.fetch(request).first else {
            errorMessage = document.importState == .importing
                ? "Esa sección todavía se está importando."
                : "Esa sección no tiene texto disponible."
            return
        }
        currentParagraphID = paragraph.id
        scrollTarget = paragraph.id
        loadWindow(around: paragraph, context: context, document: document)
    }

    func jump(to paragraphID: UUID, allowForeign: Bool = false) {
        guard let context, let document else { return }
        guard let paragraph = fetchParagraph(context: context, id: paragraphID, document: document) else {
            errorMessage = allowForeign ? "Este párrafo no pertenece al documento." : "No se encontró el párrafo."
            return
        }
        currentParagraphID = paragraph.id
        scrollTarget = paragraph.id
        loadWindow(around: paragraph, context: context, document: document)
    }

    func reloadDocument() {
        guard let context, let documentID else { return }
        guard let document = fetchDocument(context: context, id: documentID) else { return }
        self.document = document
        sections = document.sections
        let missingPages = Set(document.missingPages)
        let recognizedPages = !knownMissingPages.isSubset(of: missingPages)
        knownMissingPages = missingPages
        if paragraphs.isEmpty, document.paragraphCount > 0 {
            loadFirstWindow(context: context, document: document)
        } else if recognizedPages, let anchorID = currentParagraphID ?? paragraphs.first?.id,
                  let anchor = fetchParagraph(context: context, id: anchorID, document: document) {
            loadWindow(around: anchor, context: context, document: document)
        } else if let last = paragraphs.last {
            let request = paragraphRequest(document: document, ascending: true)
            request.predicate = NSPredicate(
                format: "document == %@ AND position > %lld",
                document,
                last.position
            )
            request.fetchLimit = 1
            hasMoreAfter = (try? context.fetch(request).first) != nil
        }
        tailVersion += 1
    }

    var currentSectionIndex: Int? {
        if let currentParagraphID,
           let paragraph = paragraphs.first(where: { $0.id == currentParagraphID }) {
            return Int(paragraph.sectionIndex)
        }
        return paragraphs.last.map { Int($0.sectionIndex) }
    }

    var readSections: [DocumentSection] {
        guard let index = currentSectionIndex else { return [] }
        return sections.filter { $0.index <= index }
    }

    var sourceURL: URL? {
        document?.storedSourceURL
    }

    var format: ReadingFormat {
        document?.format ?? .txt
    }

    var isImporting: Bool {
        document?.importState == .importing
    }

    var missingPages: [Int] {
        document?.missingPages ?? []
    }

    func clearError() {
        errorMessage = nil
    }

    // MARK: - Private

    private func loadWindow(
        around target: ReadingParagraph,
        context: NSManagedObjectContext,
        document: ReadingDocument
    ) {
        let start = max(0, target.position - 10)
        let request = paragraphRequest(document: document, ascending: true)
        request.predicate = NSPredicate(format: "document == %@ AND position >= %lld", document, start)
        request.fetchLimit = Self.windowSize + 1
        do {
            var fetched = try context.fetch(request)
            hasMoreAfter = fetched.count > Self.windowSize
            if fetched.count > Self.windowSize { fetched.removeLast() }
            hasMoreBefore = start > 0
            paragraphs = fetched
            if sections.isEmpty { deriveSections() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadFirstWindow(context: NSManagedObjectContext, document: ReadingDocument) {
        let request = paragraphRequest(document: document, ascending: true)
        request.fetchLimit = Self.windowSize + 1
        do {
            var fetched = try context.fetch(request)
            hasMoreBefore = false
            hasMoreAfter = fetched.count > Self.windowSize
            if fetched.count > Self.windowSize { fetched.removeLast() }
            paragraphs = fetched
            if let first = fetched.first {
                currentParagraphID = first.id
                scrollTarget = first.id
            }
            if sections.isEmpty { deriveSections() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func fetchDocument(context: NSManagedObjectContext, id: UUID) -> ReadingDocument? {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    private func firstParagraph(in context: NSManagedObjectContext, document: ReadingDocument) -> ReadingParagraph? {
        let request = paragraphRequest(document: document, ascending: true)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    private func fetchParagraph(
        context: NSManagedObjectContext,
        id: UUID,
        document: ReadingDocument
    ) -> ReadingParagraph? {
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "id == %@ AND document == %@", id as CVarArg, document)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    private func paragraphRequest(
        document: ReadingDocument,
        ascending: Bool
    ) -> NSFetchRequest<ReadingParagraph> {
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "document == %@", document)
        request.sortDescriptors = [NSSortDescriptor(key: "position", ascending: ascending)]
        return request
    }

    private func trimFromFront() {
        guard paragraphs.count > Self.maxResident else { return }
        paragraphs.removeFirst(paragraphs.count - Self.maxResident)
        hasMoreBefore = true
    }

    private func trimFromBack() {
        guard paragraphs.count > Self.maxResident else { return }
        paragraphs.removeLast(paragraphs.count - Self.maxResident)
        hasMoreAfter = true
    }

    private func deriveSections() {
        var seen = Set<Int>()
        var result: [DocumentSection] = []
        for paragraph in paragraphs {
            let index = Int(paragraph.sectionIndex)
            guard seen.insert(index).inserted else { continue }
            result.append(DocumentSection(
                index: index,
                title: paragraph.sectionTitle ?? "Sección \(index + 1)"
            ))
        }
        sections = result.sorted { $0.index < $1.index }
    }
}
