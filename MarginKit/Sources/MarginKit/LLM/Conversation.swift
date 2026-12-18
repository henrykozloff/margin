import Foundation

/// One panel's conversation: a system prompt fixed when the panel opened, and the turns so far.
///
/// Turns are only ever added at the end. Everything already sent goes out again unchanged,
/// which keeps the prompt cache warm and lets Claude's earlier thinking carry over.
/// The one exception is taking back a question that got no usable answer, which only
/// touches the end.
public struct Conversation: Sendable, Equatable, Codable {
    public let system: String
    public let effort: Effort
    public private(set) var turns: [ChatTurn]

    public init(system: String, effort: Effort, firstMessage: String) {
        self.system = system
        self.effort = effort
        self.turns = [.user(firstMessage)]
    }

    /// A conversation that starts with the reader's own question rather than a highlight.
    /// The rules for questions follow it as a system turn, and since a system turn is then
    /// already there, later questions don't bring the follow-up rules too.
    public init(system: String, effort: Effort, question: String, rules: String) {
        self.system = system
        self.effort = effort
        self.turns = rules.isEmpty ? [.user(question)] : [.user(question), .system(rules)]
    }

    /// The request for the next reply.
    public var request: LLMRequest {
        LLMRequest(system: system, turns: turns, effort: effort)
    }

    /// True when the last turn is waiting for a reply.
    public var isAwaitingReply: Bool {
        turns.last?.role != .assistant
    }

    /// Adds a follow-up question. The first one also brings the follow-up rules, as a system
    /// turn right after it.
    public mutating func ask(_ message: String, followUpRules: String) {
        let hadRules = turns.contains { $0.role == .system }
        turns.append(.user(message))
        if !hadRules, !followUpRules.isEmpty {
            turns.append(.system(followUpRules))
        }
    }

    /// Adds a reply.
    public mutating func record(_ turn: ChatTurn) {
        turns.append(turn)
    }

    /// Takes back the last question and anything after it, such as when it was declined.
    /// The first message stays, since a conversation can't be empty.
    public mutating func withdrawLastQuestion() {
        guard let last = turns.lastIndex(where: { $0.role == .user }), last > 0 else { return }
        turns.removeSubrange(last...)
    }
}
