import XCTest
@testable import Margen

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
        XCTAssertEqual(pages.flatMap(\.items).map(\.block), items.map(\.block))
        XCTAssertEqual(pages.flatMap(\.items).map(\.id), items.map(\.id))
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

    func testSingleItemTallerThanAPageStillGetsItsOwnPage() {
        let giant = item(String(repeating: sentence(), count: 60))
        let small = item("Final breve.", paragraphID: giant.block.paragraphID, index: 1)

        let pages = ReaderPageLayout.pages(for: [giant, small], width: 340, height: 200)

        XCTAssertGreaterThanOrEqual(pages.count, 2)
        XCTAssertEqual(pages[0].items.map(\.id), [giant.id])
        XCTAssertEqual(pages.last?.items.map(\.id), [small.id])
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
        XCTAssertLessThanOrEqual(height, ReaderPageLayout.imageHeightCap)
        _ = imageItem
    }

    func testEmptyInputAndDegenerateGeometryProduceNoPages() {
        XCTAssertTrue(ReaderPageLayout.pages(for: [], width: 340, height: 560).isEmpty)
        let items = [item("Hola.")]
        XCTAssertTrue(ReaderPageLayout.pages(for: items, width: 0, height: 560).isEmpty)
        XCTAssertTrue(ReaderPageLayout.pages(for: items, width: 340, height: 0).isEmpty)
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
