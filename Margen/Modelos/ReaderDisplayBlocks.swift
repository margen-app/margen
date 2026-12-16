import Foundation

/// Stable identity for one displayed piece of a paragraph. The parent paragraph
/// keeps its own UUID, so saved positions and review citations are unchanged.
struct ReadingBlockID: Hashable, Sendable {
    let paragraphID: UUID
    let index: Int
}

/// One resident display block plus its paragraph kind, in reading order. The
/// page layout consumes this flat list.
struct ReaderDisplayItem: Hashable, Sendable {
    let block: ReadingBlock
    let kind: ParagraphKind

    var id: ReadingBlockID { block.id }
}

/// A bounded, contiguous piece of one logical paragraph. `text` is an exact
/// substring: joining the pieces of a paragraph reconstructs the original.
struct ReadingBlock: Identifiable, Hashable, Sendable {
    let paragraphID: UUID
    let index: Int
    let startUTF16: Int
    let endUTF16: Int
    let text: String

    var id: ReadingBlockID {
        ReadingBlockID(paragraphID: paragraphID, index: index)
    }

    /// Maps a block-local selection range to its parent-paragraph range.
    /// `UITextView` reports offsets inside this block's own text; saved
    /// ranges, quotes, search, and sharing all live in paragraph space, so
    /// any use of the selection must pass through this translation first.
    /// Returns nil for an empty or out-of-block range.
    func paragraphRange(forBlockRange local: NSRange) -> NSRange? {
        guard local.location != NSNotFound,
              local.location >= 0,
              local.length > 0,
              local.location + local.length <= text.utf16.count
        else { return nil }
        return NSRange(location: startUTF16 + local.location, length: local.length)
    }

    /// Splits a rendered block at a character boundary while keeping its
    /// logical identity and both ranges in the original paragraph.
    func split(at characterIndex: String.Index) -> (prefix: ReadingBlock, suffix: ReadingBlock) {
        let prefix = String(text[..<characterIndex])
        let splitUTF16 = startUTF16 + prefix.utf16.count
        return (
            ReadingBlock(paragraphID: paragraphID, index: index, startUTF16: startUTF16,
                         endUTF16: splitUTF16, text: prefix),
            ReadingBlock(paragraphID: paragraphID, index: index, startUTF16: splitUTF16,
                         endUTF16: endUTF16, text: String(text[characterIndex...]))
        )
    }
}

/// Splits a long paragraph into readable display pieces without changing a
/// single character. Breaks favor sentence endings, then whitespace, and use a
/// grapheme-safe fallback for unbroken text.
///
/// The helper is presentation-only: the imported paragraph, its identity, and
/// the saved position stay untouched.
enum ReadingBlockSegmenter {
    static let defaultLimit = 320

    private static let terminators: Set<Character> = [
        ".", "!", "?", "…", "。", "！", "？", "؟",
    ]
    private static let closers: Set<Character> = [
        "”", "’", "\"", "'", ")", "]", "»", "」", "』", "】",
    ]

    static func blocks(
        for text: String,
        paragraphID: UUID,
        limit: Int = defaultLimit
    ) -> [ReadingBlock] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }

        let limit = max(1, limit)
        let offsets = utf16Offsets(for: characters)
        var blocks: [ReadingBlock] = []
        var start = 0

        while start < characters.count {
            if characters.count - start <= limit {
                blocks.append(makeBlock(
                    characters: characters,
                    offsets: offsets,
                    paragraphID: paragraphID,
                    index: blocks.count,
                    start: start,
                    end: characters.count
                ))
                break
            }

            let windowEnd = start + limit
            var end = windowEnd
            // Favor a sentence ending only when it fills at least half the
            // block; otherwise the last whitespace keeps blocks readable.
            if let sentence = sentenceBreak(characters, from: start, to: windowEnd),
               sentence - start >= max(1, limit / 2) {
                end = sentence
            } else if let whitespace = whitespaceBreak(characters, from: start, to: windowEnd) {
                end = whitespace
            }
            if end <= start { end = windowEnd }
            while end < start + limit, characters[end].isWhitespace {
                end += 1
            }

            blocks.append(makeBlock(
                characters: characters,
                offsets: offsets,
                paragraphID: paragraphID,
                index: blocks.count,
                start: start,
                end: end
            ))
            start = end
        }

        return blocks
    }

    // MARK: - Private

    private static func utf16Offsets(for characters: [Character]) -> [Int] {
        var offsets: [Int] = []
        offsets.reserveCapacity(characters.count + 1)
        var offset = 0
        for character in characters {
            offsets.append(offset)
            offset += character.unicodeScalars.reduce(0) { total, scalar in
                total + (scalar.value > 0xFFFF ? 2 : 1)
            }
        }
        offsets.append(offset)
        return offsets
    }

    private static func makeBlock(
        characters: [Character],
        offsets: [Int],
        paragraphID: UUID,
        index: Int,
        start: Int,
        end: Int
    ) -> ReadingBlock {
        ReadingBlock(
            paragraphID: paragraphID,
            index: index,
            startUTF16: offsets[start],
            endUTF16: offsets[end],
            text: String(characters[start..<end])
        )
    }

    /// The latest position that ends a sentence inside the window. The position
    /// itself is the first whitespace character after the punctuation.
    private static func sentenceBreak(
        _ characters: [Character],
        from start: Int,
        to end: Int
    ) -> Int? {
        guard end > start else { return nil }
        for index in stride(from: end, through: start + 1, by: -1)
        where isSentenceBoundary(characters, at: index) {
            return index
        }
        return nil
    }

    private static func isSentenceBoundary(_ characters: [Character], at index: Int) -> Bool {
        if index >= characters.count { return true }
        guard characters[index].isWhitespace else { return false }
        var cursor = index - 1
        var skippedClosers = 0
        while cursor >= 0, closers.contains(characters[cursor]), skippedClosers < 4 {
            cursor -= 1
            skippedClosers += 1
        }
        guard cursor >= 0 else { return false }
        return terminators.contains(characters[cursor])
    }

    /// The latest position that follows a whitespace character.
    private static func whitespaceBreak(
        _ characters: [Character],
        from start: Int,
        to end: Int
    ) -> Int? {
        guard end > start else { return nil }
        for index in stride(from: end, through: start + 1, by: -1)
        where characters[index - 1].isWhitespace {
            return index
        }
        return nil
    }
}
