import Foundation
import PaperContext

/// A paper as the prompts use it: the part of the system prompt that describes it,
/// the text around a highlight, and passages that match a follow-up question.
public struct PaperBrief: Sendable {
    public let paper: Paper
    public let title: String
    /// Where the text came from: a file URL, or the web page or PDF link.
    public let source: URL

    /// At most this many abbreviations go in the system prompt, in the order the paper defines them.
    /// Keeping paper order (rather than putting the highlight's first) keeps the system prompt the
    /// same for every highlight in a paper, so it is cached.
    public static let maxGlossaryEntries = 60

    public init(paper: Paper, title: String, source: URL) {
        self.paper = paper
        self.title = title
        self.source = source
    }

    /// False for scanned PDFs with no text layer.
    public var hasText: Bool { !paper.chunks.isEmpty }

    /// How many passages the paper was split into.
    public var passageCount: Int { paper.chunks.count }

    public var context: DocumentContext {
        DocumentContext(
            title: title,
            abstract: paper.abstract,
            glossary: paper.glossary.entries.prefix(Self.maxGlossaryEntries).map { .init(short: $0.short, long: $0.long) })
    }

    /// The passages around the highlight, and which chunks they were.
    public func nearby(_ selection: String, radius: Int = 1) -> (text: String?, chunks: Set<Int>) {
        let near = paper.nearby(selection, radius: radius)
        guard !near.isEmpty else { return (nil, []) }
        return (near.map(Self.format).joined(separator: "\n\n"), Set(near.map(\.index)))
    }

    /// The passages that best match a follow-up question, leaving out chunks already sent.
    public func passages(for question: String, excluding sent: Set<Int>, limit: Int = 3) -> (texts: [String], chunks: Set<Int>) {
        let matches = paper.relevant(to: question, limit: limit, excluding: sent)
        return (matches.map(Self.format), Set(matches.map(\.index)))
    }

    static func format(_ chunk: Chunk) -> String {
        chunk.page.map { "[page \($0)] \(chunk.text)" } ?? chunk.text
    }
}

/// Picks a title for a paper.
public enum PaperTitle {
    /// The PDF's own title when it looks like a real one, else the paper's first lines,
    /// else the file name without its extension.
    public static func choose(metadata: String?, fromText: String?, fileName: String?) -> String {
        if let metadata = clean(metadata), isPlausible(metadata) { return metadata }
        if let fromText = clean(fromText), isPlausible(fromText) { return fromText }
        if let fileName = clean(fileName) {
            let base = (fileName as NSString).deletingPathExtension
            if !base.isEmpty { return base }
        }
        return "Untitled document"
    }

    /// Rejects the junk PDF writers often leave in the title field.
    static func isPlausible(_ title: String) -> Bool {
        let words = title.split(whereSeparator: \.isWhitespace)
        guard (2...30).contains(words.count) else { return false }
        let lower = title.lowercased()
        let junk = ["untitled", "microsoft word", "microsoft powerpoint", ".doc", ".docx", ".tex", ".dvi", ".pdf", ".indd", "layout 1"]
        return !junk.contains { lower.contains($0) }
    }

    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }
}

/// Small rules about document links.
public enum DocumentLink {
    /// The link to fetch for a page: arXiv abstract pages become their PDF, and the fragment is dropped.
    public static func pdfURL(for url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        if let host = parts.host?.lowercased(), host == "arxiv.org" || host == "www.arxiv.org",
           parts.path.hasPrefix("/abs/") {
            parts.path = "/pdf/" + parts.path.dropFirst("/abs/".count)
        }
        return parts.url ?? url
    }

    /// True when the data is a PDF. The header may come after a little junk, but within the first 1 KB.
    public static func isPDF(_ data: Data) -> Bool {
        let head = data.prefix(1024)
        return head.range(of: Data("%PDF-".utf8)) != nil
    }

    /// True when a link points straight at a PDF by its name.
    public static func looksLikePDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf" || pdfURL(for: url) != url.withoutFragment
    }

    /// The web address a window title consists of, if it is nothing else. Safari titles the window
    /// of a PDF with the PDF's address when the PDF has no title of its own, as arXiv's don't.
    public static func webAddress(inTitle title: String) -> URL? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return url
    }
}

extension URL {
    var withoutFragment: URL {
        guard var parts = URLComponents(url: self, resolvingAgainstBaseURL: false), parts.fragment != nil else { return self }
        parts.fragment = nil
        return parts.url ?? self
    }
}
