import Foundation

/// A passage of the paper, a few paragraphs long at most.
public struct Chunk: Equatable, Sendable {
    /// Position of this chunk in the paper, starting at 0.
    public let index: Int
    /// Page the chunk comes from, starting at 1. Nil when the text had no pages.
    public let page: Int?
    public let text: String

    public init(index: Int, page: Int?, text: String) {
        self.index = index
        self.page = page
        self.text = text
    }
}

/// Splits paper text into chunks of roughly `maxWords` words.
///
/// Chunks end at sentence breaks, and prefer to end at paragraph breaks.
/// A single sentence longer than `maxWords` is cut into pieces.
public struct Chunker: Sendable {
    public var maxWords: Int

    public init(maxWords: Int = 180) {
        self.maxWords = max(20, maxWords)
    }

    /// Chunks plain text with no page numbers.
    public func chunk(text: String) -> [Chunk] {
        pieces(of: text).enumerated().map { Chunk(index: $0.offset, page: nil, text: $0.element) }
    }

    /// Chunks text one page at a time, so every chunk knows its page.
    public func chunk(pages: [String]) -> [Chunk] {
        var chunks: [Chunk] = []
        for (pageIndex, pageText) in pages.enumerated() {
            for piece in pieces(of: pageText) {
                chunks.append(Chunk(index: chunks.count, page: pageIndex + 1, text: piece))
            }
        }
        return chunks
    }

    private func pieces(of rawText: String) -> [String] {
        var pieces: [String] = []
        var current: [String] = []
        var currentWords = 0

        func flush() {
            if !current.isEmpty { pieces.append(current.joined(separator: " ")) }
            current = []
            currentWords = 0
        }

        for paragraph in Text.paragraphs(in: Text.clean(rawText)) {
            for sentence in Text.sentences(in: paragraph) {
                for part in split(sentence) {
                    let words = Text.wordCount(part)
                    if currentWords + words > maxWords { flush() }
                    current.append(part)
                    currentWords += words
                }
            }
            // End the chunk at this paragraph if it is already half full.
            if currentWords >= maxWords / 2 { flush() }
        }
        flush()
        return pieces
    }

    /// Cuts a sentence that is longer than `maxWords` into pieces.
    private func split(_ sentence: String) -> [String] {
        let words = sentence.split(separator: " ")
        guard words.count > maxWords else { return [sentence] }
        return stride(from: 0, to: words.count, by: maxWords).map { start in
            words[start..<min(start + maxWords, words.count)].joined(separator: " ")
        }
    }
}
