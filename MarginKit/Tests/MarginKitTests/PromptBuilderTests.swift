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

    @Test func hasRulesForQuestionsAskedWithoutAHighlight() {
        #expect(builder.questionInstruction == presets.system.question)
        #expect(builder.questionInstruction.contains("not highlighted"))
        #expect(!builder.questionInstruction.contains("{{"))
        #expect(!builder.questionInstruction.contains("\u{2014}"))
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

    @Test func startsWithTheReadersOwnQuestion() {
        var conversation = Conversation(system: "S", effort: .low, question: "q0", rules: "question rules")
        #expect(conversation.turns.map(\.role) == [.user, .system])
        #expect(conversation.isAwaitingReply)

        conversation.record(ChatTurn(role: .assistant, text: "a0"))
        conversation.ask("q1", followUpRules: "follow-up rules")
        // The question rules already cover later questions, so the follow-up rules stay out.
        #expect(conversation.turns.map(\.text) == ["q0", "question rules", "a0", "q1"])

        // A declined later question goes, and the first question and its rules stay.
        conversation.withdrawLastQuestion()
        #expect(conversation.turns.map(\.text) == ["q0", "question rules", "a0"])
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

struct StyleCatalogTests {
    let presets = try! Presets.load(from: PromptBuilderTests.presetsURL)

    @Test func editsABuiltInStyleAndPutsItBack() {
        var catalog = StyleCatalog(presets: presets)
        catalog.setInstruction("Style: very plain.", for: "plain_english")
        #expect(catalog.style(id: "plain_english")?.instruction == "Style: very plain.")
        #expect(catalog.isEdited("plain_english"))

        catalog.reset("plain_english")
        #expect(catalog.style(id: "plain_english")?.instruction == presets.styles[0].instruction)

        catalog.setInstruction("Style: very plain.", for: "plain_english")
        catalog.setInstruction(presets.styles[0].instruction, for: "plain_english")
        #expect(!catalog.isEdited("plain_english"))
    }

    @Test func addsRenamesAndRemovesTheReadersOwnStyles() {
        var catalog = StyleCatalog(presets: presets)
        let first = catalog.addStyle(id: "custom_a")
        let second = catalog.addStyle(id: "custom_b")
        #expect(first.name == "My style")
        #expect(second.name == "My style 2")
        #expect(catalog.styles.suffix(2).map(\.id) == ["custom_a", "custom_b"])

        catalog.rename("custom_a", to: "Like a pirate")
        catalog.setInstruction("Style: arr.", for: "custom_a")
        #expect(catalog.style(id: "custom_a") == Presets.Style(id: "custom_a", name: "Like a pirate", builtIn: false, instruction: "Style: arr."))

        catalog.removeStyle("custom_a")
        #expect(catalog.style(id: "custom_a") == nil)
        catalog.rename("plain_english", to: "Nope")
        #expect(catalog.style(id: "plain_english")?.name == presets.styles[0].name)
    }

    @Test func picksTheStyleForAnApp() {
        var catalog = StyleCatalog(presets: presets)
        catalog.addStyle(id: "custom_a")
        let apps = ["com.apple.Preview": "technical", "com.google.Chrome": "custom_gone", "org.zotero.zotero": "custom_a"]
        #expect(catalog.styleID(forApp: "com.apple.Preview", appStyles: apps, defaultID: "analogy") == "technical")
        #expect(catalog.styleID(forApp: "org.zotero.zotero", appStyles: apps, defaultID: "analogy") == "custom_a")
        #expect(catalog.styleID(forApp: "com.google.Chrome", appStyles: apps, defaultID: "analogy") == "analogy")
        #expect(catalog.styleID(forApp: nil, appStyles: apps, defaultID: nil) == "plain_english")
        #expect(catalog.styleID(forApp: nil, appStyles: apps, defaultID: "custom_gone") == "plain_english")
    }

    @Test func editedStylesReachThePrompt() {
        var catalog = StyleCatalog(presets: presets)
        catalog.setInstruction("Style: edited technical.", for: "technical")
        let builder = PromptBuilder(presets: presets)
        let system = builder.systemPrompt(document: nil, options: PromptOptions(styleID: "technical", lengthID: "short", customStyles: catalog.styles))
        #expect(system.contains("Style: edited technical."))
        #expect(!system.contains(presets.styles[1].instruction))
    }

    @Test func dropsStaleEditsWhenLoading() {
        let catalog = StyleCatalog(presets: presets, edits: ["plain_english": presets.styles[0].instruction, "gone": "x"])
        #expect(catalog.edits.isEmpty)
    }
}
