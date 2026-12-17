import Foundation

/// One abbreviation a paper defines, such as "Long Name (LN)".
public struct Abbreviation: Equatable, Hashable, Sendable {
    public let short: String
    public let long: String

    public init(short: String, long: String) {
        self.short = short
        self.long = long
    }
}

/// The abbreviations a paper defines with the pattern "Long Name (LN)".
///
/// The matching follows the Schwartz and Hearst method (2003): read the short form
/// from right to left and find each of its letters in the words just before the
/// bracket, with the first letter at the start of a word.
public struct Glossary: Equatable, Sendable {

    /// Every abbreviation found, in the order the paper first defines it.
    public let entries: [Abbreviation]

    public init(entries: [Abbreviation]) {
        self.entries = entries
    }

    /// Finds every "Long Name (LN)" definition in the text. The first definition of a short form wins.
    public init(text: String) {
        let flat = Text.collapseSpaces(text)
        var found: [Abbreviation] = []
        var seen: Set<String> = []

        for (before, inside) in Glossary.bracketPairs(in: flat) {
            guard let short = Glossary.shortForm(from: inside), !seen.contains(short) else { continue }
            guard let long = Glossary.longForm(for: short, before: before) else { continue }
            found.append(Abbreviation(short: short, long: long))
            seen.insert(short)
        }
        self.entries = found
    }

    /// The long form for a short form, if the paper defines it.
    public func longForm(of short: String) -> String? {
        entries.first(where: { $0.short == short })?.long
    }

    /// The abbreviations that appear in a piece of text, such as the user's selection.
    /// A plural like "LNs" counts as "LN".
    public func entries(appearingIn text: String) -> [Abbreviation] {
        let tokens = Set(text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        return entries.filter { tokens.contains($0.short) || tokens.contains($0.short + "s") }
    }

    // MARK: - Finding definitions

    /// Each "( ... )" in the text, with the text that comes before it.
    private static func bracketPairs(in text: String) -> [(before: Substring, inside: Substring)] {
        var pairs: [(Substring, Substring)] = []
        var index = text.startIndex

        while let open = text[index...].firstIndex(of: "(") {
            let afterOpen = text.index(after: open)
            guard let close = text[afterOpen...].firstIndex(of: ")") else { break }
            pairs.append((text[text.startIndex..<open], text[afterOpen..<close]))
            index = text.index(after: open)
        }
        return pairs
    }

    /// Checks that the text in brackets looks like an abbreviation.
    /// "LN", "GDP", "mRNA", "BM25" and "CNNs" pass. "see Table 2", "2019" and "i.e." do not.
    private static func shortForm(from inside: Substring) -> String? {
        let first = inside.split(whereSeparator: { $0 == ";" || $0 == "," }).first ?? inside
        let short = first.trimmingCharacters(in: .whitespaces)

        guard (2...10).contains(short.count) else { return nil }
        guard !short.contains(" ") else { return nil }
        guard let firstChar = short.first, firstChar.isLetter || firstChar.isNumber else { return nil }
        guard short.contains(where: { $0.isUppercase }) else { return nil }
        guard short.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "&" }) else { return nil }
        return short
    }

    /// Finds the shortest run of words just before the bracket that spells out the short form.
    private static func longForm(for short: String, before: Substring) -> String? {
        // Only look within the current clause, and at most a few words back.
        let stops: Set<Character> = [".", ";", ":", "(", ")", "!", "?"]
        let clauseStart = before.lastIndex(where: { stops.contains($0) }).map { before.index(after: $0) }
        let clause = before[(clauseStart ?? before.startIndex)...]

        let maxWords = min(short.count + 5, short.count * 2)
        let words = clause.split(separator: " ").suffix(maxWords)
        let candidate = Array(words.joined(separator: " ").trimmingCharacters(in: .whitespaces))
        guard !candidate.isEmpty else { return nil }

        // First try the common case where the short form is the initials of the words.
        if let long = initialsMatch(for: short, words: Array(words)) { return long }

        let shortLetters = Array(short)
        let shortChars = short.map { $0.lowercased() }
        let longChars = candidate.map { $0.lowercased() }
        var s = shortChars.count - 1
        var l = longChars.count - 1

        while s >= 0 {
            let c = shortChars[s]
            if !isWordChar(shortLetters[s]) {
                s -= 1
                continue
            }
            // The first letter of the short form must start a word.
            while l >= 0 && (longChars[l] != c || (s == 0 && l > 0 && isWordChar(candidate[l - 1]))) {
                l -= 1
            }
            if l < 0 { return nil }
            l -= 1
            s -= 1
        }

        // Back up to the start of the word that holds the first letter.
        var start = l + 1
        while start > 0 && candidate[start - 1] != " " { start -= 1 }

        let long = String(candidate[start...]).trimmingCharacters(in: .whitespaces)
        let trimmed = long.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”,"))
        guard trimmed.count > short.count, trimmed != short else { return nil }
        return trimmed
    }

    /// Reads the words right to left and checks that their first letters spell the short form.
    /// Small words like "of" and "the" may be skipped. "employment effect (EE)" matches here,
    /// where the letter by letter search alone would stop at "effect".
    private static func initialsMatch(for short: String, words: [Substring]) -> String? {
        var body = short
        // A plural like "CNNs" is spelled by "convolutional neural networks".
        if body.count > 2, body.last == "s" { body.removeLast() }
        guard body.count >= 2, body.allSatisfy({ $0.isLetter }) else { return nil }
        let letters = body.map { $0.lowercased() }

        let smallWords: Set<String> = ["of", "and", "the", "in", "for", "to", "on", "a", "an", "with", "by"]
        var needed = letters.count - 1
        var start = words.count

        for (i, word) in words.enumerated().reversed() where needed >= 0 {
            let initial = word.first(where: { $0.isLetter }).map { $0.lowercased() }
            if initial == letters[needed] {
                needed -= 1
                start = i
            } else if smallWords.contains(word.lowercased()) {
                continue
            } else {
                return nil
            }
        }
        guard needed < 0 else { return nil }
        return words[start...].joined(separator: " ")
    }

    private static func isWordChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber
    }
}
