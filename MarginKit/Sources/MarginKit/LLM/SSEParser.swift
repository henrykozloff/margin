import Foundation

/// One server-sent event.
public struct ServerSentEvent: Sendable, Equatable {
    /// The `event:` field, or "message" when the event had none.
    public var event: String
    /// The `data:` lines, joined with newlines.
    public var data: String

    public init(event: String, data: String) {
        self.event = event
        self.data = data
    }
}

/// Turns a byte stream into server-sent events, following the HTML spec's parsing rules:
/// lines end in LF, CRLF or CR; a blank line ends an event; lines starting with ":" are comments;
/// one space after the field's colon is dropped. Bytes can arrive in any split, even inside
/// a multibyte character, because lines are only decoded once they are complete.
///
/// `URLSession.AsyncBytes.lines` can't be used for this: it skips blank lines, which are
/// exactly what separates events.
public struct SSEParser: Sendable {
    private var line: [UInt8] = []
    private var lastByteWasCR = false
    private var eventType = ""
    private var dataLines: [String] = []

    public init() {}

    /// Feeds one byte. Returns the event it completed, if any.
    public mutating func push(_ byte: UInt8) -> ServerSentEvent? {
        switch byte {
        case 0x0A:
            if lastByteWasCR {
                // The second half of a CRLF; the line already ended at the CR.
                lastByteWasCR = false
                return nil
            }
            return endLine()
        case 0x0D:
            lastByteWasCR = true
            return endLine()
        default:
            lastByteWasCR = false
            line.append(byte)
            return nil
        }
    }

    /// Feeds a run of bytes. Returns the events they completed, in order.
    public mutating func push<Bytes: Sequence>(_ bytes: Bytes) -> [ServerSentEvent] where Bytes.Element == UInt8 {
        var events: [ServerSentEvent] = []
        for byte in bytes {
            if let event = push(byte) { events.append(event) }
        }
        return events
    }

    private mutating func endLine() -> ServerSentEvent? {
        defer { line.removeAll(keepingCapacity: true) }
        if line.isEmpty { return dispatch() }
        if line.first == UInt8(ascii: ":") { return nil }

        let text = String(decoding: line, as: UTF8.self)
        let field: Substring
        var value: Substring
        if let colon = text.firstIndex(of: ":") {
            field = text[..<colon]
            value = text[text.index(after: colon)...]
            if value.first == " " { value = value.dropFirst() }
        } else {
            field = text[...]
            value = ""
        }

        switch field {
        case "event": eventType = String(value)
        case "data": dataLines.append(String(value))
        default: break // "id", "retry" and unknown fields don't matter here
        }
        return nil
    }

    private mutating func dispatch() -> ServerSentEvent? {
        defer {
            eventType = ""
            dataLines.removeAll()
        }
        guard !dataLines.isEmpty else { return nil }
        return ServerSentEvent(event: eventType.isEmpty ? "message" : eventType,
                               data: dataLines.joined(separator: "\n"))
    }
}
