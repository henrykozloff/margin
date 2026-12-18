#if DEBUG
import AppKit
import MarginKit

/// Debug builds only. `Margin --self-test` runs the panel's note and follow-up flow against a
/// scripted provider, with the real presets and prompt builder, prints what happened and quits.
/// It covers the app side of streaming and follow-ups without an API key or Accessibility access.
@MainActor
enum SelfTest {
    static func runIfRequested() -> Bool {
        guard CommandLine.arguments.contains("--self-test") else { return false }
        Task { @MainActor in
            let failures = await run()
            print(failures == 0 ? "Self-test passed." : "Self-test: \(failures) failed.")
            exit(failures == 0 ? 0 : 1)
        }
        // The app's own event loop, so the mouse events the panel test posts are delivered
        // through the window the way real ones are.
        NSApplication.shared.run()
        return true
    }

    private static var failures = 0

    private static func check(_ condition: Bool, _ label: String, _ detail: @autoclosure () -> String = "") {
        if condition {
            print("  ok    \(label)")
        } else {
            failures += 1
            print("  FAIL  \(label) \(detail())")
        }
    }

    static func run() async -> Int {
        guard let url = Bundle.main.url(forResource: "presets", withExtension: "json"),
              let presets = try? Presets.load(from: url) else {
            print("  FAIL  presets.json is missing from the bundle")
            return 1
        }
        let builder = PromptBuilder(presets: presets)

        print("A note, then follow-ups")
        do {
            let provider = ScriptedProvider([
                .reply(["The authors ", "compare border counties."]),
                .reply(["Mostly in ", "minimum wage studies."]),
                .refusal,
                .failure(.api(APIFailure(status: 529, type: "overloaded_error"))),
                .reply(["It sets the comparison."]),
            ])
            let (model, session) = makeSession(builder: builder, provider: provider)
            session.start()
            check(model.exchanges.count == 1 && model.exchanges[0].state == .waiting, "the note starts out waiting")
            await settle(model)
            check(model.exchanges[0].state == .done, "the note finishes", "\(model.exchanges[0].state)")
            check(model.exchanges[0].answer == "The authors compare border counties.", "the streamed pieces join up", model.exchanges[0].answer)
            check(model.hasNote && model.canAsk, "the follow-up box opens")

            let first = provider.requests[0]
            check(first.turns.count == 1 && first.turns[0].role == .user, "the first request is one user turn")
            check(first.turns[0].text.contains("<highlight>\nWe estimate the employment effect (EE).\n</highlight>"), "the highlight is wrapped")
            check(first.system.contains(presets.system.noDocument), "no document yet, and the prompt says so")
            check(first.effort == .low, "short notes use low effort")

            session.ask("  How is this used today? ")
            check(!model.canAsk, "no second question while an answer is coming")
            await settle(model)
            check(model.exchanges.count == 2 && model.exchanges[1].question == "How is this used today?", "the question shows, trimmed")
            check(model.exchanges[1].answer == "Mostly in minimum wage studies.", "the answer streams under it")
            let second = provider.requests[1]
            check(second.system == first.system, "the system prompt never changes")
            check(second.turns.map(\.role) == [.user, .assistant, .user, .system], "the follow-up rules come once, after the question",
                  "\(second.turns.map(\.role))")
            check(second.turns[1].text == "The authors compare border counties.", "the note goes back exactly")
            check(second.turns[3].text == builder.followUpInstruction, "the rules are the preset's")

            session.ask("Something declined")
            await settle(model)
            check(model.exchanges[2].state == .declined && model.exchanges[2].answer.isEmpty, "a declined answer shows as declined, without text")

            session.ask("A question that fails")
            await settle(model)
            check(model.exchanges[3].state == .failed(LLMError.api(APIFailure(status: 529, type: "overloaded_error")).userMessage),
                  "a failed answer shows the error", "\(model.exchanges[3].state)")
            let fourth = provider.requests[3]
            check(fourth.turns.map(\.text).contains("Something declined") == false, "the declined question was taken back")

            session.ask("Why border counties?")
            await settle(model)
            check(model.exchanges.count == 4, "a new question replaces the failed one", "\(model.exchanges.count)")
            check(model.exchanges[3].question == "Why border counties?" && model.exchanges[3].state == .done, "and gets its answer")
            let fifth = provider.requests[4]
            check(fifth.turns.map(\.role) == [.user, .assistant, .user, .system, .assistant, .user],
                  "only answered questions stay, with the rules where they first went", "\(fifth.turns.map(\.role))")
            check(fifth.turns.last?.text == "Why border counties?", "the new question goes last")
            check(fifth.turns.filter { $0.role == .system }.count == 1, "the rules are sent once")
        }

        print("No API key yet")
        do {
            let provider = ScriptedProvider([.failure(.missingAPIKey), .reply(["Now it works."])])
            let (model, session) = makeSession(builder: builder, provider: provider)
            session.start()
            await settle(model)
            check(model.exchanges[0].state == .needsKey, "the panel asks for a key")
            check(!model.hasNote, "no follow-up box without a note")
            session.retryIfWaitingForKey()
            await settle(model)
            check(model.exchanges[0].state == .done && model.exchanges[0].answer == "Now it works.", "saving a key picks the note up")
        }

        print("A refused note, a cut-short note, an empty reply")
        do {
            let provider = ScriptedProvider([.refusal, .cutShort(["Half of"]), .reply([])])
            let (model, session) = makeSession(builder: builder, provider: provider)
            session.start()
            await settle(model)
            check(model.exchanges[0].state == .declined, "a refused note shows as declined")
            check(!model.hasNote, "no follow-up box after a refusal")
            session.start()
            await settle(model)
            check(model.exchanges[0].state == .cutShort && model.exchanges[0].answer == "Half of", "a note at the token ceiling keeps its text")
            check(model.hasNote, "follow-ups still open after a cut-short note")
            session.start()
            await settle(model)
            check(model.exchanges[0].state == .failed("Claude's reply came back empty. Try again."), "an empty reply is an error", "\(model.exchanges[0].state)")
        }

        print("Closing the panel mid-note")
        do {
            let provider = ScriptedProvider([.slow(["One ", "two ", "three ", "four"])])
            let (model, session) = makeSession(builder: builder, provider: provider)
            session.start()
            try? await Task.sleep(for: .milliseconds(120))
            session.cancel()
            let shown = model.exchanges[0].answer
            try? await Task.sleep(for: .milliseconds(400))
            check(model.exchanges[0].answer == shown, "nothing arrives after the panel closes", "\(shown) → \(model.exchanges[0].answer)")
        }

        print("With the paper as context")
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("margin-self-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let brief = await PaperLibrary(folder: folder).brief(forText: samplePaper, title: "Minimum Wages and Employment Across State Borders",
                                                                 source: URL(fileURLWithPath: "/tmp/mw.pdf"))
            let provider = ScriptedProvider([.reply(["A note."]), .reply(["Restaurants."]), .reply(["Again."])])
            let (model, session) = makeSession(builder: builder, provider: provider,
                                               selection: "The EE is the difference in employment growth between the two sides",
                                               document: .found(brief))
            session.start()
            check(model.document == .looking, "the panel looks for the paper first")
            await settle(model)
            check(model.document == .found(title: "Minimum Wages and Employment Across State Borders"), "the header shows the paper's title")
            let first = provider.requests[0]
            check(first.system.contains("Minimum Wages and Employment Across State Borders"), "the system prompt names the paper")
            check(first.system.contains("EE: employment effect") && first.system.contains("MW: minimum wage"), "and lists its abbreviations")
            check(first.system.contains("We estimate the employment effect"), "and carries the abstract")
            check(!first.system.contains(presets.system.noDocument), "and doesn't claim there's no document")
            check(first.turns[0].text.contains("<nearby_text>") && first.turns[0].text.contains("The EE is the difference"),
                  "the note gets the text around the highlight")

            session.ask("Which industries show earnings gains?")
            await settle(model)
            let second = provider.requests[1].turns
            let question = second[second.count - 2].text
            check(question.contains("<relevant_passages>"), "a follow-up brings matching passages", question)
            check(question.hasSuffix("Which industries show earnings gains?"), "with the question after them")
            check(second[0].text == first.turns[0].text, "the first message goes back unchanged")

            session.ask("Which industries show earnings gains?")
            await settle(model)
            let third = provider.requests[2].turns.last { $0.role == .user }?.text ?? ""
            check(!third.contains("Restaurants show the largest earnings gains"), "passages already sent aren't sent again", third)
        }

        print("History")
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("margin-self-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let brief = await PaperLibrary(folder: folder).brief(forText: samplePaper, title: "Minimum Wages and Employment Across State Borders",
                                                                 source: URL(fileURLWithPath: "/tmp/mw.pdf"))
            let history = HistoryStore(url: folder.appendingPathComponent("History.store"))
            let provider = ScriptedProvider([
                .reply(["A note."]), .reply(["Restaurants."]),
                .failure(.connection("offline")), .reply(["Teens."]),
                .slow(["Never ", "quite ", "finished ", "this"]),
                .refusal, .cutShort(["Half"]),
            ])
            let (model, session) = makeSession(builder: builder, provider: provider,
                                               selection: "The EE is the difference in employment growth between the two sides",
                                               document: .found(brief), history: history)
            session.start()
            check(history.entries.isEmpty, "nothing is kept before the note finishes")
            await settle(model)
            check(history.entries.count == 1, "a finished note is kept", "\(history.entries.count)")
            let kept = history.entries.first
            check(kept?.paper == HistoryEntry.Paper(title: "Minimum Wages and Employment Across State Borders", source: "/tmp/mw.pdf"),
                  "with its paper", "\(String(describing: kept?.paper))")
            check(kept?.selection == "The EE is the difference in employment growth between the two sides" && kept?.note == "A note."
                  && kept?.styleName == "Plain English" && kept?.appName == "Preview", "and its highlight, note, style and app")

            session.ask("Which industries gain?")
            await settle(model)
            session.ask("And teens?")
            await settle(model)
            check(model.exchanges.last?.state == .failed(LLMError.connection("offline").userMessage), "a follow-up can fail")
            session.ask("And teens, again?")
            await settle(model)
            let updated = history.entries.first
            check(history.entries.count == 1 && updated?.id == kept?.id, "follow-ups update the same note")
            check(updated?.followUps.map(\.question) == ["Which industries gain?", "And teens, again?"]
                  && updated?.followUps.map(\.answer) == ["Restaurants.", "Teens."],
                  "answered follow-ups are kept, failed ones aren't", "\(String(describing: updated?.followUps))")

            session.start()
            try? await Task.sleep(for: .milliseconds(150))
            session.cancel()
            try? await Task.sleep(for: .milliseconds(300))
            check(history.entries.count == 1, "a note closed halfway isn't kept")

            session.start()
            await settle(model)
            check(history.entries.count == 1, "a declined note isn't kept")

            session.start()
            await settle(model)
            check(history.entries.count == 2 && history.entries.first?.exchanges.first?.cutShort == true && history.entries.first?.id != kept?.id,
                  "a cut-short note is kept as a new note, marked as cut short")

            let reopened = HistoryStore(url: folder.appendingPathComponent("History.store"))
            check(reopened.entries == history.entries, "history is still there after a restart")
            let groups = HistoryIndex.groups(reopened.entries, matching: "teens")
            check(groups.count == 1 && groups[0].entries.count == 1 && groups[0].total == 2, "and can be searched")
        }

        print("Without a paper")
        do {
            let provider = ScriptedProvider([.reply(["A note."]), .reply(["A note."])])
            let (model, session) = makeSession(builder: builder, provider: provider, document: .notFound)
            session.start()
            await settle(model)
            check(model.document == .none(builder.panelNote(document: nil)), "the panel says it's explaining the selection alone")
            check(provider.requests[0].system.contains(presets.system.noDocument), "and so does the prompt")
            check(!provider.requests[0].turns[0].text.contains("<nearby_text>"), "with no nearby text")

            let (scanned, scannedSession) = makeSession(builder: builder, provider: provider, document: .noText(title: "Scan"))
            scannedSession.start()
            await settle(scanned)
            check(scanned.document == .none("This document has no text Margin can read. Explaining the selection alone."),
                  "a scanned PDF says it has no text")
        }

        print("Finding documents by window title")
        do {
            check(DocumentLocator.pdfFileName(in: "Smith 2020 - Minimum wages.pdf - Adobe Acrobat Reader (64-bit)") == "Smith 2020 - Minimum wages.pdf",
                  "Acrobat Reader's title names the file")
            check(DocumentLocator.pdfFileName(in: "Inbox (3) - Mail") == nil, "a title without a PDF names none")

            let storage = FileManager.default.temporaryDirectory.appendingPathComponent("margin-zotero-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: storage) }
            let wanted = storage.appendingPathComponent("ABCD1234/Dube et al. - 2010 - Minimum Wage Effects Across State Borders.pdf")
            let other = storage.appendingPathComponent("EFGH5678/Card and Krueger - 1994 - Minimum Wages and Employment.pdf")
            for file in [wanted, other] {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: file.path, contents: Data("%PDF-1.4".utf8))
            }
            let lookup = ZoteroLookup(storage: storage)
            let match = await lookup.pdf(matchingTitle: "Minimum Wage Effects Across State Borders - Zotero")
            check(match?.lastPathComponent == wanted.lastPathComponent, "Zotero's reader title finds its attachment", match?.path ?? "nil")
            check(await lookup.pdf(matchingTitle: "Deep Residual Learning for Image Recognition") == nil, "an unrelated title finds nothing")
        }

        print("Settings")
        do {
            let settings = scratchSettings(presets)
            settings.lengthID = "detailed"
            settings.background = "econ + stats student at Penn"
            settings.catalog.setInstruction("Style: edited technical style.", for: "technical")
            settings.appStyles["com.apple.Preview"] = "technical"
            let mine = settings.catalog.addStyle()
            settings.catalog.setInstruction("Style: like a pirate.", for: mine.id)
            settings.appStyles["org.zotero.zotero"] = mine.id

            let provider = ScriptedProvider([.reply(["Long."]), .reply(["Arr."]), .reply(["Plain."])])
            let (model, session) = makeSession(builder: builder, provider: provider, settings: settings)
            session.start()
            await settle(model)
            let first = provider.requests[0]
            check(first.effort == .medium, "detailed notes use medium effort")
            check(first.system.hasSuffix(presets.lengths.first { $0.id == "detailed" }!.instruction), "the length goes last")
            check(first.system.contains("econ + stats student at Penn"), "the background goes in")
            check(first.system.contains("Style: edited technical style."), "Preview uses its own style, as edited")

            let (zotero, zoteroSession) = makeSession(builder: builder, provider: provider, settings: settings, bundleID: "org.zotero.zotero")
            zoteroSession.start()
            await settle(zotero)
            check(provider.requests[1].system.contains("Style: like a pirate."), "Zotero uses the reader's own style")

            settings.removeStyle(mine.id)
            check(settings.appStyles["org.zotero.zotero"] == nil, "deleting a style clears apps that used it")
            let (chrome, chromeSession) = makeSession(builder: builder, provider: provider, settings: settings, bundleID: "com.google.Chrome")
            chromeSession.start()
            await settle(chrome)
            check(provider.requests[2].system.contains(presets.styles[0].instruction), "other apps use the default style")

            let reloaded = SettingsStore(presets: presets, defaults: UserDefaults(suiteName: "com.hkozloff4.margin.self-test")!)
            check(reloaded.catalog.isEdited("technical") && reloaded.background == "econ + stats student at Penn"
                  && reloaded.lengthID == "detailed" && reloaded.appStyles["com.apple.Preview"] == "technical",
                  "settings survive a restart")
            UserDefaults().removePersistentDomain(forName: "com.hkozloff4.margin.self-test")
        }

        print("Asking with nothing highlighted")
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("margin-self-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            let brief = await PaperLibrary(folder: folder).brief(forText: samplePaper, title: "Minimum Wages and Employment Across State Borders",
                                                                 source: URL(fileURLWithPath: "/tmp/mw.pdf"))
            let history = HistoryStore()
            let provider = ScriptedProvider([.reply(["Restaurants gain the most."]), .reply(["Teens."]), .refusal, .reply(["Second try."])])
            let service = NoteService(settings: scratchSettings(presets), history: history, provider: provider,
                                      apiKey: CachedSecret(store: InMemorySecretStore()),
                                      checkKey: { _ in .works },
                                      findDocument: { capture in
                                          // Slow enough that the first question gets asked before the paper is found.
                                          try? await Task.sleep(for: .milliseconds(150))
                                          return capture.processID == nil ? .notFound : .found(brief)
                                      })
            let model = PanelModel()
            let session = NoteSession(service: service, model: model)
            model.load(question: Capture(text: "", anchor: .zero, appName: "Preview", bundleID: "com.apple.Preview",
                                         processID: 1, method: .accessibility))
            session.startQuestion()
            check(model.asksFirst && model.exchanges.isEmpty && model.showsAskField && model.canAsk,
                  "the panel opens with an empty question box")
            check(model.askPrompt == "Ask a question", "asking for a question while the paper is looked for", model.askPrompt)

            session.ask("Which industries show earnings gains?")
            check(model.exchanges.count == 1 && model.exchanges[0].question == "Which industries show earnings gains?"
                  && model.exchanges[0].state == .waiting, "a question asked straight away waits for the paper")
            check(provider.requests.isEmpty, "and nothing goes out until it's found")
            await settle(model)
            check(model.document == .found(title: "Minimum Wages and Employment Across State Borders"), "the header shows the paper's title")
            check(model.exchanges[0].state == .done && model.exchanges[0].answer == "Restaurants gain the most.",
                  "the answer comes in under the question", "\(model.exchanges[0].state)")
            let first = provider.requests.first
            check(first?.system.contains("Minimum Wages and Employment Across State Borders") == true, "the paper is the context")
            check(first?.turns.map(\.role) == [.user, .system], "the question goes first, then the rules for questions")
            check(first?.turns.last?.text == presets.system.question, "and those rules come from the presets")
            let asked = first?.turns.first?.text ?? ""
            check(asked.contains("<relevant_passages>") && asked.hasSuffix("Which industries show earnings gains?"),
                  "passages that match the question go with it", asked)
            check(!asked.contains("<highlight>"), "and there's no highlight")

            session.ask("And for teens?")
            await settle(model)
            check(model.exchanges.count == 2 && model.exchanges[1].answer == "Teens.", "follow-ups work as usual")
            check(provider.requests[1].turns.filter { $0.role == .system }.count == 1, "without adding the follow-up rules on top")
            check(history.entries.first?.selection == "" && history.entries.first?.exchanges.first?.question == "Which industries show earnings gains?"
                  && history.entries.first?.exchanges.count == 2, "history keeps the questions, with no highlight")

            let other = PanelModel()
            let otherSession = NoteSession(service: service, model: other)
            other.load(question: Capture(text: "", anchor: .zero, appName: nil, bundleID: nil, processID: nil, method: .accessibility))
            otherSession.startQuestion()
            check(other.document == .none("No document found. Claude will answer without one."),
                  "with no app in front, it says there's no document", "\(other.document)")
            otherSession.ask("What is a border-pair design?")
            await settle(other)
            check(other.exchanges.count == 1 && other.exchanges[0].state == .declined && other.canAsk,
                  "a declined first question leaves the box open")
            otherSession.ask("What is a border-pair design, briefly?")
            await settle(other)
            check(other.exchanges.count == 1 && other.exchanges[0].answer == "Second try.", "asking again replaces it")
            check(provider.requests.last?.turns.count == 2, "in a fresh conversation")
        }

        print("Moving the panel")
        do {
            let long = String(repeating: "The comparison holds local labor markets fixed, so the estimate reflects the wage floor itself. ", count: 10)
            let provider = ScriptedProvider([.reply([long])])
            let service = NoteService(settings: scratchSettings(presets), history: HistoryStore(), provider: provider,
                                      apiKey: CachedSecret(store: InMemorySecretStore()),
                                      checkKey: { _ in .works },
                                      findDocument: { _ in .notFound })
            let panel = PanelController(service: service)
            panel.model.load(Capture(text: "We estimate the employment effect (EE).", anchor: .zero, appName: "Preview",
                                     bundleID: "com.apple.Preview", processID: 1, method: .accessibility))
            panel.startNote()
            await settle(panel.model)
            panel.placeOffscreen()
            let size = panel.window.frame.size
            check(!panel.model.isPinned, "the panel starts out unpinned")
            // Window coordinates start at the bottom left. The top line is the header; the middle
            // of a panel holding a long note is the note's text, inside the scroll view.
            let header = CGPoint(x: 60, y: size.height - Theme.padding - 6)
            let middle = CGPoint(x: size.width / 2, y: size.height / 2)
            let path = (1...10).map { CGVector(dx: Double($0) * 6, dy: Double($0) * -2) }

            var before = panel.dragUpdates
            await press(panel, at: middle, moving: [])
            check(panel.dragUpdates == before, "a click without moving isn't a drag")

            before = panel.dragUpdates
            await press(panel, at: header, moving: path)
            check(panel.dragUpdates > before, "dragging the header moves an unpinned panel")

            before = panel.dragUpdates
            await press(panel, at: middle, moving: path)
            let target = panel.view(at: middle).map { String(describing: type(of: $0)) } ?? "nothing"
            check(panel.dragUpdates > before, "dragging the note's text moves it too",
                  "(no drag updates; the press landed on \(target))")
            panel.close()
        }

        return failures
    }

    /// Presses at `start`, in window coordinates, moves by each offset in turn and lets go. The
    /// events are posted to the app's queue, so the window hands them out as it would real ones.
    private static func press(_ panel: PanelController, at start: CGPoint, moving offsets: [CGVector]) async {
        let window = panel.window
        let now = ProcessInfo.processInfo.systemUptime
        let steps: [(NSEvent.EventType, CGVector)] = [(.leftMouseDown, .zero)]
            + offsets.map { (.leftMouseDragged, $0) }
            + [(.leftMouseUp, offsets.last ?? .zero)]
        for (index, (type, offset)) in steps.enumerated() {
            guard let event = NSEvent.mouseEvent(
                with: type, location: CGPoint(x: start.x + offset.dx, y: start.y + offset.dy),
                modifierFlags: [], timestamp: now + Double(index) * 0.016,
                windowNumber: window.windowNumber, context: nil, eventNumber: index, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
        try? await Task.sleep(for: .milliseconds(300))
    }

    private static func makeSession(builder: PromptBuilder, provider: ScriptedProvider,
                                    selection: String = "We estimate the employment effect (EE).",
                                    document: DocumentLookup = .notFound,
                                    settings: SettingsStore? = nil,
                                    history: HistoryStore? = nil,
                                    bundleID: String = "com.apple.Preview") -> (PanelModel, NoteSession) {
        let service = NoteService(settings: settings ?? scratchSettings(builder.presets), history: history ?? HistoryStore(), provider: provider,
                                  apiKey: CachedSecret(store: InMemorySecretStore()),
                                  checkKey: { _ in .works },
                                  findDocument: { _ in document })
        let model = PanelModel()
        model.load(Capture(text: selection, anchor: .zero, appName: "Preview",
                           bundleID: bundleID, processID: 1, method: .accessibility))
        return (model, NoteSession(service: service, model: model))
    }

    /// Settings kept in a throwaway defaults domain, so the self-test never touches the real ones.
    private static func scratchSettings(_ presets: Presets) -> SettingsStore {
        let suite = "com.hkozloff4.margin.self-test"
        UserDefaults().removePersistentDomain(forName: suite)
        return SettingsStore(presets: presets, defaults: UserDefaults(suiteName: suite)!)
    }

    /// A short paper, long enough that the results section isn't next to the method.
    static var samplePaper: String {
        let filler = (1...3).map { index in
            "Appendix note \(index). " + String(repeating: "County characteristics such as population density, commuting patterns and local prices are summarized here for the robustness checks. ", count: 12)
        }
        return ([
            "Minimum Wages and Employment Across State Borders",
            "Abstract\nWe estimate the employment effect (EE) of the minimum wage (MW) using contiguous county pairs that straddle state borders. Our estimates show small effects on teen employment and earnings.",
            "1 Introduction\nThe debate over the minimum wage turns on whether higher wage floors cost jobs. Earlier studies compared states with different policies, but states differ in many ways. We compare neighboring counties instead, because they share local labor market shocks.",
            "2 Data and Method\nOur sample covers every county pair along a state border from 1990 to 2016. The EE is the difference in employment growth between the two sides after one side raises its MW. Table 2 reports the estimates by sector.",
        ] + filler + [
            "3 Results\nRestaurants show the largest earnings gains and no measurable job losses. The estimates are robust to dropping pairs with large commuting flows.",
        ]).joined(separator: "\n\n")
    }

    /// Waits until no answer is still coming.
    private static func settle(_ model: PanelModel) async {
        for _ in 0..<200 {
            try? await Task.sleep(for: .milliseconds(10))
            if !(model.exchanges.last?.isBusy ?? false) { return }
        }
    }
}

/// Plays back canned replies in order and records every request.
final class ScriptedProvider: LLMProvider, @unchecked Sendable {
    enum Script {
        case reply([String])
        case cutShort([String])
        case refusal
        case failure(LLMError)
        case slow([String])
    }

    private let lock = NSLock()
    private var scripts: [Script]
    private var received: [LLMRequest] = []

    init(_ scripts: [Script]) {
        self.scripts = scripts
    }

    var requests: [LLMRequest] { lock.withLock { received } }

    func reply(to request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error> {
        let script: Script = lock.withLock {
            received.append(request)
            return scripts.isEmpty ? .failure(.badResponse("No more scripted replies.")) : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                func finish(_ pieces: [String], _ stop: StopReason, delay: Duration) async throws {
                    continuation.yield(.started(model: "scripted"))
                    for piece in pieces {
                        try await Task.sleep(for: delay)
                        continuation.yield(.text(piece))
                    }
                    let text = stop == .refusal(category: nil) ? "" : pieces.joined()
                    let turn = ChatTurn(role: .assistant, text: text)
                    continuation.yield(.finished(LLMReply(turn: turn, model: "scripted", stopReason: stop, usage: TokenUsage())))
                    continuation.finish()
                }
                do {
                    switch script {
                    case .reply(let pieces): try await finish(pieces, .endTurn, delay: .milliseconds(5))
                    case .cutShort(let pieces): try await finish(pieces, .maxTokens, delay: .milliseconds(5))
                    case .refusal: try await finish(["Partial text that must not show"], .refusal(category: nil), delay: .milliseconds(5))
                    case .slow(let pieces): try await finish(pieces, .endTurn, delay: .milliseconds(100))
                    case .failure(let error): continuation.finish(throwing: error)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
#endif
