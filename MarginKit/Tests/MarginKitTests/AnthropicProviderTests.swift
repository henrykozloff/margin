import Foundation
import Testing
@testable import MarginKit

struct AnthropicProviderTests {
    private let request = LLMRequest(system: "You write margin notes.", turns: [.user("<highlight>\nEE\n</highlight>")], effort: .low)

    // MARK: The request

    @Test func sendsTheHeadersTheAPINeeds() async throws {
        let server = StubServer([.events(SSE.reply())])
        _ = try await collect(server.provider().reply(to: request))

        let sent = try #require(server.requests.first)
        #expect(sent.request.httpMethod == "POST")
        #expect(sent.path == "/v1/messages")
        #expect(sent.header("x-api-key") == "sk-ant-test")
        #expect(sent.header("anthropic-version") == "2026-10-21")
        #expect(sent.header("anthropic-beta") == "server-side-fallback-2026-07-01")
        #expect(sent.header("content-type") == "application/json")
    }

    @Test func sendsTheModelEffortCachingAndFallbacks() async throws {
        let server = StubServer([.events(SSE.reply())])
        _ = try await collect(server.provider().reply(to: request))

        let body = try #require(server.requests.first?.json)
        #expect(body["model"] == "claude-opus-5-5")
        #expect(body["stream"] == true)
        #expect(body["max_tokens"] == 16000)
        #expect(body["output_config"] == ["effort": "low"])
        #expect(body["cache_control"] == ["type": "ephemeral"])
        #expect(body["fallbacks"] == "default")
        #expect(body["system"] == [["type": "text", "text": "You write margin notes.", "cache_control": ["type": "ephemeral"]]])
        #expect(body["messages"] == [["role": "user", "content": [["type": "text", "text": "<highlight>\nEE\n</highlight>"]]]])
        // Sampling settings are gone in API version 2026-10-21, and thinking is always on.
        #expect(body["temperature"] == nil)
        #expect(body["thinking"] == nil)
    }

    @Test func leavesOutFallbacksWhenTheyAreOff() async throws {
        let server = StubServer([.events(SSE.reply())])
        _ = try await collect(server.provider(fallbacks: false).reply(to: request))

        let sent = try #require(server.requests.first)
        #expect(sent.header("anthropic-beta") == nil)
        #expect(sent.json?["fallbacks"] == nil)
    }

    @Test func sendsEarlierRepliesBackExactlyAndFollowUpRulesAsASystemTurn() async throws {
        let first = StubServer([.events(SSE.reply(signature: "sig-first"))])
        let (_, reply) = try await collect(first.provider().reply(to: request))

        var conversation = Conversation(system: "You write margin notes.", effort: .low, firstMessage: "<highlight>\nEE\n</highlight>")
        conversation.record(try #require(reply).turn)
        conversation.ask("How is this used today?", followUpRules: "Answer follow-ups briefly.")

        let second = StubServer([.events(SSE.reply(["It is."]))])
        _ = try await collect(second.provider().reply(to: conversation.request))

        let firstBody = try #require(first.requests.first?.json)
        let secondBody = try #require(second.requests.first?.json)
        #expect(secondBody["system"] == firstBody["system"])
        #expect(secondBody["messages"] == [
            ["role": "user", "content": [["type": "text", "text": "<highlight>\nEE\n</highlight>"]]],
            ["role": "assistant", "content": [
                ["type": "thinking", "thinking": "", "signature": "sig-first"],
                ["type": "text", "text": "The employment effect is the change in jobs."],
            ]],
            ["role": "user", "content": [["type": "text", "text": "How is this used today?"]]],
            ["role": "system", "content": "Answer follow-ups briefly."],
        ])
    }

    // MARK: The reply

    @Test func streamsTextAsItArrivesAndFinishesWithTheWholeReply() async throws {
        let server = StubServer([.events(SSE.reply())])
        let (events, reply) = try await collect(server.provider().reply(to: request))

        #expect(events.first == .started(model: "claude-opus-5-5"))
        let texts = events.compactMap { if case .text(let text) = $0 { text } else { nil } }
        #expect(texts == ["The employment effect ", "is the change in jobs."])

        let finished = try #require(reply)
        #expect(finished.turn.role == .assistant)
        #expect(finished.turn.text == "The employment effect is the change in jobs.")
        #expect(finished.stopReason == .endTurn)
        #expect(finished.model == "claude-opus-5-5")
        #expect(finished.usage == TokenUsage(inputTokens: 812, outputTokens: 57, cacheReadTokens: 640, cacheWriteTokens: 40))
    }

    @Test func reportsAReplyCutShortByTheTokenCeiling() async throws {
        let events = [SSE.messageStart()] + SSE.text(index: 0, ["Partial"]) + SSE.messageEnd(stopReason: "max_tokens")
        let server = StubServer([.events(events)])
        let (_, reply) = try await collect(server.provider().reply(to: request))
        #expect(reply?.stopReason == .maxTokens)
    }

    @Test func reportsARefusalWithItsCategory() async throws {
        let events = [SSE.messageStart()] + SSE.messageEnd(stopReason: "refusal", category: "bio")
        let server = StubServer([.events(events)])
        let (_, reply) = try await collect(server.provider().reply(to: request))
        #expect(reply?.stopReason == .refusal(category: "bio"))
        #expect(reply?.turn.text == "")
    }

    @Test func keepsTheTextAcrossAFallbackButNotTheDeclinedThinking() async throws {
        let events = [SSE.messageStart()]
            + SSE.thinking(index: 0, signature: "sig-declined")
            + SSE.text(index: 1, ["The method "])
            + SSE.fallback(index: 2, from: "claude-opus-5-5", to: "claude-opus-5")
            + SSE.thinking(index: 3, signature: "sig-fallback")
            + SSE.text(index: 4, ["compares counties."])
            + SSE.messageEnd()
        let server = StubServer([.events(events)])
        let (streamed, reply) = try await collect(server.provider().reply(to: request))

        #expect(streamed.contains(.modelSwitched(from: "claude-opus-5-5", to: "claude-opus-5")))
        let finished = try #require(reply)
        #expect(finished.turn.text == "The method compares counties.")
        #expect(finished.model == "claude-opus-5")
        #expect(finished.turn.providerContent?.blocks == [
            ["type": "text", "text": "The method "],
            ["type": "fallback", "from": ["model": "claude-opus-5-5"], "to": ["model": "claude-opus-5"]],
            ["type": "thinking", "thinking": "", "signature": "sig-fallback"],
            ["type": "text", "text": "compares counties."],
        ])
    }

    @Test func ignoresEventTypesItDoesNotKnow() async throws {
        let events = [SSE.messageStart(), ("future_event", #"{"type":"future_event","x":1}"#)]
            + SSE.text(index: 0, ["Still fine."]) + SSE.messageEnd()
        let server = StubServer([.events(events)])
        let (_, reply) = try await collect(server.provider().reply(to: request))
        #expect(reply?.turn.text == "Still fine.")
    }

    // MARK: Errors and retries

    @Test func failsWithoutAKeyAndSendsNothing() async throws {
        let server = StubServer([.events(SSE.reply())])
        await #expect(throws: LLMError.missingAPIKey) {
            _ = try await collect(server.provider(apiKey: nil).reply(to: request))
        }
        await #expect(throws: LLMError.missingAPIKey) {
            _ = try await collect(server.provider(apiKey: "  ").reply(to: request))
        }
        #expect(server.requests.isEmpty)
    }

    @Test func reportsARejectedKeyWithoutRetrying() async throws {
        let server = StubServer([.json(status: 401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"},"request_id":"req_1"}"#)])
        let error = await #expect(throws: LLMError.self) {
            _ = try await collect(server.provider().reply(to: request))
        }
        #expect(error == .api(APIFailure(status: 401, type: "authentication_error", message: "invalid x-api-key", requestID: "req_1")))
        #expect(server.requests.count == 1)
    }

    @Test func retriesAnOverloadAndThenSucceeds() async throws {
        let server = StubServer([
            .json(status: 529, #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#),
            .events(SSE.reply()),
        ])
        let (_, reply) = try await collect(server.provider().reply(to: request))
        #expect(reply?.turn.text == "The employment effect is the change in jobs.")
        #expect(server.requests.count == 2)
    }

    @Test func givesUpAfterTwoRetries() async throws {
        let server = StubServer([.json(status: 500, #"{"type":"error","error":{"type":"api_error","message":"Internal"}}"#)])
        await #expect(throws: LLMError.self) {
            _ = try await collect(server.provider().reply(to: request))
        }
        #expect(server.requests.count == 3)
    }

    @Test func doesNotRetryWhenTheServerSaysNotTo() async throws {
        let server = StubServer([.json(status: 529, #"{"type":"error","error":{"type":"overloaded_error"}}"#, headers: ["x-should-retry": "false"])])
        await #expect(throws: LLMError.self) {
            _ = try await collect(server.provider().reply(to: request))
        }
        #expect(server.requests.count == 1)
    }

    @Test func retriesAnOverloadReportedInsideTheStreamBeforeAnyText() async throws {
        let overloaded = [SSE.messageStart(), ("error", #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)]
        let server = StubServer([.events(overloaded), .events(SSE.reply())])
        let (_, reply) = try await collect(server.provider().reply(to: request))
        #expect(reply?.turn.text == "The employment effect is the change in jobs.")
        #expect(server.requests.count == 2)
    }

    @Test func doesNotRetryOnceTextIsOnScreen() async throws {
        let events = [SSE.messageStart()] + SSE.text(index: 0, ["Half a note"])
            + [("error", #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)]
        let server = StubServer([.events(events), .events(SSE.reply())])
        let error = await #expect(throws: LLMError.self) {
            _ = try await collect(server.provider().reply(to: request))
        }
        #expect(error == .api(APIFailure(status: nil, type: "overloaded_error", message: "Overloaded")))
        #expect(server.requests.count == 1)
    }

    @Test func reportsAConnectionDroppedMidReply() async throws {
        let events = [SSE.messageStart()] + SSE.text(index: 0, ["Half a note"])
        let server = StubServer([.events(events, failure: .networkConnectionLost)])
        let error = await #expect(throws: LLMError.self) {
            _ = try await collect(server.provider().reply(to: request))
        }
        guard case .connection = error else {
            Issue.record("Expected a connection error, got \(String(describing: error))")
            return
        }
        #expect(server.requests.count == 1)
    }

    @Test func treatsAStreamThatEndsEarlyAsIncomplete() async throws {
        let events = [SSE.messageStart()] + SSE.text(index: 0, ["Half a note"])
        let server = StubServer([.events(events)])
        await #expect(throws: LLMError.badResponse("The reply stopped partway through.")) {
            _ = try await collect(server.provider().reply(to: request))
        }
    }

    @Test func stopsWhenTheReaderClosesThePanel() async throws {
        let server = StubServer([.events(SSE.reply())])
        let stream = server.provider().reply(to: request)
        let task = Task { try await collect(stream) }
        task.cancel()
        _ = try? await task.value
        // Nothing to assert beyond finishing: a stuck stream would hang the test.
    }

    // MARK: Checking a key

    @Test func checksAKeyAgainstTheModelsEndpoint() async throws {
        let good = StubServer([.json(status: 200, #"{"id":"claude-opus-5-5","type":"model"}"#)])
        #expect(await good.provider().check(apiKey: " sk-ant-good\n") == .works)
        let sent = try #require(good.requests.first)
        #expect(sent.path == "/v1/models/claude-opus-5-5")
        #expect(sent.request.httpMethod == "GET")
        #expect(sent.header("x-api-key") == "sk-ant-good")

        let bad = StubServer([.json(status: 401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)])
        let result = await bad.provider().check(apiKey: "sk-ant-bad")
        #expect(result == .rejected(.api(APIFailure(status: 401, type: "authentication_error", message: "invalid x-api-key"))))
    }
}

struct LLMErrorMessageTests {
    @Test func explainsCommonFailuresInPlainWords() {
        func message(_ status: Int?, _ type: String?, code: String? = nil) -> String {
            LLMError.api(APIFailure(status: status, type: type, code: code)).userMessage
        }
        #expect(message(401, "authentication_error").contains("API key"))
        #expect(message(402, "billing_error").contains("credits"))
        #expect(message(429, "rate_limit_error", code: "enforced_spend_limit_reached").contains("spend limit"))
        #expect(message(429, "rate_limit_error").contains("Try again"))
        #expect(message(nil, "overloaded_error").contains("busy"))
        #expect(message(529, nil).contains("busy"))
        #expect(LLMError.missingAPIKey.userMessage.contains("API key"))
        #expect(LLMError.api(APIFailure(status: 400, type: "invalid_request_error", message: "bad field")).userMessage.hasSuffix("bad field"))
    }
}
