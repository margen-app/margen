import UIKit

/// Stable identity of one composed page: the first block it shows. Pagination
/// is deterministic for a given window and geometry, so this ID stays valid
/// across window loads that keep the same first block.
struct ReaderPageID: Hashable {
    let firstBlockID: ReadingBlockID
}

/// One block placed on a page, with the layout metrics needed to draw it
/// without measuring again.
struct ReaderPageItem: Hashable, Identifiable {
    let block: ReadingBlock
    let kind: ParagraphKind
    /// Vertical space above the item: paragraph gap after a new paragraph,
    /// block gap inside one paragraph, zero on the first item of a page.
    let leadingGap: CGFloat
    let estimatedHeight: CGFloat

    var id: ReadingBlockID { block.id }
}

/// One page of the horizontal reading mode. Items are whole display blocks;
/// joining their blocks still reconstructs the original paragraphs.
struct ReaderPage: Identifiable, Hashable {
    let items: [ReaderPageItem]
    let estimatedHeight: CGFloat

    var id: ReaderPageID {
        ReaderPageID(firstBlockID: items[0].id)
    }
}

/// Splits the resident reading blocks into full pages for the horizontal,
/// Apple Books-style reading mode. Heights are estimated with the same fonts
/// and line spacing the reader draws, biased slightly upward so a page ends a
/// couple of points early instead of overflowing. The function is pure: the
/// same items and geometry always produce the same pages, which keeps page
/// identities stable.
enum ReaderPageLayout {
    static let paragraphGap: CGFloat = 20
    static let blockGap: CGFloat = 6
    /// Page-level insets `ReaderPageContentView` applies, from the reader's
    /// margin preference (16/26/38 pt per side), with 16 pt above the first
    /// block, 12 pt kept below the last one.
    static var contentInset: CGFloat { ReaderSettings.current().margins.inset }
    static let topInset: CGFloat = 16
    static let bottomInset: CGFloat = 12
    /// What `ReaderBlockContentView` adds inside each block.
    static let blockInset: CGFloat = 12
    static let blockVerticalInset: CGFloat = 2
    /// The width the text really draws at and the height it really fits in;
    /// estimates use these, never the raw page size.
    static var textWidthInset: CGFloat { contentInset + blockInset }
    /// Estimated images never fill a whole page on their own.
    static let imageHeightFactor: CGFloat = 0.42
    static let imageHeightCap: CGFloat = 320
    @MainActor
    static func pages(
        for items: [ReaderDisplayItem],
        width: CGFloat,
        height: CGFloat
    ) -> [ReaderPage] {
        let contentWidth = width - 2 * textWidthInset
        let usableHeight = height - topInset - bottomInset
        guard contentWidth > 40, usableHeight > 80 else { return [] }

        let measurementView = BlockTextView()
        var pages: [ReaderPage] = []
        var current: [ReaderPageItem] = []
        var used: CGFloat = 0

        func closePage() {
            guard !current.isEmpty else { return }
            pages.append(ReaderPage(
                items: current,
                estimatedHeight: used
            ))
            current = []
            used = 0
        }

        var previousParagraphID: UUID?
        for item in items {
            let gap: CGFloat = current.isEmpty
                ? 0
                : (item.block.paragraphID != previousParagraphID ? paragraphGap : blockGap)
            let height = itemHeight(
                kind: item.kind,
                text: item.block.text,
                width: contentWidth,
                pageHeight: usableHeight,
                measurementView: measurementView
            )
            let cost = gap + height

            if !current.isEmpty, used + cost > usableHeight {
                closePage()
                let leading: CGFloat = 0
                let restarted = ReaderPageItem(
                    block: item.block,
                    kind: item.kind,
                    leadingGap: leading,
                    estimatedHeight: height
                )
                current = [restarted]
                used = height
            } else {
                current.append(ReaderPageItem(
                    block: item.block,
                    kind: item.kind,
                    leadingGap: gap,
                    estimatedHeight: height
                ))
                used += cost
            }
            previousParagraphID = item.block.paragraphID
        }
        closePage()

        return pages
    }

    /// Height of the complete block, including its vertical padding.
    @MainActor
    static func itemHeight(
        kind: ParagraphKind,
        text: String,
        width: CGFloat,
        pageHeight: CGFloat,
        measurementView: BlockTextView? = nil
    ) -> CGFloat {
        let padding = 2 * blockVerticalInset
        if kind == .image {
            return min(imageHeightCap, max(120, pageHeight * imageHeightFactor), pageHeight - padding) + padding
        }
        let textView = measurementView ?? BlockTextView()
        textView.render(text: text, kind: kind, highlight: nil)
        let size = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return ceil(size.height) + padding
    }

    /// The UIKit counterpart of the reader's SwiftUI serif fonts, including
    /// the current Dynamic Type size and the reader's typographic preferences
    /// (serif or sans, relative text size), so estimates track the user's
    /// settings.
    static func uiFont(for kind: ParagraphKind) -> UIFont {
        let settings = ReaderSettings.current()
        let base: UIFont
        switch kind {
        case .heading:
            base = UIFont.preferredFont(forTextStyle: .title3)
        case .footnote:
            base = UIFont.preferredFont(forTextStyle: .footnote)
        default:
            base = UIFont.preferredFont(forTextStyle: .body)
        }
        let scaled = base.pointSize * settings.textSize.scale
        if settings.fontChoice == .sans {
            return base.withSize(scaled)
        }
        let descriptor = base.fontDescriptor
            .withDesign(.serif)?
            .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight:
                kind == .heading ? UIFont.Weight.semibold : UIFont.Weight.regular]])
        if let descriptor {
            return UIFont(descriptor: descriptor, size: scaled)
        }
        return base.withSize(scaled)
    }
}
