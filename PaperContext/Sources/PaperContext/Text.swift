import Foundation

/// Small text helpers shared by the rest of the package.
enum Text {

    /// Cleans text pulled out of a PDF.
    /// Joins words split across lines ("infor-\nmation" becomes "information"),
    /// turns single line breaks into spaces, and keeps blank lines as paragraph breaks.
    static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        text = text.replacingOccurrences(
            of: #"(\p{Ll})-\n(\p{Ll})"#, with: "$1$2", options: .regularExpression)

        let paragraphs = paragraphs(in: text)
        return paragraphs.joined(separator: "\n\n")
    }

    /// Splits text on blank lines and joins the lines inside each paragraph with spaces.
    static func paragraphs(in text: String) -> [String] {
        text.components(separatedBy: "\n")
            .split(whereSeparator: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            .map { lines in collapseSpaces(lines.joined(separator: " ")) }
            .filter { !$0.isEmpty }
    }

    /// Splits a paragraph into sentences. A sentence ends with . ? or !
    /// followed by a space and a capital letter, quote or bracket.
    static func sentences(in paragraph: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let chars = Array(paragraph)

        for i in chars.indices {
            current.append(chars[i])
            let isEnd = ".?!".contains(chars[i])
            let nextIsSpace = i + 1 < chars.count && chars[i + 1] == " "
            let afterSpace: Character? = i + 2 < chars.count ? chars[i + 2] : nil
            let startsNew = afterSpace.map { $0.isUppercase || "\"“([".contains($0) } ?? false

            if isEnd && nextIsSpace && startsNew {
                sentences.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }

        let rest = current.trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { sentences.append(rest) }
        return sentences
    }

    /// Replaces any run of whitespace with one space.
    static func collapseSpaces(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Counts words separated by whitespace.
    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// Lowercased runs of letters and digits. "BM25-based model" gives ["bm25", "based", "model"].
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    /// Words worth searching on: no stop words and no single letters.
    static func terms(_ text: String) -> [String] {
        words(text).filter { $0.count > 1 && !stopWords.contains($0) }
    }

    static let stopWords: Set<String> = [
        "a", "about", "above", "after", "again", "against", "all", "also", "am", "an", "and",
        "any", "are", "as", "at", "be", "because", "been", "before", "being", "below",
        "between", "both", "but", "by", "can", "could", "did", "do", "does", "doing", "down",
        "during", "each", "few", "for", "from", "further", "had", "has", "have", "having",
        "he", "her", "here", "hers", "him", "his", "how", "however", "if", "in", "into", "is",
        "it", "its", "itself", "just", "me", "more", "most", "my", "no", "nor", "not", "now",
        "of", "off", "on", "once", "only", "or", "other", "our", "ours", "out", "over", "own",
        "same", "she", "should", "so", "some", "such", "than", "that", "the", "their",
        "theirs", "them", "then", "there", "these", "they", "this", "those", "through", "to",
        "too", "under", "until", "up", "us", "very", "was", "we", "were", "what", "when",
        "where", "which", "while", "who", "whom", "why", "will", "with", "would", "you",
        "your", "yours", "i", "e", "g", "ie", "eg", "et", "al", "via", "thus", "use", "used",
        "using",
    ]
}
