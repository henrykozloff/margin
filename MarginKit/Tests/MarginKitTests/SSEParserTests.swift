import Foundation
import Testing
@testable import MarginKit

struct SSEParserTests {
    private func parse(_ text: String) -> [ServerSentEvent] {
        var parser = SSEParser()
        return parser.push(Array(text.utf8))
    }

    @Test func readsEventsSeparatedByBlankLines() {
        let events = parse("event: ping\ndata: {\"type\":\"ping\"}\n\nevent: message_stop\ndata: {}\n\n")
        #expect(events == [
            ServerSentEvent(event: "ping", data: #"{"type":"ping"}"#),
            ServerSentEvent(event: "message_stop", data: "{}"),
        ])
    }

    @Test func handlesCRLFAndBareCRLineEndings() {
        #expect(parse("event: a\r\ndata: 1\r\n\r\n") == [ServerSentEvent(event: "a", data: "1")])
        #expect(parse("event: b\rdata: 2\r\r") == [ServerSentEvent(event: "b", data: "2")])
    }

    @Test func joinsMultipleDataLinesWithNewlines() {
        #expect(parse("data: one\ndata: two\n\n") == [ServerSentEvent(event: "message", data: "one\ntwo")])
    }

    @Test func dropsOnlyOneSpaceAfterTheColon() {
        #expect(parse("data:x\n\n").first?.data == "x")
        #expect(parse("data:  x\n\n").first?.data == " x")
    }

    @Test func skipsCommentsAndUnknownFields() {
        #expect(parse(": keep-alive\nid: 7\nretry: 100\nfoo: bar\ndata: hi\n\n") == [ServerSentEvent(event: "message", data: "hi")])
    }

    @Test func ignoresABlankLineWithNoDataBeforeIt() {
        #expect(parse("event: lonely\n\n\n").isEmpty)
    }

    @Test func doesNotDispatchAnUnfinishedEvent() {
        #expect(parse("event: partial\ndata: never ends\n").isEmpty)
    }

    @Test func givesTheSameEventsWhateverTheChunkSize() {
        let text = SSE.text(SSE.reply(["Café ", "naïve — résumé ✓"]))
        let whole = parse(text)
        #expect(whole.count == 11)

        let bytes = Array(text.utf8)
        for size in [1, 2, 3, 5, 64] {
            var parser = SSEParser()
            var events: [ServerSentEvent] = []
            for start in stride(from: 0, to: bytes.count, by: size) {
                events += parser.push(bytes[start..<min(start + size, bytes.count)])
            }
            #expect(events == whole, "chunk size \(size)")
        }
    }
}
