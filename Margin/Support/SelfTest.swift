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
        RunLoop.main.run()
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

        print("A detailed note")
        do {
            UserDefaults.standard.set("detailed", forKey: DefaultsKey.lengthID)
            defer { UserDefaults.standard.removeObject(forKey: DefaultsKey.lengthID) }
            let provider = ScriptedProvider([.reply(["Long."])])
            let (model, session) = makeSession(builder: builder, provider: provider)
            session.start()
            await settle(model)
            check(provider.requests.first?.effort == .medium, "detailed notes use medium effort")
        }

        return failures
    }

    private static func makeSession(builder: PromptBuilder, provider: ScriptedProvider) -> (PanelModel, NoteSession) {
        let service = NoteService(builder: builder, provider: provider,
                                  apiKey: CachedSecret(store: InMemorySecretStore()),
                                  checkKey: { _ in .works })
        let model = PanelModel()
        model.load(Capture(text: "We estimate the employment effect (EE).", anchor: .zero, appName: "Preview",
                           bundleID: "com.apple.Preview", method: .accessibility))
        return (model, NoteSession(service: service, model: model))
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
