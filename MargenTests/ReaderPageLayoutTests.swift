import XCTest
@testable import Margen

@MainActor
final class ReaderPageLayoutTests: XCTestCase {
    private func item(
        _ text: String,
        paragraphID: UUID = UUID(),
        index: Int = 0,
        kind: ParagraphKind = .body
    ) -> ReaderDisplayItem {
        let block = ReadingBlock(
            paragraphID: paragraphID,
            index: index,
            startUTF16: 0,
            endUTF16: text.utf16.count,
            text: text
        )
        return ReaderDisplayItem(block: block, kind: kind)
    }

    private func sentence() -> String {
        "Esta es una oración de prueba para la paginación del lector. "
    }

    func testEveryBlockIsPlacedExactlyOnceInOrder() {
        let paragraphID = UUID()
        let items = (0..<30).map { index in
            item(String(repeating: sentence(), count: 2), paragraphID: paragraphID, index: index)
        }

        let pages = ReaderPageLayout.pages(for: items, width: 340, height: 560)

        XCTAssertGreaterThan(pages.count, 1)
        let rendered = pages.flatMap(\.items)
        let sourceOrder = rendered.enumerated().compactMap { index, item in
            index == 0 || rendered[index - 1].id != item.id ? item.block : nil
        }
        XCTAssertEqual(sourceOrder, items.map(\.block))
        for item in items {
            let slices = rendered.filter { $0.id == item.id }.map(\.renderedBlock)
            XCTAssertEqual(slices.map(\.text).joined(), item.block.text)
            XCTAssertEqual(slices.first?.startUTF16, item.block.startUTF16)
            XCTAssertEqual(slices.last?.endUTF16, item.block.endUTF16)
            for (previous, next) in zip(slices, slices.dropFirst()) {
                XCTAssertEqual(previous.endUTF16, next.startUTF16)
            }
        }
    }

    func testPagesStayInsideTheHeightBudget() {
        let paragraphID = UUID()
        let items = (0..<40).map { index in
            item(String(repeating: sentence(), count: 2), paragraphID: paragraphID, index: index)
        }

        let pages = ReaderPageLayout.pages(for: items, width: 340, height: 560)

        for page in pages {
            let used = page.items.reduce(CGFloat(0)) { $0 + $1.leadingGap + $1.estimatedHeight }
            XCTAssertLessThanOrEqual(used, 562, "Page overflowed its budget: \(used)")
        }
    }

    func testSingleItemTallerThanAPageContinuesWithoutOverflowOrLoss() {
        let giant = item(String(repeating: sentence(), count: 60))
        let small = item("Final breve.", paragraphID: giant.block.paragraphID, index: 1)

        let pages = ReaderPageLayout.pages(for: [giant, small], width: 340, height: 200)

        XCTAssertGreaterThanOrEqual(pages.count, 2)
        XCTAssertEqual(pages[0].items.map(\.id), [giant.id])
        let rendered = pages.flatMap(\.items)
        XCTAssertEqual(rendered.last?.id, small.id)
        let giantSlices = rendered.filter { $0.id == giant.id }.map(\.renderedBlock)
        XCTAssertGreaterThan(giantSlices.count, 1)
        XCTAssertEqual(giantSlices.map(\.text).joined(), giant.block.text)
        XCTAssertEqual(Set(pages.map(\.id)).count, pages.count)
        let usable = 200 - ReaderPageLayout.topInset - ReaderPageLayout.bottomInset
        for page in pages {
            XCTAssertLessThanOrEqual(page.estimatedHeight, usable)
        }
    }

    func testPageUsesAvailableTextRowsBeforeContinuing() throws {
        let first = item(String(repeating: sentence(), count: 2))
        let second = item(String(repeating: sentence(), count: 9))

        let pages = ReaderPageLayout.pages(for: [first, second], width: 340, height: 250)

        let page = try XCTUnwrap(pages.first)
        let start = try XCTUnwrap(page.items.last)
        XCTAssertEqual(page.items.map(\.id), [first.id, second.id])
        XCTAssertLessThan(start.renderedBlock.endUTF16, second.block.endUTF16)
        XCTAssertGreaterThan(page.estimatedHeight, (250 - ReaderPageLayout.topInset - ReaderPageLayout.bottomInset) * 0.8)
    }

    func testContinuationProjectsRangesWithoutSplittingGraphemes() throws {
        let unit = "Familia 👨‍👩‍👧‍👦 y cafe\u{301}. "
        let longText = String(repeating: unit, count: 45)
        let block = ReadingBlock(paragraphID: UUID(), index: 3, startUTF16: 97,
                                 endUTF16: 97 + longText.utf16.count, text: longText)
        let item = ReaderDisplayItem(block: block, kind: .quote)
        let pages = ReaderPageLayout.pages(for: [item], width: 320, height: 200)

        let slices = pages.flatMap(\.items)
        let first = try XCTUnwrap(slices.first)
        let second = try XCTUnwrap(slices.dropFirst().first)
        let boundary = first.renderedBlock.endUTF16
        let localBoundary = boundary - block.startUTF16
        let crossingMark = NSRange(location: localBoundary - 1, length: 2)
        XCTAssertEqual(first.renderedRange(forBlockRange: crossingMark), NSRange(location: localBoundary - 1, length: 1))
        XCTAssertEqual(second.renderedRange(forBlockRange: crossingMark), NSRange(location: 0, length: 1))
        XCTAssertNil(second.renderedRange(forBlockRange: NSRange(location: 0, length: 1)))
        XCTAssertFalse(first.containsSourceOffset(boundary))
        XCTAssertTrue(second.containsSourceOffset(boundary))
        XCTAssertTrue(second.containsSourceOffset(boundary + 1))
        XCTAssertEqual(slices.flatMap { Array($0.renderedBlock.text) }, Array(longText))
    }

    func testPageIDsAreUniqueAndStable() {
        let paragraphID = UUID()
        let items = (0..<20).map { index in
            item(sentence(), paragraphID: paragraphID, index: index)
        }
        let first = ReaderPageLayout.pages(for: items, width: 340, height: 560)
        let second = ReaderPageLayout.pages(for: items, width: 340, height: 560)

        XCTAssertEqual(first.count, second.count)
        XCTAssertEqual(first.map(\.id), second.map(\.id))
        XCTAssertEqual(Set(first.map(\.id)).count, first.count)
    }

    func testImageItemsUseABoundedEstimatedHeight() {
        let path = "Images/doc/figure.png"
        let imageItem = item(path, kind: .image)
        let height = ReaderPageLayout.itemHeight(
            kind: .image,
            text: path,
            width: 340,
            pageHeight: 560
        )
        XCTAssertGreaterThan(height, 120)
        XCTAssertLessThanOrEqual(height, ReaderPageLayout.imageHeightCap + 2 * ReaderPageLayout.blockVerticalInset)
        _ = imageItem
    }

    func testEmptyInputAndDegenerateGeometryProduceNoPages() {
        XCTAssertTrue(ReaderPageLayout.pages(for: [], width: 340, height: 560).isEmpty)
        let items = [item("Hola.")]
        XCTAssertTrue(ReaderPageLayout.pages(for: items, width: 0, height: 560).isEmpty)
        XCTAssertTrue(ReaderPageLayout.pages(for: items, width: 340, height: 0).isEmpty)
    }

    func testMultiItemPagesNeverBudgetBeyondTheUsableHeight() {
        let paragraphID = UUID()
        let items = (0..<40).map { index in
            item(String(repeating: sentence(), count: 2), paragraphID: paragraphID, index: index)
        }

        let pages = ReaderPageLayout.pages(for: items, width: 402, height: 700)
        let usable = 700 - ReaderPageLayout.topInset - ReaderPageLayout.bottomInset

        XCTAssertGreaterThan(pages.count, 1)
        for page in pages {
            guard page.items.count > 1 else { continue }
            let used = page.items.reduce(CGFloat(0)) { $0 + $1.leadingGap + $1.estimatedHeight }
            XCTAssertLessThanOrEqual(
                used, usable + 0.5,
                "A multi-item page budgeted beyond the insets the page view actually draws: \(used)"
            )
        }
    }

    func testItemHeightMeasuresAtTheDrawnContentWidth() {
        let text = String(repeating: sentence(), count: 4)
        let width: CGFloat = 402
        let pages = ReaderPageLayout.pages(for: [item(text)], width: width, height: 700)
        let height = pages.first?.estimatedHeight ?? 0
        let drawnHeight = ReaderPageLayout.itemHeight(
            kind: .body, text: text, width: width - 2 * ReaderPageLayout.textWidthInset, pageHeight: 700
        )
        let fullWidthHeight = ReaderPageLayout.itemHeight(
            kind: .body, text: text, width: width, pageHeight: 700
        )
        XCTAssertEqual(height, drawnHeight, accuracy: 1)
        XCTAssertGreaterThan(height, fullWidthHeight)
    }

    func testEstimationIsDeterministic() {
        // Pagination relies on stable estimates: the same text and geometry
        // must always produce the same height, or page identities would move
        // between window loads.
        let text = String(repeating: sentence(), count: 3)
        let first = ReaderPageLayout.itemHeight(kind: .body, text: text, width: 340, pageHeight: 560)
        let second = ReaderPageLayout.itemHeight(kind: .body, text: text, width: 340, pageHeight: 560)
        XCTAssertEqual(first, second)
    }
}
