import Foundation

/// Builds Claude's reply from the Messages API's streaming events.
///
/// It reports text as it arrives and keeps every content block, so the reply can be sent
/// back unchanged with the next question. That matters for thinking blocks: Claude Opus 5.5
/// always thinks, and its thinking only carries over to a follow-up if each block comes back
/// exactly as it was sent, signature included.
struct AnthropicStreamAccumulator {
    private struct Block {
        var start: [String: JSONValue]
        var type: String
        var text = ""
        var thinking = ""
        var signature: String?
        var inputJSON = ""
    }

    private(set) var model = ""
    private(set) var isComplete = false
    /// True once any reply text has been reported.
    private(set) var hasText = false

    private var blocks: [Block] = []
    private var positions: [Int: Int] = [:]
    private var stopReason: String?
    private var stopCategory: String?
    private var usage = TokenUsage()

    /// Takes one event. Returns what to report, and throws on an error event.
    mutating func handle(_ event: ServerSentEvent) throws -> [LLMEvent] {
        guard let payload = try? JSONValue.parse(Data(event.data.utf8)) else {
            throw LLMError.badResponse("An event couldn't be read: \(event.event)")
        }
        let type = payload["type"]?.stringValue ?? event.event

        switch type {
        case "message_start":
            let message = payload["message"]
            model = message?["model"]?.stringValue ?? model
            if let usage = message?["usage"] { absorb(usage) }
            return [.started(model: model)]

        case "content_block_start":
            guard let index = payload["index"]?.intValue,
                  let start = payload["content_block"]?.objectValue,
                  let blockType = start["type"]?.stringValue else {
                throw LLMError.badResponse("A content block started without a type.")
            }
            var block = Block(start: start, type: blockType)
            block.text = start["text"]?.stringValue ?? ""
            block.thinking = start["thinking"]?.stringValue ?? ""
            if let signature = start["signature"]?.stringValue, !signature.isEmpty {
                block.signature = signature
            }
            positions[index] = blocks.count
            blocks.append(block)

            switch blockType {
            case "fallback":
                let from = start["from"]?["model"]?.stringValue ?? model
                let to = start["to"]?["model"]?.stringValue ?? ""
                if !to.isEmpty { model = to }
                return [.modelSwitched(from: from, to: to)]
            case "text" where !block.text.isEmpty:
                hasText = true
                return [.text(block.text)]
            default:
                return []
            }

        case "content_block_delta":
            guard let index = payload["index"]?.intValue, let position = positions[index],
                  let delta = payload["delta"] else {
                return []
            }
            switch delta["type"]?.stringValue {
            case "text_delta":
                let text = delta["text"]?.stringValue ?? ""
                blocks[position].text += text
                guard !text.isEmpty else { return [] }
                hasText = true
                return [.text(text)]
            case "thinking_delta":
                blocks[position].thinking += delta["thinking"]?.stringValue ?? ""
            case "signature_delta":
                blocks[position].signature = delta["signature"]?.stringValue
            case "input_json_delta":
                blocks[position].inputJSON += delta["partial_json"]?.stringValue ?? ""
            default:
                break // citations and anything newer
            }
            return []

        case "message_delta":
            if let reason = payload["delta"]?["stop_reason"]?.stringValue {
                stopReason = reason
            }
            if let category = payload["delta"]?["stop_details"]?["category"]?.stringValue {
                stopCategory = category
            }
            if let usage = payload["usage"] { absorb(usage) }
            return []

        case "message_stop":
            isComplete = true
            return []

        case "error":
            let error = payload["error"]
            throw LLMError.api(APIFailure(
                status: nil,
                type: error?["type"]?.stringValue,
                code: error?["details"]?["error_code"]?.stringValue,
                message: error?["message"]?.stringValue,
                requestID: payload["request_id"]?.stringValue))

        default:
            return [] // ping, content_block_stop, and event types added later
        }
    }

    /// The finished reply. Throws if the stream ended before `message_stop`.
    func reply() throws -> LLMReply {
        guard isComplete else { throw LLMError.badResponse("The reply stopped partway through.") }
        let text = blocks.filter { $0.type == "text" }.map(\.text).joined()
        let turn = ChatTurn(role: .assistant, text: text,
                            providerContent: ProviderContent(provider: AnthropicProvider.providerID,
                                                             blocks: .array(echoBlocks())))
        return LLMReply(turn: turn, model: model,
                        stopReason: StopReason(apiValue: stopReason, category: stopCategory),
                        usage: usage)
    }

    /// The content blocks to send back with the next request.
    ///
    /// When a model declined partway and another took over, a `fallback` block marks the switch.
    /// Before the last one, only text and the fallback blocks themselves go back: the declined
    /// model's thinking would be rejected. The fallback block stays exactly where it was.
    private func echoBlocks() -> [JSONValue] {
        let boundary = blocks.lastIndex { $0.type == "fallback" }
        var echoed: [JSONValue] = []
        for (position, block) in blocks.enumerated() {
            if let boundary, position < boundary, block.type != "text", block.type != "fallback" {
                continue
            }
            switch block.type {
            case "text":
                // The API rejects empty text blocks.
                guard !block.text.isEmpty else { continue }
                echoed.append(.object(["type": "text", "text": .string(block.text)]))
            case "thinking":
                // A thinking block can only go back with its signature.
                guard let signature = block.signature, !signature.isEmpty else { continue }
                echoed.append(.object(["type": "thinking",
                                       "thinking": .string(block.thinking),
                                       "signature": .string(signature)]))
            case "tool_use":
                var object = block.start
                if !block.inputJSON.isEmpty, let input = try? JSONValue.parse(Data(block.inputJSON.utf8)) {
                    object["input"] = input
                }
                echoed.append(.object(object))
            default:
                // redacted_thinking, fallback, and block types added later go back as they came.
                echoed.append(.object(block.start))
            }
        }
        return echoed
    }

    private mutating func absorb(_ value: JSONValue) {
        if let n = value["input_tokens"]?.intValue { usage.inputTokens = n }
        if let n = value["output_tokens"]?.intValue { usage.outputTokens = n }
        if let n = value["cache_read_input_tokens"]?.intValue { usage.cacheReadTokens = n }
        if let n = value["cache_creation_input_tokens"]?.intValue { usage.cacheWriteTokens = n }
    }
}
