import UIKit

/// The first rendered character, even when a logical block spans pages.
struct ReaderPageID: Hashable {
    let firstBlockID: ReadingBlockID
    let firstTextOffset: Int
}

/// One block placed on a page, with the layout metrics needed to draw it
/// without measuring again.
struct ReaderPageItem: Hashable, Identifiable {
    /// The logical source used by reading progress, playback and annotations.
    let block: ReadingBlock
    /// The exact subset drawn here, with offsets in the original paragraph.
    let renderedBlock: ReadingBlock
    let kind: ParagraphKind
    /// Vertical space above the item: paragraph gap after a new paragraph,
    /// block gap inside one paragraph, zero on the first item of a page.
    let leadingGap: CGFloat
    let estimatedHeight: CGFloat

    var id: ReadingBlockID { block.id }

    func containsSourceOffset(_ offset: Int) -> Bool {
        offset >= renderedBlock.startUTF16 && offset < renderedBlock.endUTF16
    }

    /// Clips block-local annotations and audio words to this page, then
    /// translates them into the coordinates the visible text view uses.
    func renderedRange(forBlockRange range: NSRange) -> NSRange? {
        let blockLength = block.endUTF16 - block.startUTF16
        guard range.location >= 0, range.location < blockLength, range.length > 0 else { return nil }
        let offset = renderedBlock.startUTF16 - block.startUTF16
        let sliceRange = NSRange(location: offset, length: renderedBlock.endUTF16 - renderedBlock.startUTF16)
        let boundedRange = NSRange(location: range.location, length: min(range.length, blockLength - range.location))
        let visible = NSIntersectionRange(boundedRange, sliceRange)
        guard visible.length > 0 else { return nil }
        return NSRange(location: visible.location - offset, length: visible.length)
    }
}

/// Joining the rendered items across pages reconstructs the source text.
struct ReaderPage: Identifiable, Hashable {
    let items: [ReaderPageItem]
    let estimatedHeight: CGFloat

    var id: ReaderPageID {
        ReaderPageID(firstBlockID: items[0].id, firstTextOffset: items[0].renderedBlock.startUTF16)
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

        for item in items {
            func measure(_ text: String) -> CGFloat {
                itemHeight(kind: item.kind, text: text, width: contentWidth,
                           pageHeight: usableHeight, measurementView: measurementView)
            }

            func append(_ renderedBlock: ReadingBlock, gap: CGFloat, height: CGFloat) {
                current.append(ReaderPageItem(
                    block: item.block,
                    renderedBlock: renderedBlock,
                    kind: item.kind,
                    leadingGap: gap,
                    estimatedHeight: height
                ))
                used += gap + height
            }

            var remainder = item.block
            var remainingHeight = measure(remainder.text)
            while true {
                let gap: CGFloat = current.last.map {
                    $0.block.paragraphID == item.block.paragraphID ? blockGap : paragraphGap
                } ?? 0
                let availableHeight = usableHeight - used - gap
                if remainingHeight <= availableHeight {
                    append(remainder, gap: gap, height: remainingHeight)
                    break
                }

                // Keep figures and headings intact when they fit on a new page.
                // On a partly filled page leave room for at least two lines.
                let lineHeight = uiFont(for: item.kind).lineHeight
                let minimumContinuation = 2 * lineHeight + ReaderSettings.current().spacing.lineSpacing
                    + 2 * blockVerticalInset
                let canSlice = item.kind != .image
                    && (item.kind != .heading || remainingHeight > usableHeight)
                    && (current.isEmpty || availableHeight >= minimumContinuation)
                if canSlice, let cut = fittingPrefix(in: remainder.text, height: availableHeight, measure: measure) {
                    let parts = remainder.split(at: cut.index)
                    append(parts.prefix, gap: gap, height: cut.height)
                    closePage()
                    remainder = parts.suffix
                    remainingHeight = measure(remainder.text)
                    continue
                }

                if !current.isEmpty {
                    closePage()
                    continue
                }

                // When even one line cannot fit, leave the complete text
                // reachable in the page view's vertical overflow surface.
                append(remainder, gap: 0, height: remainingHeight)
                closePage()
                break
            }
        }
        closePage()

        return pages
    }

    /// Measures only a logarithmic number of prefixes. Prefer a nearby word
    /// boundary while preserving the original whitespace in the source range.
    private static func fittingPrefix(
        in text: String,
        height: CGFloat,
        measure: (String) -> CGFloat
    ) -> (index: String.Index, height: CGFloat)? {
        var lower = 1
        var upper = text.count - 1
        var best: (index: String.Index, height: CGFloat)?
        while lower <= upper {
            let count = lower + (upper - lower) / 2
            let index = text.index(text.startIndex, offsetBy: count)
            let measured = measure(String(text[..<index]))
            if measured <= height {
                best = (index, measured)
                lower = count + 1
            } else {
                upper = count - 1
            }
        }
        guard let best else { return nil }
        if text[best.index].isWhitespace { return best }
        var boundary = best.index
        for _ in 0..<12 where boundary > text.startIndex {
            let previous = text.index(before: boundary)
            if text[previous].isWhitespace {
                let measured = measure(String(text[..<boundary]))
                return measured <= height ? (boundary, measured) : best
            }
            boundary = previous
        }
        return best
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
        let size = textView.sizeThatFits(CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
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
