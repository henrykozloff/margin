import Foundation
import Testing
@testable import MarginKit

/// Tests against the real `Presets/presets.json` at the top of the repository.
struct PromptBuilderTests {
    static let presetsURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // MarginKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // MarginKit
        .deletingLastPathComponent() // repository
        .appendingPathComponent("Presets/presets.json")

    let builder: PromptBuilder
    let presets: Presets

    init() throws {
        presets = try Presets.load(from: Self.presetsURL)
        builder = PromptBuilder(presets: presets)
    }

    @Test func loadsTheFiveStylesAndThreeLengths() {
        #expect(presets.styles.map(\.id) == ["plain_english", "technical", "define_terms", "with_example", "analogy"])
        #expect(presets.lengths.map(\.id) == ["one_line", "short", "detailed"])
        #expect(presets.defaultStyle == "plain_english")
        #expect(presets.defaultLength == "short")
    }

    @Test func buildsTheSystemPromptInOrder() {
        let options = PromptOptions(styleID: "technical", lengthID: "detailed", background: "econ + stats student at Penn")
        let system = builder.systemPrompt(document: nil, options: options)
        let parts = system.components(separatedBy: "\n\n")

        #expect(system.hasPrefix(presets.system.base))
        #expect(system.contains("About the reader: econ + stats student at Penn"))
        #expect(system.contains(presets.system.noDocument))
        #expect(parts.last == presets.lengths[2].instruction)
        #expect(parts.dropLast().last == presets.styles[1].instruction)
        #expect(!system.contains("{{"))
    }

    @Test func leavesOutAnEmptyBackground() {
        let system = builder.systemPrompt(document: nil, options: PromptOptions(styleID: "plain_english", lengthID: "short", background: "  \n"))
        #expect(!system.contains("About the reader"))
    }

    @Test func fallsBackToTheDefaultStyleAndLength() {
        let options = PromptOptions(styleID: "missing", lengthID: "missing")
        let system = builder.systemPrompt(document: nil, options: options)
        #expect(system.contains(presets.styles[0].instruction))
        #expect(system.hasSuffix(presets.lengths[1].instruction))
    }

    @Test func usesACustomStyle() {
        let mine = Presets.Style(id: "custom_1", name: "Mine", builtIn: false, instruction: "Style: like a pirate.")
        let system = builder.systemPrompt(document: nil, options: PromptOptions(styleID: "custom_1", lengthID: "short", customStyles: [mine]))
        #expect(system.contains("Style: like a pirate."))
    }

    @Test func includesThePaperWhenThereIsOne() {
        let document = DocumentContext(title: "Minimum Wages and Employment", abstract: "We study county pairs.",
                                       glossary: [.init(short: "EE", long: "employment effect"), .init(short: "MW", long: "minimum wage")])
        let system = builder.systemPrompt(document: document, options: PromptOptions(styleID: "plain_english", lengthID: "short"))
        #expect(system.contains("<document_title>Minimum Wages and Employment</document_title>"))
        #expect(system.contains("<abstract>We study county pairs.</abstract>"))
        #expect(system.contains("<glossary>\nEE: employment effect\nMW: minimum wage\n</glossary>"))
        #expect(system.contains("The glossary lists abbreviations"))
        #expect(!system.contains(presets.system.noDocument))
    }

    @Test func dropsAnEmptyAbstractAndGlossary() {
        let document = DocumentContext(title: "Untitled draft")
        let system = builder.systemPrompt(document: document, options: PromptOptions(styleID: "plain_english", lengthID: "short"))
        #expect(system.contains("<document_title>Untitled draft</document_title>"))
        #expect(!system.contains("<abstract>"))
        #expect(!system.contains("<glossary>"))
        #expect(!system.contains("The glossary lists"))
    }

    @Test func wrapsTheHighlightAndNearbyText() {
        #expect(builder.explainMessage(selection: "  EE rises.\n") == "<highlight>\nEE rises.\n</highlight>\n\nWrite the margin note for the highlighted passage.")
        let withNearby = builder.explainMessage(selection: "EE rises.", nearby: "Table 2 shows EE.")
        #expect(withNearby.hasPrefix("<nearby_text>\nTable 2 shows EE.\n</nearby_text>\n\n<highlight>"))
    }

    @Test func keepsBracesInsideAHighlightLiteral() {
        #expect(builder.explainMessage(selection: "Let {{x}} be fixed.").contains("Let {{x}} be fixed."))
    }

    @Test func buildsFollowUpMessages() {
        #expect(builder.followUpMessage(question: " How is this used today? ") == "How is this used today?")
        let withPassages = builder.followUpMessage(question: "Why pairs?", passages: ["Pairs share shocks.", " "])
        #expect(withPassages == "<relevant_passages>\nPairs share shocks.\n</relevant_passages>\n\nWhy pairs?")
    }

    @Test func picksMoreEffortOnlyForDetailedNotes() {
        #expect(builder.effort(forLength: "one_line") == .low)
        #expect(builder.effort(forLength: "short") == .low)
        #expect(builder.effort(forLength: "detailed") == .medium)
    }

    @Test func saysWhichPaperItUsed() {
        #expect(builder.panelNote(document: nil) == "No document found. Explaining the selection alone.")
        #expect(builder.panelNote(document: DocumentContext(title: "Paper")) == "Using Paper as context.")
    }
}

struct ConversationTests {
    @Test func addsFollowUpRulesOnceAfterTheFirstQuestion() {
        var conversation = Conversation(system: "S", effort: .low, firstMessage: "highlight")
        conversation.record(ChatTurn(role: .assistant, text: "note"))
        conversation.ask("q1", followUpRules: "rules")
        conversation.record(ChatTurn(role: .assistant, text: "a1"))
        conversation.ask("q2", followUpRules: "rules")

        #expect(conversation.turns.map(\.role) == [.user, .assistant, .user, .system, .assistant, .user])
        #expect(conversation.turns.map(\.text) == ["highlight", "note", "q1", "rules", "a1", "q2"])
        #expect(conversation.isAwaitingReply)
        #expect(conversation.request.system == "S")
    }

    @Test func takesBackADeclinedQuestionWithItsRules() {
        var conversation = Conversation(system: "S", effort: .low, firstMessage: "highlight")
        conversation.record(ChatTurn(role: .assistant, text: "note"))
        conversation.ask("q1", followUpRules: "rules")
        conversation.withdrawLastQuestion()
        #expect(conversation.turns.map(\.text) == ["highlight", "note"])
        #expect(!conversation.isAwaitingReply)

        // The next question brings the rules again.
        conversation.ask("q2", followUpRules: "rules")
        #expect(conversation.turns.map(\.text) == ["highlight", "note", "q2", "rules"])
    }

    @Test func neverRemovesTheFirstMessage() {
        var conversation = Conversation(system: "S", effort: .low, firstMessage: "highlight")
        conversation.withdrawLastQuestion()
        #expect(conversation.turns.map(\.text) == ["highlight"])
    }

    @Test func survivesASaveAndLoad() throws {
        var conversation = Conversation(system: "S", effort: .medium, firstMessage: "highlight")
        conversation.record(ChatTurn(role: .assistant, text: "note",
                                     providerContent: ProviderContent(provider: "anthropic", blocks: [["type": "text", "text": "note"]])))
        let data = try JSONEncoder().encode(conversation)
        #expect(try JSONDecoder().decode(Conversation.self, from: data) == conversation)
    }
}

struct JSONValueTests {
    @Test func roundTripsWithSortedKeys() throws {
        let value: JSONValue = ["b": [1, 2.5, "x", true, nil], "a": ["nested": "yes"]]
        let data = try value.encoded()
        #expect(String(decoding: data, as: UTF8.self) == #"{"a":{"nested":"yes"},"b":[1,2.5,"x",true,null]}"#)
        #expect(try JSONValue.parse(data) == value)
    }

    @Test func keepsBooleansAndNumbersApart() throws {
        #expect(try JSONValue.parse(Data("[true, 1, 0, false]".utf8)) == [true, 1, 0, false])
    }
}
