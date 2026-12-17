import Foundation

/// Something that writes Margin's notes: Claude through the Anthropic API today,
/// possibly a local model through Ollama later. The rest of the app only talks to this.
public protocol LLMProvider: Sendable {
    /// Streams one reply to the conversation in `request`.
    func reply(to request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error>
}

/// How hard the model thinks before it answers. More effort is slower and costs more.
public enum Effort: String, Sendable, Codable, CaseIterable {
    case low, medium, high, xhigh, max
}

/// One request: the system prompt and the conversation so far, ending with the reader's turn.
public struct LLMRequest: Sendable, Equatable {
    public var system: String
    public var turns: [ChatTurn]
    public var effort: Effort
    /// A ceiling for the reply, thinking included. Length is set by the prompt, not by this.
    public var maxTokens: Int

    public init(system: String, turns: [ChatTurn], effort: Effort = .low, maxTokens: Int = 16_000) {
        self.system = system
        self.turns = turns
        self.effort = effort
        self.maxTokens = maxTokens
    }
}

/// One turn of a conversation.
public struct ChatTurn: Sendable, Equatable, Codable {
    public enum Role: String, Sendable, Codable {
        case user
        case assistant
        /// An instruction from Margin itself partway through a conversation, such as the
        /// follow-up rules. It is added after the turns it applies to, so earlier turns stay unchanged.
        case system
    }

    public var role: Role
    /// The visible text of the turn.
    public var text: String
    /// The reply exactly as the provider returned it, for providers that need it back unchanged
    /// on the next request. Claude's thinking blocks are an example.
    public var providerContent: ProviderContent?

    public init(role: Role, text: String, providerContent: ProviderContent? = nil) {
        self.role = role
        self.text = text
        self.providerContent = providerContent
    }

    public static func user(_ text: String) -> ChatTurn { ChatTurn(role: .user, text: text) }
    public static func system(_ text: String) -> ChatTurn { ChatTurn(role: .system, text: text) }
}

/// A provider's own record of a reply.
public struct ProviderContent: Sendable, Equatable, Codable {
    /// Which provider wrote it, such as "anthropic". Other providers ignore it.
    public var provider: String
    /// The content blocks to send back, as JSON.
    public var blocks: JSONValue

    public init(provider: String, blocks: JSONValue) {
        self.provider = provider
        self.blocks = blocks
    }
}

/// What a reply stream reports while it runs.
public enum LLMEvent: Sendable, Equatable {
    /// The reply has started, written by `model`. Can come again if the request is retried.
    case started(model: String)
    /// More of the reply's text.
    case text(String)
    /// The first model declined and another one took over, keeping the text so far.
    case modelSwitched(from: String, to: String)
    /// The reply is complete.
    case finished(LLMReply)
}

/// A finished reply.
public struct LLMReply: Sendable, Equatable {
    /// The assistant turn to add to the conversation.
    public var turn: ChatTurn
    /// The model that wrote the reply.
    public var model: String
    public var stopReason: StopReason
    public var usage: TokenUsage

    public init(turn: ChatTurn, model: String, stopReason: StopReason, usage: TokenUsage) {
        self.turn = turn
        self.model = model
        self.stopReason = stopReason
        self.usage = usage
    }
}

public enum StopReason: Sendable, Equatable {
    /// The model finished its answer.
    case endTurn
    /// The reply hit the token ceiling and is cut short.
    case maxTokens
    /// The request was declined. Any text so far should be discarded.
    case refusal(category: String?)
    case other(String)

    init(apiValue: String?, category: String?) {
        switch apiValue {
        case "end_turn", "stop_sequence", nil: self = .endTurn
        case "max_tokens", "model_context_window_exceeded": self = .maxTokens
        case "refusal": self = .refusal(category: category)
        case let value?: self = .other(value)
        }
    }
}

public struct TokenUsage: Sendable, Equatable {
    public var inputTokens = 0
    public var outputTokens = 0
    public var cacheReadTokens = 0
    public var cacheWriteTokens = 0

    public init(inputTokens: Int = 0, outputTokens: Int = 0, cacheReadTokens: Int = 0, cacheWriteTokens: Int = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
    }
}

/// An error from the API, as it reported it.
public struct APIFailure: Sendable, Equatable {
    /// The HTTP status, or nil for an error reported partway through a stream.
    public var status: Int?
    /// The error type, such as "overloaded_error".
    public var type: String?
    /// A finer cause inside the type, such as "enforced_spend_limit_reached", when the API gives one.
    public var code: String?
    /// The API's explanation, for people to read. Never matched in code.
    public var message: String?
    public var requestID: String?

    public init(status: Int?, type: String?, code: String? = nil, message: String? = nil, requestID: String? = nil) {
        self.status = status
        self.type = type
        self.code = code
        self.message = message
        self.requestID = requestID
    }
}

public enum LLMError: Error, Sendable, Equatable {
    /// No API key has been saved.
    case missingAPIKey
    /// The API answered with an error.
    case api(APIFailure)
    /// The network failed before the reply finished.
    case connection(String)
    /// The reply didn't make sense, or stopped without finishing.
    case badResponse(String)

    /// One or two sentences for the panel.
    public var userMessage: String {
        switch self {
        case .missingAPIKey:
            return "Add your Anthropic API key to get notes."
        case .connection:
            return "Couldn't reach Anthropic. Check your internet connection and try again."
        case .badResponse:
            return "Anthropic's reply came back incomplete. Try again."
        case .api(let failure):
            if failure.code == "enforced_spend_limit_reached" {
                return "Your Anthropic account has reached its monthly spend limit."
            }
            switch (failure.status, failure.type) {
            case (401, _), (_, "authentication_error"):
                return "Anthropic didn't accept your API key. Check it under API Key in Margin's menu."
            case (402, _), (_, "billing_error"):
                return "Your Anthropic account needs credits. You can add them under Billing in the Claude Console."
            case (403, _), (_, "permission_error"):
                return "Your API key isn't allowed to use this model."
            case (404, _), (_, "not_found_error"):
                return "This Claude model isn't available to your API key."
            case (413, _), (_, "request_too_large"):
                return "That selection is too long to send."
            case (429, _), (_, "rate_limit_error"):
                return "Too many requests at once. Try again in a minute."
            case (529, _), (_, "overloaded_error"):
                return "Claude is busy right now. Try again in a moment."
            case (400, _), (_, "invalid_request_error"):
                if let message = failure.message, !message.isEmpty {
                    return "Anthropic couldn't use the request: \(message)"
                }
                return "Anthropic couldn't use the request."
            default:
                return "Something went wrong at Anthropic. Try again."
            }
        }
    }
}
