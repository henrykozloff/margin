import Foundation

/// Claude through the Anthropic Messages API, streamed over server-sent events.
///
/// Swift has no official Anthropic SDK, so this speaks the HTTP API directly:
/// `POST /v1/messages` with `"stream": true`. What it sends:
/// - the model, Claude Opus 5.5 by default, with an explicit effort level;
/// - the system prompt as a cached block, plus automatic caching for the conversation,
///   so a follow-up rereads the earlier turns from the cache;
/// - `"fallbacks": "default"`, so a request a safety classifier declines is retried on the model
///   Anthropic recommends instead of failing;
/// - earlier replies exactly as they came back, so Claude's thinking carries over.
///
/// Like the official SDKs, it retries rate limits, overloads and server errors twice before
/// any text has arrived. It never retries once text is on screen, since that would repeat it.
public struct AnthropicProvider: LLMProvider {
    public static let providerID = "anthropic"

    public struct Configuration: Sendable {
        public var model = "claude-opus-5-5"
        public var baseURL = URL(string: "https://api.anthropic.com")!
        public var apiVersion = "2026-10-21"
        /// Retry a declined request on Anthropic's recommended fallback model.
        public var refusalFallbacks = true
        public var maxRetries = 2

        public init() {}
    }

    public let configuration: Configuration
    private let apiKey: @Sendable () -> String?
    private let session: URLSession
    private let pause: @Sendable (Duration) async throws -> Void

    /// - Parameters:
    ///   - apiKey: Reads the key when a request starts, so a newly saved key takes effect at once.
    ///   - session: Tests pass one with a stub protocol.
    ///   - pause: How to wait between retries. Tests pass one that doesn't wait.
    public init(configuration: Configuration = Configuration(),
                apiKey: @escaping @Sendable () -> String?,
                session: URLSession? = nil,
                pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.configuration = configuration
        self.apiKey = apiKey
        self.session = session ?? Self.makeSession()
        self.pause = pause
    }

    public static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        // The stream sends pings while Claude thinks, so a long silence means trouble.
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config)
    }

    // MARK: Streaming

    public func reply(to request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await run(request) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.normalize(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ request: LLMRequest, emit: (LLMEvent) -> Void) async throws {
        guard let key = apiKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            throw LLMError.missingAPIKey
        }
        let urlRequest = try makeURLRequest(for: request, apiKey: key)

        var attempt = 0
        while true {
            try Task.checkCancellation()
            var accumulator = AnthropicStreamAccumulator()
            do {
                let (bytes, response) = try await session.bytes(for: urlRequest)
                guard let http = response as? HTTPURLResponse else {
                    throw LLMError.badResponse("The response wasn't HTTP.")
                }
                guard http.statusCode == 200 else {
                    let body = try await Self.collect(bytes, limit: 64 * 1024)
                    let failure = Self.failure(status: http.statusCode, body: body, headers: http)
                    if let wait = retryDelay(attempt: attempt, failure: failure, headers: http) {
                        attempt += 1
                        try await pause(wait)
                        continue
                    }
                    throw LLMError.api(failure)
                }

                var parser = SSEParser()
                for try await byte in bytes {
                    guard let event = parser.push(byte) else { continue }
                    for output in try accumulator.handle(event) {
                        emit(output)
                    }
                    if accumulator.isComplete { break }
                }
                emit(.finished(try accumulator.reply()))
                return
            } catch let error as LLMError {
                // An overload reported inside the stream, before any text: worth one more try.
                if case .api(let failure) = error, failure.status == nil, !accumulator.hasText,
                   let wait = retryDelay(attempt: attempt, failure: failure, headers: nil) {
                    attempt += 1
                    try await pause(wait)
                    continue
                }
                throw error
            } catch let error as URLError where error.code != .cancelled {
                if !accumulator.hasText, attempt < configuration.maxRetries, Self.isTransient(error) {
                    attempt += 1
                    try await pause(Self.backoff(attempt: attempt))
                    continue
                }
                throw LLMError.connection(error.localizedDescription)
            }
        }
    }

    /// The JSON body and headers for one request.
    public func makeURLRequest(for request: LLMRequest, apiKey: String) throws -> URLRequest {
        var urlRequest = URLRequest(url: configuration.baseURL.appendingPathComponent("v1/messages"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "accept")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
        if configuration.refusalFallbacks {
            urlRequest.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        urlRequest.httpBody = try body(for: request).encoded()
        return urlRequest
    }

    func body(for request: LLMRequest) -> JSONValue {
        var body: [String: JSONValue] = [
            "model": .string(configuration.model),
            "max_tokens": .number(Double(request.maxTokens)),
            "stream": true,
            "output_config": ["effort": .string(request.effort.rawValue)],
            // Automatic caching: the breakpoint follows the end of the conversation.
            "cache_control": ["type": "ephemeral"],
            "messages": .array(messages(for: request.turns)),
        ]
        if !request.system.isEmpty {
            // An explicit breakpoint on the system prompt, which stays the same for every
            // highlight in a paper once it carries the paper's context.
            body["system"] = [["type": "text", "text": .string(request.system), "cache_control": ["type": "ephemeral"]]]
        }
        if configuration.refusalFallbacks {
            body["fallbacks"] = "default"
        }
        return .object(body)
    }

    private func messages(for turns: [ChatTurn]) -> [JSONValue] {
        turns.compactMap { turn -> JSONValue? in
            switch turn.role {
            case .user:
                return ["role": "user", "content": [["type": "text", "text": .string(turn.text)]]]
            case .system:
                return ["role": "system", "content": .string(turn.text)]
            case .assistant:
                if let content = turn.providerContent, content.provider == Self.providerID,
                   let blocks = content.blocks.arrayValue, !blocks.isEmpty {
                    return ["role": "assistant", "content": .array(blocks)]
                }
                guard !turn.text.isEmpty else { return nil }
                return ["role": "assistant", "content": [["type": "text", "text": .string(turn.text)]]]
            }
        }
    }

    // MARK: Checking a key

    public enum KeyCheck: Sendable, Equatable {
        case works
        case rejected(LLMError)
    }

    /// Asks the free models endpoint about the configured model. Proves the key works without
    /// spending anything.
    public func check(apiKey key: String) async -> KeyCheck {
        var urlRequest = URLRequest(url: configuration.baseURL.appendingPathComponent("v1/models/\(configuration.model)"))
        urlRequest.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(configuration.apiVersion, forHTTPHeaderField: "anthropic-version")
        do {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { return .rejected(.badResponse("The response wasn't HTTP.")) }
            if http.statusCode == 200 { return .works }
            return .rejected(.api(Self.failure(status: http.statusCode, body: data, headers: http)))
        } catch {
            return .rejected(Self.normalize(error) as? LLMError ?? .connection(error.localizedDescription))
        }
    }

    // MARK: Errors and retries

    private func retryDelay(attempt: Int, failure: APIFailure, headers: HTTPURLResponse?) -> Duration? {
        guard attempt < configuration.maxRetries else { return nil }
        if let shouldRetry = headers?.value(forHTTPHeaderField: "x-should-retry") {
            if shouldRetry == "false" { return nil }
            if shouldRetry == "true" { return Self.retryAfter(headers) ?? Self.backoff(attempt: attempt + 1) }
        }
        let retryable: Bool
        if let status = failure.status {
            retryable = status == 408 || status == 409 || status == 429 || status >= 500
        } else {
            retryable = ["overloaded_error", "api_error", "timeout_error"].contains(failure.type ?? "")
        }
        guard retryable else { return nil }
        if let wait = Self.retryAfter(headers) {
            // A long wait is better reported than sat through with the panel open.
            return wait <= .seconds(10) ? wait : nil
        }
        return Self.backoff(attempt: attempt + 1)
    }

    private static func retryAfter(_ headers: HTTPURLResponse?) -> Duration? {
        if let ms = headers?.value(forHTTPHeaderField: "retry-after-ms").flatMap(Double.init) {
            return .milliseconds(Int(ms))
        }
        if let seconds = headers?.value(forHTTPHeaderField: "retry-after").flatMap(Double.init) {
            return .milliseconds(Int(seconds * 1000))
        }
        return nil
    }

    private static func backoff(attempt: Int) -> Duration {
        let base = 0.5 * pow(2, Double(attempt - 1))
        return .milliseconds(Int((base + Double.random(in: 0...0.25)) * 1000))
    }

    private static func isTransient(_ error: URLError) -> Bool {
        switch error.code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed,
             .cannotFindHost, .resourceUnavailable, .badServerResponse:
            return true
        default:
            return false
        }
    }

    static func failure(status: Int, body: Data, headers: HTTPURLResponse?) -> APIFailure {
        let json = try? JSONValue.parse(body)
        let error = json?["error"]
        return APIFailure(status: status,
                          type: error?["type"]?.stringValue,
                          code: error?["details"]?["error_code"]?.stringValue,
                          message: error?["message"]?.stringValue,
                          requestID: json?["request_id"]?.stringValue ?? headers?.value(forHTTPHeaderField: "request-id"))
    }

    private static func collect(_ bytes: URLSession.AsyncBytes, limit: Int) async throws -> Data {
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { break }
        }
        return data
    }

    private static func normalize(_ error: Error) -> Error {
        switch error {
        case let error as LLMError: return error
        case is CancellationError: return error
        case let error as URLError where error.code == .cancelled: return CancellationError()
        case let error as URLError: return LLMError.connection(error.localizedDescription)
        default: return LLMError.badResponse(String(describing: error))
        }
    }
}
