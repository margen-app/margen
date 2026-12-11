import CoreData
import XCTest
@testable import Margen

final class ReaderNavigationTests: XCTestCase {
    func testShortParagraphStaysOnePiece() {
        let text = "Una oración breve."
        let paragraphID = UUID()
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: paragraphID)

        XCTAssertEqual(blocks.count, 1)
        let block = blocks[0]
        XCTAssertEqual(block.text, text)
        XCTAssertEqual(block.paragraphID, paragraphID)
        XCTAssertEqual(block.index, 0)
        XCTAssertEqual(block.startUTF16, 0)
        XCTAssertEqual(block.endUTF16, text.utf16.count)
        XCTAssertEqual(block.id, ReadingBlockID(paragraphID: paragraphID, index: 0))
    }

    func testEmptyParagraphHasNoDisplayPieces() {
        XCTAssertTrue(ReadingBlockSegmenter.blocks(for: "", paragraphID: UUID()).isEmpty)
    }

    func testLongParagraphBreaksAtSentenceEndingsAndReconstructs() {
        let text = String(repeating: "Esta es una oración de prueba. ", count: 40)
            .trimmingCharacters(in: .whitespaces)
        let paragraphID = UUID()
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: paragraphID)

        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertEqual(blocks.map(\.text).joined(), text)
        XCTAssertEqual(blocks.first?.startUTF16, 0)
        XCTAssertEqual(blocks.last?.endUTF16, text.utf16.count)
        XCTAssertEqual(blocks.map(\.index), Array(0..<blocks.count))
        XCTAssertEqual(Set(blocks.map(\.id)).count, blocks.count)

        for block in blocks {
            XCTAssertLessThanOrEqual(block.text.count, ReadingBlockSegmenter.defaultLimit)
            XCTAssertFalse(block.text.isEmpty)
        }
        for block in blocks.dropLast() {
            XCTAssertTrue(block.text.hasSuffix(". "), "Expected a sentence break: \(block.text.suffix(12))")
        }
        for (before, after) in zip(blocks, blocks.dropFirst()) {
            XCTAssertEqual(before.endUTF16, after.startUTF16)
        }
    }

    func testUnbrokenTextUsesGraphemeSafeFallback() {
        let text = String(repeating: "a", count: 1_000)
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: UUID(), limit: 100)

        XCTAssertEqual(blocks.count, 10)
        XCTAssertEqual(blocks.map(\.text).joined(), text)
        XCTAssertTrue(blocks.allSatisfy { $0.text.count == 100 })
        XCTAssertTrue(blocks.allSatisfy { $0.text.count <= 100 })
    }

    func testAccentedAndMultiScalarTextKeepsExactUTF16Ranges() {
        let text = String(repeating: "Café 👨‍👩‍👧‍👦 e\u{301} 🚀. ", count: 60)
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: UUID(), limit: 90)

        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertEqual(blocks.map(\.text).joined(), text)

        let units = Array(text.utf16)
        for block in blocks {
            XCTAssertEqual(block.endUTF16 - block.startUTF16, block.text.utf16.count)
            let slice = String(decoding: units[block.startUTF16..<block.endUTF16], as: UTF16.self)
            XCTAssertEqual(slice, block.text)
        }
    }

    func testUnbrokenMultiScalarTextDoesNotSplitGraphemes() {
        let family = "👨‍👩‍👧‍👦"
        let text = String(repeating: family, count: 40)
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: UUID(), limit: 10)

        XCTAssertEqual(blocks.count, 4)
        XCTAssertEqual(blocks.map(\.text).joined(), text)
        XCTAssertTrue(blocks.allSatisfy { $0.text.count == 10 })
    }

    func testWhitespaceFallbackKeepsEveryCharacter() {
        let text = String(repeating: "palabra\totra  línea\n", count: 120)
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: UUID(), limit: 80)

        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertEqual(blocks.map(\.text).joined(), text)
        XCTAssertTrue(blocks.allSatisfy { !$0.text.isEmpty })
        XCTAssertEqual(blocks.reduce(0) { $0 + $1.text.count }, text.count)
        XCTAssertEqual(blocks.reduce(0) { $0 + $1.text.utf16.count }, text.utf16.count)
    }

    func testExplicitLimitBoundsEveryPiece() {
        let text = String(repeating: "palabra ", count: 100)
        let blocks = ReadingBlockSegmenter.blocks(for: text, paragraphID: UUID(), limit: 37)

        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertTrue(blocks.allSatisfy { $0.text.count <= 37 })
        XCTAssertEqual(blocks.map(\.text).joined(), text)
    }

    func testRootTabsAreExactlyThree() {
        XCTAssertEqual(AppTab.allCases.count, 3)
        XCTAssertEqual(AppTab.allCases.map(\.title), ["Inicio", "Biblioteca", "Repaso"])
    }

    func testCitationRouteKeepsDocumentAndParagraph() {
        let documentID = UUID()
        let paragraphID = UUID()
        let question = ReviewQuestion(
            id: UUID(),
            prompt: "¿Qué idea aparece?",
            options: ["Una", "Otra"],
            correctIndex: 0,
            sourceParagraphID: paragraphID,
            sourceQuote: "idea",
            explanation: nil
        )

        XCTAssertEqual(
            RepasoRouting.citationRoute(documentID: documentID, question: question),
            .reader(documentID: documentID, paragraphID: paragraphID)
        )
        XCTAssertEqual(
            RepasoRouting.citationRoute(documentID: documentID, sourceParagraphID: paragraphID),
            .reader(documentID: documentID, paragraphID: paragraphID)
        )
    }

    @MainActor
    func testDisplayBlocksKeepTheSavedParentParagraphAnchor() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = "Texto largo"
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue

        let paragraph = ReadingParagraph(context: context)
        paragraph.id = UUID()
        paragraph.position = 0
        paragraph.sectionIndex = 0
        paragraph.orderInSection = 0
        paragraph.kindRaw = ParagraphKind.body.rawValue
        paragraph.text = String(repeating: "Una oración que no termina la lectura. ", count: 60)
        paragraph.document = document

        document.lastParagraphID = paragraph.id
        document.paragraphCount = 1
        try context.save()

        XCTAssertEqual(document.resumableParagraphID, paragraph.id)

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        XCTAssertEqual(model.currentParagraphID, paragraph.id)

        let blocks = model.displayBlocks(for: paragraph)
        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertEqual(blocks.map(\.text).joined(), paragraph.text)
        XCTAssertTrue(blocks.allSatisfy { $0.paragraphID == paragraph.id })
        XCTAssertEqual(model.displayBlocks(for: paragraph), blocks)

        model.didScroll(to: paragraph.id)
        let saved = try fetchDocument(in: context)
        XCTAssertEqual(saved.lastParagraphID, paragraph.id)
        XCTAssertEqual(saved.resumableParagraphID, paragraph.id)
    }

    // MARK: - Block paging

    @MainActor
    func testBlockPagerWalksWithinAGiantParagraphAndStopsAtBothEnds() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = makeDocument(in: context, title: "Párrafo gigante")
        let paragraph = addParagraph(
            to: document,
            position: 0,
            text: String(repeating: "Una oración larga para el lector. ", count: 80),
            in: context
        )
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)

        let blocks = model.displayBlocks(for: paragraph)
        XCTAssertGreaterThan(blocks.count, 3)
        XCTAssertEqual(model.currentBlockID, blocks.first?.id)
        XCTAssertEqual(model.currentParagraphID, paragraph.id)
        XCTAssertFalse(model.canMoveToPreviousBlock)

        var visited: [ReadingBlockID] = []
        while model.canMoveToNextBlock, visited.count <= blocks.count {
            model.moveToNextBlock()
            if let current = model.currentBlockID { visited.append(current) }
        }

        XCTAssertEqual(visited.count, blocks.count - 1)
        XCTAssertEqual(visited.map(\.index), Array(1..<blocks.count))
        XCTAssertTrue(visited.allSatisfy { $0.paragraphID == paragraph.id })
        // The parent anchor never left the paragraph, for sections and Repaso.
        XCTAssertEqual(model.currentParagraphID, paragraph.id)
        XCTAssertEqual(model.currentBlockID, blocks.last?.id)
        XCTAssertFalse(model.canMoveToNextBlock)

        while model.canMoveToPreviousBlock {
            model.moveToPreviousBlock()
        }
        XCTAssertEqual(model.currentBlockID, blocks.first?.id)
        XCTAssertEqual(model.currentParagraphID, paragraph.id)
        XCTAssertFalse(model.canMoveToPreviousBlock)

        let visibleIndex = blocks.count / 2
        model.didScroll(to: blocks[visibleIndex].id)
        XCTAssertEqual(model.currentBlockID, blocks[visibleIndex].id)
        model.moveToNextBlock()
        XCTAssertEqual(model.currentBlockID, blocks[visibleIndex + 1].id)
        XCTAssertEqual(model.currentParagraphID, paragraph.id)
    }

    @MainActor
    func testBlockPagerCrossesParagraphsAndPersistsTheParentAnchor() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = makeDocument(in: context, title: "Dos párrafos")
        let first = addParagraph(to: document, position: 0, text: "Primer párrafo breve.", in: context)
        let second = addParagraph(to: document, position: 1, text: "Segundo párrafo breve.", in: context)
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: first.id, index: 0))
        XCTAssertTrue(model.canMoveToNextBlock)

        model.moveToNextBlock()
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: second.id, index: 0))
        XCTAssertEqual(model.currentParagraphID, second.id)
        // Paging persists the same parent paragraph existing sections use.
        let afterForward = try fetchDocument(in: context)
        XCTAssertEqual(afterForward.lastParagraphID, second.id)
        XCTAssertFalse(model.canMoveToNextBlock)

        model.moveToPreviousBlock()
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: first.id, index: 0))
        XCTAssertEqual(model.currentParagraphID, first.id)
        let afterBack = try fetchDocument(in: context)
        XCTAssertEqual(afterBack.lastParagraphID, first.id)
        XCTAssertFalse(model.canMoveToPreviousBlock)
    }

    @MainActor
    func testBlockPagerCrossesWindowEdgesWithoutLosingTheCursor() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = makeDocument(in: context, title: "Libro largo")
        var paragraphs: [ReadingParagraph] = []
        for position in 0..<300 {
            paragraphs.append(addParagraph(
                to: document,
                position: Int64(position),
                text: "Párrafo número \(position + 1) del libro.",
                in: context
            ))
        }
        document.paragraphCount = 300
        try context.save()

        let model = ReaderViewModel()
        model.start(
            context: context,
            documentID: document.id,
            initialParagraphID: paragraphs[299].id
        )
        XCTAssertEqual(model.currentParagraphID, paragraphs[299].id)
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: paragraphs[299].id, index: 0))
        XCTAssertTrue(model.hasMoreBefore)
        XCTAssertFalse(model.hasMoreAfter)

        // Walk back through several bounded windows, both before and after a
        // trim. The visible block must always stay resident.
        for _ in 0..<260 {
            XCTAssertTrue(model.canMoveToPreviousBlock)
            let before = model.currentParagraphID
            model.moveToPreviousBlock()
            XCTAssertNotEqual(model.currentParagraphID, before)
            assertCursorIsResident(model)
        }
        XCTAssertEqual(model.currentParagraphID, paragraphs[39].id)
        XCTAssertLessThanOrEqual(model.paragraphs.count, ReaderViewModel.maxResident)
        XCTAssertTrue(model.hasMoreBefore)
        XCTAssertTrue(model.hasMoreAfter)

        // Walk forward again across the same edges to the real document end.
        for _ in 0..<260 {
            XCTAssertTrue(model.canMoveToNextBlock)
            model.moveToNextBlock()
            assertCursorIsResident(model)
        }
        XCTAssertEqual(model.currentParagraphID, paragraphs[299].id)
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: paragraphs[299].id, index: 0))
        XCTAssertFalse(model.canMoveToNextBlock)

        let saved = try fetchDocument(in: context)
        XCTAssertEqual(saved.lastParagraphID, paragraphs[299].id)
    }

    @MainActor
    func testSectionJumpMapsToAValidBlock() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = makeDocument(in: context, title: "Capítulos")
        addParagraph(to: document, position: 0, text: "Inicio.", sectionIndex: 0, in: context)
        let chapterStart = addParagraph(
            to: document,
            position: 1,
            text: "Empieza el capítulo dos.",
            sectionIndex: 1,
            in: context
        )
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        model.jump(to: DocumentSection(index: 1, title: "Capítulo dos"))

        XCTAssertEqual(model.currentParagraphID, chapterStart.id)
        XCTAssertEqual(model.currentBlockID, ReadingBlockID(paragraphID: chapterStart.id, index: 0))
    }

    // MARK: - Índice sections state

    @MainActor
    func testReloadDocumentKeepsDerivedSectionsForLegacyBooks() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        // A book imported before sections were persisted: its chapters exist
        // only as paragraph section titles, so the reader derives them.
        let document = makeDocument(in: context, title: "Libro previo")
        document.sectionsData = nil
        let first = addParagraph(to: document, position: 0, text: "Del capítulo uno.", sectionIndex: 0, in: context)
        first.sectionTitle = "Del capítulo uno."
        let second = addParagraph(to: document, position: 1, text: "Del capítulo dos.", sectionIndex: 1, in: context)
        second.sectionTitle = "Del capítulo dos."
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        XCTAssertEqual(
            model.sections.map(\.title),
            ["Del capítulo uno.", "Del capítulo dos."],
            "Legacy paragraph titles should feed the derived sections."
        )

        // Every reload (a save from another context, an import update) must
        // keep the derived index instead of collapsing it back to empty.
        model.reloadDocument()
        XCTAssertEqual(model.sections.count, 2, "reloadDocument wiped the derived sections of a legacy book.")
    }

    @MainActor
    func testReloadDocumentPicksUpSectionsPersistedByAnOngoingImport() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext

        let document = makeDocument(in: context, title: "Importación en curso")
        document.sectionsData = nil
        document.importStateRaw = ImportState.importing.rawValue
        document.importCursor = 0
        document.importTotal = 2
        document.paragraphCount = 0
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        XCTAssertTrue(model.sections.isEmpty, "An import without sections must not invent them.")
        XCTAssertTrue(model.displayItems().isEmpty)

        // The engine persists a new batch with its sections on a background
        // context; the merged save reaches the open reader.
        let background = container.newBackgroundContext()
        try await background.perform {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", document.id as CVarArg)
            request.fetchLimit = 1
            let stored = try background.fetch(request).first
            var position = Int64(0)
            for order in 0..<5 {
                let paragraph = ReadingParagraph(context: background)
                paragraph.id = UUID()
                paragraph.position = position
                paragraph.text = "Primer tramo del capítulo uno, párrafo \(order)."
                paragraph.sectionIndex = 0
                paragraph.orderInSection = Int64(order)
                paragraph.sectionTitle = "Capítulo uno"
                paragraph.kindRaw = ParagraphKind.body.rawValue
                paragraph.document = stored
                position += 1
            }
            stored?.paragraphCount = position
            stored?.importCursor = 1
            stored?.sectionsData = try? JSONEncoder().encode([
                DocumentSection(index: 0, title: "Capítulo uno"),
                DocumentSection(index: 1, title: "Capítulo dos"),
            ])
            try background.save()
        }
        context.refreshAllObjects()

        model.reloadDocument()
        XCTAssertEqual(model.sections.map(\.title), ["Capítulo uno", "Capítulo dos"])
        XCTAssertFalse(model.paragraphs.isEmpty, "The first imported batch never became resident.")
        let items = model.displayItems()
        XCTAssertEqual(items.count, 5)
        XCTAssertEqual(items.first?.block.text, "Primer tramo del capítulo uno, párrafo 0.")
    }

    @MainActor
    func testNarrationLooksBeyondTheResidentWindowWithoutMovingTheReadingPosition() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext
        let document = makeDocument(in: context, title: "Narración local")
        let paragraph = addParagraph(
            to: document,
            position: 0,
            text: String(repeating: "Una frase narrable. ", count: 40),
            in: context
        )
        let image = addParagraph(to: document, position: 1, text: "imagen.jpg", in: context)
        image.kindRaw = ParagraphKind.image.rawValue

        let tailPosition = Int64(ReaderViewModel.windowSize * 3)
        for position in 2..<tailPosition {
            addParagraph(to: document, position: position, text: " \t\n", in: context)
        }
        let tail = addParagraph(
            to: document,
            position: tailPosition,
            text: String(repeating: "Última frase narrable. ", count: 800),
            in: context
        )
        document.paragraphCount = tailPosition + 1
        document.lastParagraphID = paragraph.id
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        let residentIDs = model.paragraphs.map(\.id)
        let residentItems = model.displayItems()
        let initialCursor = model.currentBlockID
        let initialRequest = model.blockScrollRequest
        let blocks = model.displayBlocks(for: paragraph)
        let first = try XCTUnwrap(blocks.first)
        let last = try XCTUnwrap(blocks.last)
        XCTAssertGreaterThan(blocks.count, 1)
        XCTAssertFalse(residentIDs.contains(tail.id))

        let selected = try await model.firstNarratableBlock(atOrAfter: last.id)
        XCTAssertEqual(selected, last)
        let nextInParagraph = try await model.nextNarratableBlock(after: first.id)
        XCTAssertEqual(nextInParagraph?.id, ReadingBlockID(paragraphID: paragraph.id, index: 1))
        let afterImage = try await model.firstNarratableBlock(atOrAfter: ReadingBlockID(paragraphID: image.id, index: 0))
        let afterParagraph = try await model.nextNarratableBlock(after: last.id)
        let tailBlocks = ReadingBlockSegmenter.blocks(for: tail.text, paragraphID: tail.id)
        let tailFirst = try XCTUnwrap(tailBlocks.first)
        let tailLast = try XCTUnwrap(tailBlocks.last)
        XCTAssertEqual(afterImage, tailFirst)
        XCTAssertEqual(afterParagraph, tailFirst)
        let nextInTail = try await model.nextNarratableBlock(after: tailFirst.id)
        XCTAssertEqual(nextInTail, tailBlocks.dropFirst().first)

        // A long paragraph must also resume when narration runs out of cached blocks.
        let beyondSnapshot = tailBlocks.dropFirst(ReaderViewModel.windowSize)
        let following = try XCTUnwrap(beyondSnapshot.first)
        let beforeFollowing = ReadingBlockID(paragraphID: tail.id, index: following.index - 1)
        let crossedSnapshot = try await model.nextNarratableBlock(after: beforeFollowing)
        XCTAssertEqual(crossedSnapshot, following)
        let end = try await model.nextNarratableBlock(after: tailLast.id)
        XCTAssertNil(end)

        XCTAssertEqual(model.paragraphs.map(\.id), residentIDs)
        XCTAssertEqual(model.displayItems(), residentItems)
        XCTAssertEqual(model.currentBlockID, initialCursor)
        XCTAssertEqual(model.currentParagraphID, paragraph.id)
        XCTAssertEqual(model.blockScrollRequest, initialRequest)
        XCTAssertEqual(document.lastParagraphID, paragraph.id)
    }

    @MainActor
    func testExplicitAnnotationJumpSelectsTheBlockContainingItsUTF16Offset() async throws {
        let container = Persistence.makeContainer(inMemory: true)
        try await Persistence.load(container)
        let context = container.viewContext
        let document = makeDocument(in: context, title: "Anotaciones")
        let opening = addParagraph(to: document, position: 0, text: "Inicio de lectura.", in: context)
        let annotated = addParagraph(
            to: document,
            position: 1,
            text: String(repeating: "Lectora 👩🏽‍🚀 con un café. ", count: 45),
            in: context
        )
        document.paragraphCount = 2
        document.lastParagraphID = opening.id
        try context.save()

        let model = ReaderViewModel()
        model.start(context: context, documentID: document.id)
        let blocks = model.displayBlocks(for: annotated)
        let laterBlock = try XCTUnwrap(blocks.dropFirst().first)
        model.jump(to: annotated.id, utf16Offset: laterBlock.startUTF16)
        XCTAssertEqual(model.currentBlockID, laterBlock.id)
        XCTAssertEqual(model.blockScrollRequest?.blockID, laterBlock.id)
        XCTAssertEqual(document.lastParagraphID, opening.id)

        model.jump(to: annotated.id, utf16Offset: annotated.text.utf16.count)
        XCTAssertEqual(model.currentBlockID, blocks.first?.id)
    }

    func testCitationContextIsSharedByBothRepasoEntryPoints() {
        let documentID = UUID()
        let paragraphID = UUID()
        let context = RepasoRouting.citation(documentID: documentID, sourceParagraphID: paragraphID)

        // Both entry points build the same value: the Repaso tab route and the
        // source-only reader pushed inside the reader's Repaso sheet.
        XCTAssertEqual(context.documentID, documentID)
        XCTAssertEqual(context.paragraphID, paragraphID)
        XCTAssertEqual(
            context.readerRoute,
            .reader(documentID: documentID, paragraphID: paragraphID)
        )
        XCTAssertEqual(
            context,
            RepasoRouting.citation(documentID: documentID, question: ReviewQuestion(
                id: UUID(),
                prompt: "¿Qué idea aparece?",
                options: ["Una", "Otra"],
                correctIndex: 0,
                sourceParagraphID: paragraphID,
                sourceQuote: "idea",
                explanation: nil
            ))
        )
        XCTAssertNotEqual(
            context,
            RepasoRouting.citation(documentID: UUID(), sourceParagraphID: paragraphID)
        )
    }

    @MainActor
    private func assertCursorIsResident(
        _ model: ReaderViewModel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let paragraphID = model.currentParagraphID
        XCTAssertNotNil(paragraphID, file: file, line: line)
        XCTAssertNotNil(model.currentBlockID, file: file, line: line)
        XCTAssertEqual(model.currentBlockID?.paragraphID, paragraphID, file: file, line: line)
        XCTAssertTrue(
            model.paragraphs.contains { $0.id == paragraphID },
            "The current paragraph was trimmed out of the window.",
            file: file,
            line: line
        )
    }

    @MainActor
    private func makeDocument(in context: NSManagedObjectContext, title: String) -> ReadingDocument {
        let document = ReadingDocument(context: context)
        document.id = UUID()
        document.title = title
        document.importedAt = .now
        document.originalText = ""
        document.formatRaw = ReadingFormat.txt.rawValue
        document.importStateRaw = ImportState.ready.rawValue
        return document
    }

    @MainActor
    @discardableResult
    private func addParagraph(
        to document: ReadingDocument,
        position: Int64,
        text: String,
        sectionIndex: Int64 = 0,
        in context: NSManagedObjectContext
    ) -> ReadingParagraph {
        let paragraph = ReadingParagraph(context: context)
        paragraph.id = UUID()
        paragraph.position = position
        paragraph.sectionIndex = sectionIndex
        paragraph.orderInSection = position
        paragraph.kindRaw = ParagraphKind.body.rawValue
        paragraph.text = text
        paragraph.document = document
        return paragraph
    }

    @MainActor
    private func fetchDocument(in context: NSManagedObjectContext) throws -> ReadingDocument {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.fetchLimit = 1
        return try XCTUnwrap(context.fetch(request).first)
    }
}
