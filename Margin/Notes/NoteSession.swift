import Foundation
import MarginKit
import os

/// One note and the questions after it, as the panel shows them.
struct Exchange: Identifiable, Equatable {
    enum State: Equatable {
        /// Sent, nothing back yet.
        case waiting
        /// Text is arriving.
        case writing
        case done
        /// The reply hit the token ceiling before it finished.
        case cutShort
        /// Claude declined. Any partial text is dropped.
        case declined
        /// No API key has been saved yet.
        case needsKey
        case failed(String)
    }

    let id = UUID()
    /// The reader's question, or nil for the note on a highlight.
    var question: String?
    var answer = ""
    var state = State.waiting

    var isBusy: Bool { state == .waiting || state == .writing }
}

/// Writes one panel's note, and answers its follow-up questions, by streaming from the provider.
@MainActor
final class NoteSession {
    private let service: NoteService
    private weak var model: PanelModel?
    private var conversation: Conversation?
    private var task: Task<Void, Never>?
    /// The paper, when one was found.
    private(set) var brief: PaperBrief?
    /// Passages of the paper already in the conversation, so follow-ups don't send them twice.
    private var sentChunks: Set<Int> = []
    /// The passages each follow-up brought, to take back if the question is withdrawn.
    private var chunksByExchange: [UUID: Set<Int>] = [:]
    /// This note's place in history, once its first reply has finished.
    private(set) var historyID: UUID?
    private var startedAt = Date()
    private var styleName = ""
    /// False while the paper is still being looked for, in a panel opened to ask a question.
    private var lookupDone = true
    /// A first question asked before that lookup finished. It goes out once it has.
    private var pendingQuestion: String?

    init(service: NoteService, model: PanelModel) {
        self.service = service
        self.model = model
    }

    /// Starts a new note for the model's selection, replacing anything before it.
    /// Finds the paper first, so the note can use it.
    func start() {
        cancel()
        guard let model else { return }
        reset()
        model.exchanges = [Exchange()]
        model.document = .looking

        guard let capture = model.capture else {
            begin(with: .notFound)
            return
        }
        let find = service.findDocument
        task = Task { [weak self] in
            let lookup = await find(capture)
            guard !Task.isCancelled else { return }
            self?.begin(with: lookup)
        }
    }

    /// Gets a panel opened with nothing highlighted ready for the reader's question: finds the
    /// paper in the app in front, so the question can use it, and waits.
    func startQuestion() {
        cancel()
        guard let model else { return }
        reset()
        model.exchanges = []
        model.document = .looking
        lookupDone = false

        guard let capture = model.capture, capture.processID != nil else {
            prepare(with: .notFound)
            return
        }
        let find = service.findDocument
        task = Task { [weak self] in
            let lookup = await find(capture)
            guard !Task.isCancelled else { return }
            self?.prepare(with: lookup)
        }
    }

    private func reset() {
        conversation = nil
        brief = nil
        sentChunks = []
        chunksByExchange = [:]
        historyID = nil
        startedAt = Date()
        lookupDone = true
        pendingQuestion = nil
    }

    /// The paper lookup for a question has finished. Sends a question that was waiting on it.
    private func prepare(with lookup: DocumentLookup) {
        guard let model else { return }
        switch lookup {
        case .found(let found):
            brief = found
            model.document = .found(title: found.title)
        case .notFound:
            model.document = .none("No document found. Claude will answer without one.")
        case .noText:
            model.document = .none("This document has no text Margin can read. Claude will answer without it.")
        }
        lookupDone = true
        if let question = pendingQuestion {
            pendingQuestion = nil
            sendFirstQuestion(question)
        }
    }

    private func begin(with lookup: DocumentLookup) {
        guard let model else { return }
        let builder = service.builder
        let options = service.options(forApp: model.capture?.bundleID)
        styleName = builder.style(id: options.styleID, customStyles: options.customStyles).name

        var nearby: String?
        switch lookup {
        case .found(let found):
            brief = found
            let near = found.nearby(model.selection)
            nearby = near.text
            sentChunks = near.chunks
            model.document = .found(title: found.title)
        case .notFound:
            model.document = .none(builder.panelNote(document: nil))
        case .noText:
            model.document = .none("This document has no text Margin can read. Explaining the selection alone.")
        }

        conversation = Conversation(
            system: builder.systemPrompt(document: brief?.context, options: options),
            effort: builder.effort(forLength: options.lengthID),
            firstMessage: builder.explainMessage(selection: model.selection, nearby: nearby))
        send()
    }

    /// Asks a follow-up question about the same highlight, or the first question in a panel
    /// opened with nothing highlighted.
    func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let model, !question.isEmpty, model.canAsk else { return }
        if model.asksFirst && !model.hasNote {
            askFirst(question)
            return
        }
        guard conversation != nil else { return }

        // A follow-up that failed is replaced by the new question rather than left hanging.
        if let last = model.exchanges.last, model.exchanges.count > 1 {
            switch last.state {
            case .failed, .needsKey:
                withdraw(last)
                model.exchanges.removeLast()
            default:
                break
            }
        }

        var exchange = Exchange()
        exchange.question = question

        // Passages of the paper that match the question go in front of it.
        var passages: [String] = []
        if let brief {
            let found = brief.passages(for: question, excluding: sentChunks)
            passages = found.texts
            sentChunks.formUnion(found.chunks)
            chunksByExchange[exchange.id] = found.chunks
        }

        let builder = service.builder
        conversation?.ask(builder.followUpMessage(question: question, passages: passages), followUpRules: builder.followUpInstruction)
        model.exchanges.append(exchange)
        send()
    }

    /// The first question with nothing highlighted. Starts the conversation, or starts it over
    /// when an earlier first question failed or was declined.
    private func askFirst(_ question: String) {
        guard let model else { return }
        conversation = nil
        sentChunks = []
        chunksByExchange = [:]
        var exchange = Exchange()
        exchange.question = question
        model.exchanges = [exchange]
        if lookupDone {
            sendFirstQuestion(question)
        } else {
            // The dots show until the paper is found and the question goes out.
            pendingQuestion = question
        }
    }

    private func sendFirstQuestion(_ question: String) {
        guard let model else { return }
        let builder = service.builder
        let options = service.options(forApp: model.capture?.bundleID)
        styleName = builder.style(id: options.styleID, customStyles: options.customStyles).name

        // With no highlight to stand next to, the passages that match the question come along.
        var passages: [String] = []
        if let brief {
            let found = brief.passages(for: question, excluding: [])
            passages = found.texts
            sentChunks = found.chunks
        }
        conversation = Conversation(
            system: builder.systemPrompt(document: brief?.context, options: options),
            effort: builder.effort(forLength: options.lengthID),
            question: builder.followUpMessage(question: question, passages: passages),
            rules: builder.questionInstruction)
        send()
    }

    /// Takes a follow-up back out of the conversation, with any passages it brought.
    private func withdraw(_ exchange: Exchange) {
        conversation?.withdrawLastQuestion()
        if let chunks = chunksByExchange.removeValue(forKey: exchange.id) {
            sentChunks.subtract(chunks)
        }
    }

    /// Sends the last exchange again, after an error or once a key has been added.
    func retry() {
        guard let model, let last = model.exchanges.indices.last, !model.exchanges[last].isBusy else { return }
        model.exchanges[last].answer = ""
        send()
    }

    /// Retries if the last exchange is waiting for an API key.
    func retryIfWaitingForKey() {
        if model?.exchanges.last?.state == .needsKey { retry() }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func send() {
        guard let model, let conversation, let index = model.exchanges.indices.last else { return }
        model.exchanges[index].state = .waiting
        let stream = service.provider.reply(to: conversation.request)
        task = Task { [weak self] in
            do {
                for try await event in stream {
                    self?.apply(event, at: index)
                }
            } catch is CancellationError {
                // The panel closed or moved on.
            } catch let error as LLMError {
                self?.fail(at: index, error)
            } catch {
                self?.fail(at: index, .badResponse(String(describing: error)))
            }
        }
    }

    private func apply(_ event: LLMEvent, at index: Int) {
        guard let model, model.exchanges.indices.contains(index) else { return }
        switch event {
        case .started:
            break
        case .text(let text):
            model.exchanges[index].answer += text
            model.exchanges[index].state = .writing
        case .modelSwitched(let from, let to):
            Logger.notes.info("\(from, privacy: .public) declined; \(to, privacy: .public) took over")
        case .finished(let reply):
            finish(reply, at: index)
        }
    }

    private func finish(_ reply: LLMReply, at index: Int) {
        guard let model else { return }
        let usage = reply.usage
        Logger.notes.info("""
            Reply from \(reply.model, privacy: .public): \(String(describing: reply.stopReason), privacy: .public), \
            input \(usage.inputTokens), cache read \(usage.cacheReadTokens), cache write \(usage.cacheWriteTokens), \
            output \(usage.outputTokens)
            """)

        switch reply.stopReason {
        case .refusal:
            model.exchanges[index].answer = ""
            model.exchanges[index].state = .declined
            if index > 0 { withdraw(model.exchanges[index]) }
            return
        case _ where reply.turn.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            model.exchanges[index].state = .failed("Claude's reply came back empty. Try again.")
            return
        case .maxTokens:
            model.exchanges[index].state = .cutShort
        default:
            model.exchanges[index].state = .done
        }
        // Keep what was shown in step with what will be sent back next time.
        model.exchanges[index].answer = reply.turn.text
        conversation?.record(reply.turn)
        record()
    }

    /// Keeps the note and its answered follow-ups in history. Questions that failed or were declined are left out.
    private func record() {
        guard let model, let first = model.exchanges.first, first.state == .done || first.state == .cutShort else { return }
        let answered = model.exchanges.filter { $0.state == .done || $0.state == .cutShort }
        let id = historyID ?? UUID()
        historyID = id
        service.history.save(HistoryEntry(
            id: id,
            createdAt: startedAt,
            updatedAt: Date(),
            selection: model.selection,
            appName: model.capture?.appName,
            bundleID: model.capture?.bundleID,
            paper: brief.map { HistoryEntry.Paper(title: $0.title, url: $0.source) },
            styleName: styleName,
            exchanges: answered.map { .init(question: $0.question, answer: $0.answer, cutShort: $0.state == .cutShort) }))
    }

    private func fail(at index: Int, _ error: LLMError) {
        guard let model, model.exchanges.indices.contains(index) else { return }
        if error == .missingAPIKey {
            model.exchanges[index].state = .needsKey
        } else {
            Logger.notes.error("Note failed: \(String(describing: error), privacy: .public)")
            model.exchanges[index].state = .failed(error.userMessage)
        }
    }
}
