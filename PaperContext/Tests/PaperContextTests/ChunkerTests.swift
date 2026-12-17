import Testing
@testable import PaperContext

struct ChunkerTests {

    @Test func shortTextIsOneChunk() {
        let chunks = Chunker().chunk(text: "One sentence. Another sentence.")
        #expect(chunks == [Chunk(index: 0, page: nil, text: "One sentence. Another sentence.")])
    }

    @Test func chunksStayUnderTheWordLimit() {
        let sentence = "This sentence has exactly eight words in it."
        let text = Array(repeating: sentence, count: 50).joined(separator: " ")
        let chunks = Chunker(maxWords: 40).chunk(text: text)

        #expect(chunks.count == 10)
        #expect(chunks.allSatisfy { Text.wordCount($0.text) <= 40 })
        #expect(chunks.map(\.index) == Array(0..<10))
    }

    @Test func chunksEndAtSentences() {
        let text = (1...30).map { "Sentence number \($0) ends here." }.joined(separator: " ")
        let chunks = Chunker(maxWords: 22).chunk(text: text)
        #expect(chunks.allSatisfy { $0.text.hasSuffix(".") })
    }

    @Test func prefersParagraphBreaks() {
        let paragraph = Array(repeating: "Five words in this sentence.", count: 3).joined(separator: " ")
        let text = [paragraph, paragraph, paragraph].joined(separator: "\n\n")
        let chunks = Chunker(maxWords: 20).chunk(text: text)

        #expect(chunks.count == 3)
        #expect(chunks.allSatisfy { $0.text == paragraph })
    }

    @Test func splitsAVeryLongSentence() {
        let text = Array(repeating: "word", count: 50).joined(separator: " ")
        let chunks = Chunker(maxWords: 20).chunk(text: text)
        #expect(chunks.map { Text.wordCount($0.text) } == [20, 20, 10])
    }

    @Test func keepsPageNumbers() {
        let chunks = Chunker().chunk(pages: ["Page one text.", "", "Page three text."])
        #expect(chunks.map(\.page) == [1, 3])
        #expect(chunks.map(\.index) == [0, 1])
    }

    @Test func joinsHyphenatedLineBreaks() {
        let chunks = Chunker().chunk(text: "The infor-\nmation was\nuseful.")
        #expect(chunks.first?.text == "The information was useful.")
    }

    @Test func doesNotSplitOnLowercaseAfterPeriod() {
        let sentences = Text.sentences(in: "We use e.g. the mean. Then we stop.")
        #expect(sentences == ["We use e.g. the mean.", "Then we stop."])
    }
}
