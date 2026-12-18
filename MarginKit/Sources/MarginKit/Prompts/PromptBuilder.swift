import Foundation

/// The paper a highlight came from, as far as Margin could tell.
public struct DocumentContext: Sendable, Equatable, Codable {
    public struct Abbreviation: Sendable, Equatable, Codable {
        public var short: String
        public var long: String

        public init(short: String, long: String) {
            self.short = short
            self.long = long
        }
    }

    public var title: String
    public var abstract: String?
    public var glossary: [Abbreviation]

    public init(title: String, abstract: String? = nil, glossary: [Abbreviation] = []) {
        self.title = title
        self.abstract = abstract
        self.glossary = glossary
    }
}

/// The reader's choices that shape a note.
public struct PromptOptions: Sendable, Equatable {
    public var styleID: String
    public var lengthID: String
    /// The "my background" field. Empty means it's left out.
    public var background: String
    /// The reader's styles: their own, and built-in ones they edited (same ID, new instruction).
    /// These win over the presets.
    public var customStyles: [Presets.Style]

    public init(styleID: String, lengthID: String, background: String = "", customStyles: [Presets.Style] = []) {
        self.styleID = styleID
        self.lengthID = lengthID
        self.background = background
        self.customStyles = customStyles
    }
}

/// Assembles requests from the presets, in the order `Presets/README.md` describes.
///
/// The system prompt is fixed when a panel opens and never changes for that conversation.
/// Follow-up rules arrive later as a system turn appended after the reader's first question,
/// so everything before it is sent again byte for byte. That keeps the prompt cache warm and
/// lets Claude's earlier thinking carry over.
public struct PromptBuilder: Sendable {
    public let presets: Presets

    public init(presets: Presets) {
        self.presets = presets
    }

    public var allStyles: [Presets.Style] { presets.styles }

    public func style(id: String, customStyles: [Presets.Style] = []) -> Presets.Style {
        customStyles.first { $0.id == id }
            ?? presets.styles.first { $0.id == id }
            ?? customStyles.first { $0.id == presets.defaultStyle }
            ?? presets.styles.first { $0.id == presets.defaultStyle }
            ?? presets.styles[0]
    }

    public func length(id: String) -> Presets.Length {
        presets.lengths.first { $0.id == id }
            ?? presets.lengths.first { $0.id == presets.defaultLength }
            ?? presets.lengths[0]
    }

    /// Notes are quick at low effort; the detailed length gets a little more thought.
    public func effort(forLength id: String) -> Effort {
        length(id: id).id == "detailed" ? .medium : .low
    }

    public func systemPrompt(document: DocumentContext?, options: PromptOptions) -> String {
        var parts = [presets.system.base]
        let background = options.background.trimmingCharacters(in: .whitespacesAndNewlines)
        if !background.isEmpty {
            parts.append(Self.fill(presets.system.background, ["background": background]))
        }
        parts.append(document.map(documentBlock) ?? presets.system.noDocument)
        parts.append(style(id: options.styleID, customStyles: options.customStyles).instruction)
        parts.append(length(id: options.lengthID).instruction)
        return parts.joined(separator: "\n\n")
    }

    /// The first message: optional nearby text, then the highlight.
    public func explainMessage(selection: String, nearby: String? = nil) -> String {
        let nearby = nearby?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nearbyBlock = nearby.isEmpty ? "" : Self.fill(presets.user.nearbyBlock, ["nearby": nearby])
        return Self.fill(presets.user.explain, [
            "nearbyBlock": nearbyBlock,
            "selection": selection.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
    }

    /// The system turn added once, right after the reader's first follow-up question.
    public var followUpInstruction: String { presets.system.followUp }

    /// The system turn that follows the first question when nothing was highlighted.
    /// It stands in for the follow-up rules for the rest of that conversation.
    public var questionInstruction: String { presets.system.question }

    /// A follow-up question, with passages from the paper in front when the search found some.
    public func followUpMessage(question: String, passages: [String] = []) -> String {
        let passages = passages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let passagesBlock = passages.isEmpty
            ? ""
            : Self.fill(presets.user.passagesBlock, ["passages": passages.joined(separator: "\n\n")])
        return Self.fill(presets.user.followUp, [
            "passagesBlock": passagesBlock,
            "question": question.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
    }

    /// The line the panel shows about the paper it used, or that it found none.
    public func panelNote(document: DocumentContext?) -> String {
        guard let document else { return presets.panelNotes.noDocument }
        return Self.fill(presets.panelNotes.documentFound, ["title": document.title])
    }

    private func documentBlock(_ document: DocumentContext) -> String {
        let glossary = document.glossary.map { "\($0.short): \($0.long)" }.joined(separator: "\n")
        var block = Self.fill(presets.system.document, [
            "title": document.title.trimmingCharacters(in: .whitespacesAndNewlines),
            "abstract": document.abstract?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            "glossary": glossary,
        ])
        block = Self.removeEmptyElements(block)
        if glossary.isEmpty {
            // The sentence explaining the glossary format has nothing to explain.
            block = block.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.hasPrefix("The glossary") }
                .joined(separator: "\n")
        }
        return block.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Replaces each `{{name}}` with its value, or with nothing when there is none.
    /// Values are inserted as they are, so a `{{` inside a highlight stays literal.
    public static func fill(_ template: String, _ values: [String: String]) -> String {
        var result = ""
        var rest = template[...]
        while let open = rest.range(of: "{{") {
            result += rest[..<open.lowerBound]
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.range(of: "}}") else {
                result += rest[open.lowerBound...]
                return result
            }
            let name = afterOpen[..<close.lowerBound].trimmingCharacters(in: .whitespaces)
            result += values[name] ?? ""
            rest = afterOpen[close.upperBound...]
        }
        result += rest
        return result
    }

    /// Drops elements with nothing in them, such as `<abstract></abstract>`, with their line break.
    static func removeEmptyElements(_ text: String) -> String {
        let pattern = #"<([a-z_]+)>\s*</\1>\n?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }
}
