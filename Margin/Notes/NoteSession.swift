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
    /// The reader's question, or nil for the first note.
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

    init(service: NoteService, model: PanelModel) {
        self.service = service
        self.model = model
    }

    /// Starts a new note for the model's selection, replacing anything before it.
    func start() {
        cancel()
        guard let model else { return }
        let options = service.options
        let builder = service.builder
        conversation = Conversation(
            system: builder.systemPrompt(document: nil, options: options),
            effort: builder.effort(forLength: options.lengthID),
            firstMessage: builder.explainMessage(selection: model.selection))
        model.exchanges = [Exchange()]
        send()
    }

    /// Asks a follow-up question about the same highlight.
    func ask(_ question: String) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let model, !question.isEmpty, model.canAsk, conversation != nil else { return }

        // A follow-up that failed is replaced by the new question rather than left hanging.
        if let last = model.exchanges.last, model.exchanges.count > 1 {
            switch last.state {
            case .failed, .needsKey:
                conversation?.withdrawLastQuestion()
                model.exchanges.removeLast()
            default:
                break
            }
        }

        let builder = service.builder
        conversation?.ask(builder.followUpMessage(question: question), followUpRules: builder.followUpInstruction)
        var exchange = Exchange()
        exchange.question = question
        model.exchanges.append(exchange)
        send()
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
            if index > 0 { conversation?.withdrawLastQuestion() }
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
