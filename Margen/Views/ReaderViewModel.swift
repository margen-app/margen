import Combine
import CoreData
import Foundation

/// Fetches the reader in bounded windows. A long book is never loaded as one
/// SwiftUI collection or one Core Data relationship traversal.
@MainActor
final class ReaderViewModel: ObservableObject {
    struct BlockScrollRequest: Equatable {
        let blockID: ReadingBlockID
        private let sequence = UUID()

        init(blockID: ReadingBlockID) {
            self.blockID = blockID
        }
    }

    private struct NarrationLookahead {
        let paragraphID: UUID
        let position: Int64
        let blocks: [ReadingBlock]
        let reachesParagraphEnd: Bool
    }

    static let windowSize = 40
    static let maxResident = 240

    @Published private(set) var document: ReadingDocument?
    @Published private(set) var paragraphs: [ReadingParagraph] = [] {
        didSet { residentDisplayItems = nil }
    }
    @Published private(set) var sections: [DocumentSection] = []
    /// Parent paragraph anchor: the saved position, section context, Repaso, and
    /// citations keep using it. It is updated by scroll and by block paging.
    @Published var currentParagraphID: UUID?
    /// Display cursor for the visible block. It always belongs to
    /// `currentParagraphID`; one setter keeps both from drifting apart.
    @Published private(set) var currentBlockID: ReadingBlockID?
    @Published private(set) var blockScrollRequest: BlockScrollRequest?
    @Published private(set) var isLoading = false
    @Published private(set) var hasMoreAfter = false
    @Published private(set) var hasMoreBefore = false
    @Published private(set) var tailVersion = 0
    @Published private(set) var errorMessage: String?

    private weak var context: NSManagedObjectContext?
    private var documentID: UUID?
    private var hasStarted = false
    private var knownMissingPages: Set<Int> = []
    private var blocksByParagraph: [UUID: [ReadingBlock]] = [:]
    private var residentDisplayItems: [ReaderDisplayItem]?
    private var narrationLookahead: NarrationLookahead?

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

        let target = initialParagraphID ?? document.resumableParagraphID
        if let target, let paragraph = fetchParagraph(context: context, id: target, document: document) {
            currentParagraphID = target
            loadWindow(around: paragraph, context: context, document: document)
        } else {
            loadFirstWindow(context: context, document: document)
        }
        if sections.isEmpty {
            deriveSections()
        }
        syncBlockCursor()
        requestScrollToCurrentBlock()
    }

    /// Segments one loaded paragraph for display. Only paragraphs already in the
    /// reader window are segmented, and results are cached per stable parent ID.
    /// Image paragraphs hold a stored path, not readable text, so they stay one
    /// unsegmented block.
    func displayBlocks(for paragraph: ReadingParagraph) -> [ReadingBlock] {
        if let cached = blocksByParagraph[paragraph.id] { return cached }
        let blocks = makeDisplayBlocks(for: paragraph)
        blocksByParagraph[paragraph.id] = blocks
        return blocks
    }

    private func makeDisplayBlocks(for paragraph: ReadingParagraph) -> [ReadingBlock] {
        if paragraph.kind == .image {
            return [ReadingBlock(
                paragraphID: paragraph.id,
                index: 0,
                startUTF16: 0,
                endUTF16: paragraph.text.utf16.count,
                text: paragraph.text
            )]
        }
        return ReadingBlockSegmenter.blocks(for: paragraph.text, paragraphID: paragraph.id)
    }

    /// One resident block together with its paragraph kind, in reading order.
    /// The page layout consumes this flat list.
    func displayItems() -> [ReaderDisplayItem] {
        if let residentDisplayItems { return residentDisplayItems }
        let items = paragraphs.flatMap { paragraph in
            let kind = paragraph.kind
            return displayBlocks(for: paragraph).map { ReaderDisplayItem(block: $0, kind: kind) }
        }
        residentDisplayItems = items
        return items
    }

    /// Audio follows the document order independently of the visible and saved position.
    func firstNarratableBlock(atOrAfter id: ReadingBlockID) async throws -> ReadingBlock? {
        narrationLookahead = nil
        return try await narratableBlock(relativeTo: id, includingAnchor: true)
    }

    func nextNarratableBlock(after id: ReadingBlockID) async throws -> ReadingBlock? {
        try await narratableBlock(relativeTo: id, includingAnchor: false)
    }

    /// Re-anchors the visible scroll on the current block, for example after
    /// switching from the paginated mode back to the scroll mode.
    func revealCurrentBlock() {
        requestScrollToCurrentBlock()
    }

    func didScroll(to id: UUID) {
        guard let blockID = currentBlockID?.paragraphID == id ? currentBlockID : firstBlockID(in: id)
        else { return }
        didScroll(to: blockID)
    }

    func didScroll(to blockID: ReadingBlockID) {
        guard let paragraph = paragraphs.first(where: { $0.id == blockID.paragraphID }),
              displayBlocks(for: paragraph).indices.contains(blockID.index) else { return }
        if currentBlockID != blockID { currentBlockID = blockID }
        if currentParagraphID != blockID.paragraphID { currentParagraphID = blockID.paragraphID }
        saveCurrentPosition()
    }

    // MARK: - Block paging

    var canMoveToPreviousBlock: Bool {
        guard let currentBlockID,
              paragraphs.contains(where: { $0.id == currentBlockID.paragraphID })
        else { return false }
        return previousBlockID(before: currentBlockID) != nil || hasMoreBefore
    }

    var canMoveToNextBlock: Bool {
        guard let currentBlockID,
              paragraphs.contains(where: { $0.id == currentBlockID.paragraphID })
        else { return false }
        return nextBlockID(after: currentBlockID) != nil || hasMoreAfter
    }

    /// Moves one displayed block forward, loading the next bounded window when
    /// the resident window ends. The originating paragraph stays resident.
    func moveToNextBlock() {
        guard let current = currentBlockID else { return }
        if let next = nextBlockID(after: current) {
            selectBlock(next)
            return
        }
        guard hasMoreAfter else { return }
        loadMoreAfter()
        if let next = nextBlockID(after: current) {
            selectBlock(next)
        }
    }

    /// Moves one displayed block back, loading the previous bounded window when
    /// the resident window begins. The originating paragraph stays resident.
    func moveToPreviousBlock() {
        guard let current = currentBlockID else { return }
        if let previous = previousBlockID(before: current) {
            selectBlock(previous)
            return
        }
        guard hasMoreBefore else { return }
        loadMoreBefore()
        if let previous = previousBlockID(before: current) {
            selectBlock(previous)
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
            trimFrontKeepingAnchor()
            pruneBlockCache()
            syncBlockCursor()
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
            trimBackKeepingAnchor()
            pruneBlockCache()
            syncBlockCursor()
            // Prepending shifts the layout; return to the same block instead of
            // letting the current fragment jump.
            requestScrollToCurrentBlock()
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
        focusParagraph(paragraph, context: context, document: document)
    }

    func jump(to paragraphID: UUID, allowForeign: Bool = false) {
        guard let context, let document else { return }
        guard let paragraph = fetchParagraph(context: context, id: paragraphID, document: document) else {
            errorMessage = allowForeign ? "Este párrafo no pertenece al documento." : "No se encontró el párrafo."
            return
        }
        focusParagraph(paragraph, context: context, document: document)
    }

    /// Jumps to an exact block inside a paragraph — a bookmark saved on a
    /// later fragment of a long paragraph reopens on that fragment, not on
    /// the paragraph's first block. An index that no longer exists (the
    /// source changed) falls back to the paragraph's first block.
    func jump(to paragraphID: UUID, blockIndex: Int) {
        guard let context, let document else { return }
        guard let paragraph = fetchParagraph(context: context, id: paragraphID, document: document) else {
            errorMessage = "No se encontró el párrafo."
            return
        }
        focusParagraph(paragraph, context: context, document: document, blockIndex: blockIndex)
    }

    /// Resolves a stored range in the original paragraph after an explicit jump.
    func jump(to paragraphID: UUID, utf16Offset: Int) {
        guard let context, let document else { return }
        guard let paragraph = fetchParagraph(context: context, id: paragraphID, document: document) else {
            errorMessage = "No se encontró el párrafo."
            return
        }
        let block = displayBlocks(for: paragraph).first {
            $0.startUTF16 <= utf16Offset && utf16Offset < $0.endUTF16
        }
        focusParagraph(paragraph, context: context, document: document, blockIndex: block?.index ?? 0)
    }

    func reloadDocument() {
        guard let context, let documentID else { return }
        guard let document = fetchDocument(context: context, id: documentID) else { return }
        self.document = document
        sections = document.sections
        // Books imported before persisted sections carry their section titles
        // only on the paragraphs; the derived fallback must survive every
        // reload instead of collapsing back to an empty index.
        if sections.isEmpty {
            deriveSections()
        }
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
        blocksByParagraph.removeAll()
        residentDisplayItems = nil
        narrationLookahead = nil
        syncBlockCursor()
        if recognizedPages { requestScrollToCurrentBlock() }
    }

    var currentSectionIndex: Int? {
        if let currentParagraphID,
           let paragraph = paragraphs.first(where: { $0.id == currentParagraphID }) {
            return Int(paragraph.sectionIndex)
        }
        return paragraphs.last.map { Int($0.sectionIndex) }
    }

    /// Compact section or page cue above the text. The document title already
    /// appears in the navigation bar, so a plain-text book shows no extra line.
    var sectionContextLabel: String? {
        guard let index = currentSectionIndex else { return nil }
        let title = sections.first { $0.index == index }?.title
        if format == .pdf {
            return title ?? "Página \(index + 1)"
        }
        guard let title, !title.isEmpty, title != document?.title else { return nil }
        return title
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

    private func narratableBlock(relativeTo id: ReadingBlockID, includingAnchor: Bool) async throws -> ReadingBlock? {
        try Task.checkCancellation()
        guard id.index >= 0, let context, let document else { return nil }
        let startIndex = includingAnchor || id.index == Int.max ? id.index : id.index + 1
        var position: Int64

        if let anchorIndex = paragraphs.firstIndex(where: { $0.id == id.paragraphID }) {
            for paragraph in paragraphs[anchorIndex...] {
                let start = paragraph.id == id.paragraphID ? startIndex : 0
                if let block = firstNarratableBlock(in: paragraph, startingAt: start, resident: true) {
                    return block
                }
            }
            guard hasMoreAfter, let last = paragraphs.last else { return nil }
            position = last.position
        } else {
            if let snapshot = narrationLookahead, snapshot.paragraphID == id.paragraphID,
               let first = snapshot.blocks.first, startIndex >= first.index {
                if let block = snapshot.blocks.first(where: { $0.index >= startIndex && Self.isNarratable($0) }) {
                    return block
                }
                if snapshot.reachesParagraphEnd {
                    return try await narratableBlock(after: snapshot.position, in: document, context: context)
                }
            }
            guard let anchor = fetchParagraph(context: context, id: id.paragraphID, document: document) else { return nil }
            if let block = firstNarratableBlock(in: anchor, startingAt: startIndex, resident: false) { return block }
            position = anchor.position
        }
        return try await narratableBlock(after: position, in: document, context: context)
    }

    private func narratableBlock(
        after initialPosition: Int64,
        in document: ReadingDocument,
        context: NSManagedObjectContext
    ) async throws -> ReadingBlock? {
        var position = initialPosition
        let request = paragraphRequest(document: document, ascending: true)
        request.fetchLimit = Self.windowSize
        while document.managedObjectContext === context, !document.isDeleted {
            try Task.checkCancellation()
            request.predicate = NSPredicate(
                format: "document == %@ AND position > %lld AND (kindRaw == nil OR kindRaw != %@)",
                document,
                position,
                ParagraphKind.image.rawValue
            )
            // Look ahead without extending the display window.
            let batch = try context.fetch(request)
            for paragraph in batch {
                if let block = firstNarratableBlock(in: paragraph, startingAt: 0, resident: false) {
                    return block
                }
            }
            guard batch.count == Self.windowSize, let last = batch.last else { return nil }
            position = last.position
            await Task.yield()
        }
        return nil
    }

    private func firstNarratableBlock(in paragraph: ReadingParagraph, startingAt index: Int, resident: Bool) -> ReadingBlock? {
        guard paragraph.kind != .image else { return nil }
        let blocks = resident ? displayBlocks(for: paragraph) : makeDisplayBlocks(for: paragraph)
        guard blocks.indices.contains(index),
              let block = blocks[index...].first(where: Self.isNarratable) else { return nil }
        if !resident {
            // Retain only the next few blocks, not the paragraph's full segmentation.
            let upper = min(block.index + Self.windowSize, blocks.endIndex)
            narrationLookahead = NarrationLookahead(
                paragraphID: paragraph.id,
                position: paragraph.position,
                blocks: Array(blocks[block.index..<upper]),
                reachesParagraphEnd: upper == blocks.endIndex
            )
        }
        return block
    }

    private static func isNarratable(_ block: ReadingBlock) -> Bool {
        block.text.contains { !$0.isWhitespace }
    }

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
            pruneBlockCache()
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
            pruneBlockCache()
            if let first = fetched.first {
                currentParagraphID = first.id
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

    private func trimFrontKeepingAnchor() {
        let overflow = paragraphs.count - Self.maxResident
        guard overflow > 0 else { return }
        var removable = overflow
        if let anchorID = currentBlockID?.paragraphID ?? currentParagraphID,
           let anchorIndex = paragraphs.firstIndex(where: { $0.id == anchorID }) {
            removable = min(removable, anchorIndex)
        }
        guard removable > 0 else { return }
        paragraphs.removeFirst(removable)
        hasMoreBefore = true
    }

    private func trimBackKeepingAnchor() {
        let overflow = paragraphs.count - Self.maxResident
        guard overflow > 0 else { return }
        var removable = overflow
        if let anchorID = currentBlockID?.paragraphID ?? currentParagraphID,
           let anchorIndex = paragraphs.firstIndex(where: { $0.id == anchorID }) {
            removable = min(removable, paragraphs.count - 1 - anchorIndex)
        }
        guard removable > 0 else { return }
        paragraphs.removeLast(removable)
        hasMoreAfter = true
    }

    /// Keeps the cursor on a real block after a window or import change. The
    /// first block of the anchor paragraph, or of the first resident paragraph,
    /// is the allowed fallback.
    private func syncBlockCursor() {
        if let blockID = currentBlockID,
           let paragraph = paragraphs.first(where: { $0.id == blockID.paragraphID }),
           blockID.index < displayBlocks(for: paragraph).count {
            return
        }
        if let currentParagraphID, let first = firstBlockID(in: currentParagraphID) {
            currentBlockID = first
            return
        }
        for paragraph in paragraphs {
            if let first = displayBlocks(for: paragraph).first {
                currentBlockID = first.id
                currentParagraphID = first.id.paragraphID
                return
            }
        }
        currentBlockID = nil
    }

    private func focusParagraph(
        _ paragraph: ReadingParagraph,
        context: NSManagedObjectContext,
        document: ReadingDocument,
        blockIndex: Int = 0
    ) {
        currentParagraphID = paragraph.id
        loadWindow(around: paragraph, context: context, document: document)
        let blocks = displayBlocks(for: paragraph)
        if blocks.indices.contains(blockIndex) {
            currentBlockID = blocks[blockIndex].id
        } else {
            currentBlockID = blocks.first?.id
        }
        requestScrollToCurrentBlock()
    }

    private func selectBlock(_ id: ReadingBlockID) {
        didScroll(to: id)
        requestScrollToCurrentBlock()
    }

    private func requestScrollToCurrentBlock() {
        guard let currentBlockID else { return }
        blockScrollRequest = BlockScrollRequest(blockID: currentBlockID)
    }

    private func saveCurrentPosition() {
        guard let document, let currentParagraphID else { return }
        do {
            try document.savePosition(currentParagraphID)
        } catch {
            errorMessage = "No se pudo guardar el avance. \(error.localizedDescription)"
        }
    }

    private func firstBlockID(in paragraphID: UUID) -> ReadingBlockID? {
        guard let paragraph = paragraphs.first(where: { $0.id == paragraphID }) else { return nil }
        return displayBlocks(for: paragraph).first?.id
    }

    private func nextBlockID(after id: ReadingBlockID) -> ReadingBlockID? {
        guard let start = paragraphs.firstIndex(where: { $0.id == id.paragraphID }) else { return nil }
        let blocks = displayBlocks(for: paragraphs[start])
        if id.index + 1 < blocks.count {
            return blocks[id.index + 1].id
        }
        for paragraph in paragraphs.dropFirst(start + 1) {
            if let first = displayBlocks(for: paragraph).first { return first.id }
        }
        return nil
    }

    private func previousBlockID(before id: ReadingBlockID) -> ReadingBlockID? {
        guard let start = paragraphs.firstIndex(where: { $0.id == id.paragraphID }) else { return nil }
        let blocks = displayBlocks(for: paragraphs[start])
        if id.index > 0, id.index <= blocks.count {
            return blocks[id.index - 1].id
        }
        for paragraph in paragraphs[..<start].reversed() {
            if let last = displayBlocks(for: paragraph).last { return last.id }
        }
        return nil
    }

    /// Keeps the display cache within the current reader window.
    private func pruneBlockCache() {
        let ids = Set(paragraphs.map(\.id))
        blocksByParagraph = blocksByParagraph.filter { ids.contains($0.key) }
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
