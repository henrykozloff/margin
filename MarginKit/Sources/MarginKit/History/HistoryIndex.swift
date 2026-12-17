import Foundation

/// History grouped by paper, and narrowed by a search.
public enum HistoryIndex {
    public struct Group: Identifiable, Equatable, Sendable {
        /// The paper's key, or `HistoryIndex.noDocumentID`.
        public let id: String
        /// The paper as last seen, or nil for notes made without one.
        public let paper: HistoryEntry.Paper?
        /// The notes that match the search, newest first.
        public let entries: [HistoryEntry]
        /// How many notes the paper has in all.
        public let total: Int
        /// When anything in the group last changed.
        public let lastActivity: Date
    }

    public static let noDocumentID = "no-document"

    /// Groups notes by paper, most recently used paper first.
    ///
    /// Every word of the query has to appear somewhere in a note, its paper's title, its app or its style.
    /// A paper whose title matches the whole query shows all of its notes.
    public static func groups(_ entries: [HistoryEntry], matching query: String = "") -> [Group] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        var byKey: [String: [HistoryEntry]] = [:]
        for entry in entries {
            byKey[key(for: entry.paper), default: []].append(entry)
        }

        var groups: [Group] = []
        for (key, all) in byKey {
            let sorted = all.sorted { $0.createdAt > $1.createdAt }
            // The newest note's paper has the freshest title and location.
            let paper = sorted.first { $0.paper != nil }?.paper
            let shown: [HistoryEntry]
            if words.isEmpty || (paper.map { contains($0.title, all: words) } ?? false) {
                shown = sorted
            } else {
                shown = sorted.filter { contains(haystack($0), all: words) }
            }
            guard !shown.isEmpty else { continue }
            let last = all.map(\.updatedAt).max() ?? .distantPast
            groups.append(Group(id: key, paper: paper, entries: shown, total: all.count, lastActivity: last))
        }
        return groups.sorted {
            $0.lastActivity != $1.lastActivity ? $0.lastActivity > $1.lastActivity : $0.id < $1.id
        }
    }

    /// Notes about the same paper share a key: its title, ignoring case, accents and spacing.
    /// The title, not the location, so a paper read on the web and later from a download stays together.
    public static func key(for paper: HistoryEntry.Paper?) -> String {
        guard let paper else { return noDocumentID }
        let folded = paper.title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return "paper:" + folded.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).joined(separator: " ")
    }

    private static func haystack(_ entry: HistoryEntry) -> String {
        var parts = [entry.selection, entry.styleName]
        if let title = entry.paper?.title { parts.append(title) }
        if let app = entry.appName { parts.append(app) }
        for exchange in entry.exchanges {
            if let question = exchange.question { parts.append(question) }
            parts.append(exchange.answer)
        }
        return parts.joined(separator: "\n")
    }

    private static func contains(_ text: String, all words: [String]) -> Bool {
        words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil }
    }
}
