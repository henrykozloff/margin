import Foundation

/// The prompts behind Margin's notes, loaded from `Presets/presets.json`.
/// See `Presets/README.md` for what each piece is for.
public struct Presets: Codable, Sendable, Equatable {
    public struct System: Codable, Sendable, Equatable {
        public var base: String
        public var background: String
        public var document: String
        public var noDocument: String
        public var followUp: String
        /// Added after the first question when the reader asks without highlighting anything.
        public var question: String
    }

    public struct User: Codable, Sendable, Equatable {
        public var explain: String
        public var nearbyBlock: String
        public var followUp: String
        public var passagesBlock: String
    }

    public struct PanelNotes: Codable, Sendable, Equatable {
        public var noDocument: String
        public var documentFound: String
    }

    public struct Length: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        public var instruction: String
        /// A cap sized for the reply alone. Claude Opus 5.5 thinks before it writes, so the
        /// Anthropic provider leaves room for that and relies on `instruction` for length.
        public var maxTokens: Int
    }

    public struct Style: Codable, Sendable, Equatable, Identifiable, Hashable {
        public var id: String
        public var name: String
        public var builtIn: Bool
        public var instruction: String

        public init(id: String, name: String, builtIn: Bool, instruction: String) {
            self.id = id
            self.name = name
            self.builtIn = builtIn
            self.instruction = instruction
        }
    }

    public var version: Int
    public var system: System
    public var user: User
    public var panelNotes: PanelNotes
    public var lengths: [Length]
    public var defaultLength: String
    public var styles: [Style]
    public var defaultStyle: String
    public var customStyleTemplate: Style

    public static func decode(_ data: Data) throws -> Presets {
        try JSONDecoder().decode(Presets.self, from: data)
    }

    public static func load(from url: URL) throws -> Presets {
        try decode(Data(contentsOf: url))
    }
}
