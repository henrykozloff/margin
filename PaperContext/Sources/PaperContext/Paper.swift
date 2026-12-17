import Foundation

/// A paper's text, ready to answer questions about.
///
/// Build one per document and keep it around: it does all the slow work
/// (cleaning, chunking, the glossary and the search index) once, up front.
///
///     let paper = Paper(pages: pdfPageStrings)
///     let context = paper.context(for: selection, question: followUp)
public struct Paper: Sendable {
    public let title: String?
    public let abstract: String?
    public let glossary: Glossary
    public let chunks: [Chunk]

    private let ranker: Ranker

    /// Builds a paper from plain text with no page numbers.
    public init(text: String, chunker: Chunker = Chunker()) {
        self.init(chunks: chunker.chunk(text: text), fullText: text)
    }

    /// Builds a paper from one string per page, such as PDFKit's `page.string`.
    public init(pages: [String], chunker: Chunker = Chunker()) {
        self.init(chunks: chunker.chunk(pages: pages), fullText: pages.joined(separator: "\n\n"))
    }

    private init(chunks: [Chunk], fullText: String) {
        let cleaned = Text.clean(fullText)
        self.title = Paper.findTitle(in: fullText)
        self.abstract = Paper.findAbstract(in: cleaned)
        self.glossary = Glossary(text: cleaned)
        self.chunks = chunks
        self.ranker = Ranker(chunks: chunks)
    }

    // MARK: - Finding passages

    /// The chunk that holds the selection, with `radius` chunks on each side.
    /// If the selection can't be found word for word, the closest matching chunk is used instead.
    public func nearby(_ selection: String, radius: Int = 1) -> [Chunk] {
        guard let center = chunkIndex(containing: selection) ?? ranker.top(selection, limit: 1).first?.index else {
            return []
        }
        let low = max(0, center - radius)
        let high = min(chunks.count - 1, center + radius)
        return Array(chunks[low...high])
    }

    /// The chunks that best match a question, best first.
    /// Abbreviations in the question are expanded with the glossary,
    /// so asking about "LN" also finds passages that say "Long Name".
    public func relevant(to question: String, limit: Int = 4, excluding excluded: Set<Int> = []) -> [Chunk] {
        let expansions = glossary.entries(appearingIn: question).map(\.long)
        let query = ([question] + expansions).joined(separator: " ")
        return ranker.top(query, limit: limit, excluding: excluded)
    }

    /// Index of the chunk whose text contains the start of the selection.
    private func chunkIndex(containing selection: String) -> Int? {
        let probe = Text.words(selection).prefix(8).joined(separator: " ")
        guard !probe.isEmpty else { return nil }
        return chunks.firstIndex { Text.words($0.text).joined(separator: " ").contains(probe) }
    }

    // MARK: - Building the prompt context

    /// Plain text to send with a request: title, abstract, abbreviations,
    /// the passages around the selection and, for a follow-up question, the passages that match it.
    public func context(for selection: String, question: String? = nil, maxAbbreviations: Int = 40) -> String {
        var sections: [String] = []

        if let title { sections.append("Title: \(title)") }
        if let abstract { sections.append("Abstract: \(abstract)") }

        let abbreviations = orderedAbbreviations(for: selection + " " + (question ?? ""))
            .prefix(maxAbbreviations)
        if !abbreviations.isEmpty {
            let lines = abbreviations.map { "\($0.short): \($0.long)" }
            sections.append("Abbreviations defined in the paper:\n" + lines.joined(separator: "\n"))
        }

        let near = nearby(selection)
        if !near.isEmpty {
            sections.append("Passages around the selection:\n" + format(near))
        }

        if let question, !question.isEmpty {
            let used = Set(near.map(\.index))
            let matches = relevant(to: question, excluding: used)
            if !matches.isEmpty {
                sections.append("Passages related to the question:\n" + format(matches))
            }
        }

        return sections.joined(separator: "\n\n")
    }

    /// Abbreviations used in the text come first, then the rest in paper order.
    private func orderedAbbreviations(for text: String) -> [Abbreviation] {
        let used = glossary.entries(appearingIn: text)
        return used + glossary.entries.filter { !used.contains($0) }
    }

    private func format(_ chunks: [Chunk]) -> String {
        chunks.map { chunk in
            if let page = chunk.page { return "[page \(page)] \(chunk.text)" }
            return chunk.text
        }.joined(separator: "\n\n")
    }

    // MARK: - Title and abstract

    /// The first line near the top of the paper that is a few words long.
    static func findTitle(in text: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
            .map { Text.collapseSpaces($0) }
            .filter { !$0.isEmpty }
        return lines.prefix(5).first { line in
            let words = Text.wordCount(line)
            return words >= 2 && words <= 25 && !line.lowercased().hasPrefix("abstract")
        }
    }

    /// The text after the word "Abstract", up to the next blank line or section heading, cut at 300 words.
    static func findAbstract(in text: String) -> String? {
        guard let range = text.range(of: #"(?i)\babstract\b[\s.:—–-]*"#, options: .regularExpression) else {
            return nil
        }
        var body = String(text[range.upperBound...])

        // A short "Abstract" heading on its own line leaves the body in the next paragraph.
        if body.hasPrefix("\n") { body = String(body.drop(while: { $0.isNewline })) }

        let endings = [#"\n\n"#, #"(?i)\b(keywords|key words|jel classification)\b"#, #"\b1\.?\s+Introduction\b"#]
        for pattern in endings {
            if let end = body.range(of: pattern, options: .regularExpression) {
                body = String(body[..<end.lowerBound])
            }
        }

        let words = body.split(whereSeparator: { $0.isWhitespace })
        guard words.count >= 5 else { return nil }
        return words.prefix(300).joined(separator: " ")
    }
}
