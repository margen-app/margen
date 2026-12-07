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
    /// Estimated images never fill a whole page on their own.
    static let imageHeightFactor: CGFloat = 0.42
    static let imageHeightCap: CGFloat = 320
    /// Upward bias applied to every estimated text height.
    static let safetyFactor: CGFloat = 1.04

    static func pages(
        for items: [ReaderDisplayItem],
        width: CGFloat,
        height: CGFloat
    ) -> [ReaderPage] {
        guard width > 40, height > 80 else { return [] }
        let contentWidth = width
        let usableHeight = max(120, height)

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
                pageHeight: usableHeight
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

    /// Estimated drawn height of one display block.
    static func itemHeight(
        kind: ParagraphKind,
        text: String,
        width: CGFloat,
        pageHeight: CGFloat
    ) -> CGFloat {
        if kind == .image {
            return min(imageHeightCap, max(120, pageHeight * imageHeightFactor))
        }
        return ceil(textBoundingHeight(text: text, kind: kind, width: width) * safetyFactor)
    }

    private static func textBoundingHeight(text: String, kind: ParagraphKind, width: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5
        let attributes: [NSAttributedString.Key: Any] = [
            .font: uiFont(for: kind),
            .paragraphStyle: paragraphStyle,
        ]
        let bounding = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        return bounding.height
    }

    /// The UIKit counterpart of the reader's SwiftUI serif fonts, including
    /// the current Dynamic Type size, so estimates track the user's settings.
    static func uiFont(for kind: ParagraphKind) -> UIFont {
        let base: UIFont
        switch kind {
        case .heading:
            base = UIFont.preferredFont(forTextStyle: .title3)
        case .footnote:
            base = UIFont.preferredFont(forTextStyle: .footnote)
        default:
            base = UIFont.preferredFont(forTextStyle: .body)
        }
        let descriptor = base.fontDescriptor
            .withDesign(.serif)?
            .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight:
                kind == .heading ? UIFont.Weight.semibold : UIFont.Weight.regular]])
        if let descriptor {
            return UIFont(descriptor: descriptor, size: base.pointSize)
        }
        return base
    }
}
