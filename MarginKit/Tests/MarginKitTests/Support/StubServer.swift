import Foundation
@testable import MarginKit

/// A fake HTTP server for one test. Each server gets its own made-up host, so tests can run
/// in parallel, and nothing ever reaches the network.
final class StubServer: @unchecked Sendable {
    let host = "stub-\(UUID().uuidString.lowercased()).test"
    var baseURL: URL { URL(string: "https://\(host)")! }

    private let lock = NSLock()
    private var queue: [StubResponse]
    private var received: [ReceivedRequest] = []

    /// Serves `responses` in order. The last one repeats.
    init(_ responses: [StubResponse]) {
        precondition(!responses.isEmpty)
        queue = responses
        StubURLProtocol.register(self)
    }

    var requests: [ReceivedRequest] {
        lock.withLock { received }
    }

    func next(for request: URLRequest, body: Data) -> StubResponse {
        lock.withLock {
            received.append(ReceivedRequest(request: request, body: body))
            return queue.count > 1 ? queue.removeFirst() : queue[0]
        }
    }

    func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }

    /// An Anthropic provider pointed at this server, with a fixed key and no waiting between retries.
    func provider(apiKey: String? = "sk-ant-test", fallbacks: Bool = true) -> AnthropicProvider {
        var configuration = AnthropicProvider.Configuration()
        configuration.baseURL = baseURL
        configuration.refusalFallbacks = fallbacks
        return AnthropicProvider(configuration: configuration, apiKey: { apiKey }, session: makeSession(), pause: { _ in })
    }
}

struct ReceivedRequest {
    let request: URLRequest
    let body: Data

    var json: JSONValue? { try? JSONValue.parse(body) }
    var path: String { request.url?.path ?? "" }

    func header(_ name: String) -> String? {
        request.value(forHTTPHeaderField: name)
    }
}

struct StubResponse {
    var status = 200
    var headers = ["content-type": "text/event-stream"]
    var chunks: [Data]
    /// Ends the response with this network error instead of finishing it.
    var failure: URLError.Code?

    /// A stream of server-sent events, split into small chunks the way a network would.
    static func events(_ events: [(String, String)], chunkSize: Int = 11, failure: URLError.Code? = nil) -> StubResponse {
        StubResponse(chunks: SSE.text(events).chunked(size: chunkSize), failure: failure)
    }

    static func json(status: Int, _ body: String, headers: [String: String] = [:]) -> StubResponse {
        var all = ["content-type": "application/json"]
        all.merge(headers) { _, new in new }
        return StubResponse(status: status, headers: all, chunks: [Data(body.utf8)])
    }
}

final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: StubServer] = [:]

    static func register(_ server: StubServer) {
        lock.withLock { servers[server.host] = server }
    }

    private static func server(for request: URLRequest) -> StubServer? {
        guard let host = request.url?.host else { return nil }
        return lock.withLock { servers[host] }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        server(for: request) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let server = Self.server(for: request), let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let stub = server.next(for: request, body: Self.body(of: request))
        let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for chunk in stub.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        if let failure = stub.failure {
            // A real connection drops after the bytes before it were read. Failing at once
            // would let URLSession report the error before handing over those bytes.
            let client = self.client
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                client?.urlProtocol(self, didFailWithError: URLError(failure))
            }
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    /// URLSession moves a request's body into a stream before a protocol sees it.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

/// Builds server-sent event text, and canned Messages API streams.
enum SSE {
    static func text(_ events: [(String, String)]) -> String {
        events.map { "event: \($0.0)\ndata: \($0.1)\n\n" }.joined()
    }

    static func messageStart(model: String = "claude-opus-5-5") -> (String, String) {
        ("message_start", #"{"type":"message_start","message":{"id":"msg_01","type":"message","role":"assistant","model":"\#(model)","content":[],"stop_reason":null,"usage":{"input_tokens":812,"cache_creation_input_tokens":40,"cache_read_input_tokens":640,"output_tokens":1}}}"#)
    }

    static func thinking(index: Int, signature: String) -> [(String, String)] {
        [
            ("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"thinking","thinking":"","signature":""}}"#),
            ("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"signature_delta","signature":"\#(signature)"}}"#),
            ("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#),
        ]
    }

    static func text(index: Int, _ pieces: [String]) -> [(String, String)] {
        var events = [("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#)]
        for piece in pieces {
            events.append(("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":"\#(piece)"}}"#))
        }
        events.append(("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#))
        return events
    }

    static func fallback(index: Int, from: String, to: String) -> [(String, String)] {
        [
            ("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"fallback","from":{"model":"\#(from)"},"to":{"model":"\#(to)"}}}"#),
            ("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#),
        ]
    }

    static func messageEnd(stopReason: String = "end_turn", category: String? = nil, outputTokens: Int = 57) -> [(String, String)] {
        let details = category.map { #","stop_details":{"type":"refusal","category":"\#($0)"}"# } ?? ""
        return [
            ("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"\#(stopReason)","stop_sequence":null\#(details)},"usage":{"output_tokens":\#(outputTokens)}}"#),
            ("message_stop", #"{"type":"message_stop"}"#),
        ]
    }

    static let ping = ("ping", #"{"type":"ping"}"#)

    /// A whole ordinary reply: a thinking block, then text in two pieces.
    static func reply(_ pieces: [String] = ["The employment effect ", "is the change in jobs."],
                      signature: String = "sig-abc") -> [(String, String)] {
        [messageStart()] + thinking(index: 0, signature: signature) + [ping] + text(index: 1, pieces) + messageEnd()
    }
}

extension String {
    func chunked(size: Int) -> [Data] {
        let bytes = Array(utf8)
        return stride(from: 0, to: bytes.count, by: size).map { Data(bytes[$0..<Swift.min($0 + size, bytes.count)]) }
    }
}

/// Collects everything a reply stream reports.
func collect(_ stream: AsyncThrowingStream<LLMEvent, Error>) async throws -> (events: [LLMEvent], reply: LLMReply?) {
    var events: [LLMEvent] = []
    var reply: LLMReply?
    for try await event in stream {
        events.append(event)
        if case .finished(let finished) = event { reply = finished }
    }
    return (events, reply)
}
