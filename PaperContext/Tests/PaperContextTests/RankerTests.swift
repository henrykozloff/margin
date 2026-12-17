import Testing
@testable import PaperContext

struct RankerTests {

    let chunks = [
        Chunk(index: 0, page: 1, text: "We collect wage data for teachers across many school districts."),
        Chunk(index: 1, page: 2, text: "The minimum wage raised employment in fast food restaurants."),
        Chunk(index: 2, page: 3, text: "Weather data was gathered from coastal stations."),
        Chunk(index: 3, page: 4, text: "Our main claim is that the minimum wage did not reduce employment."),
    ]

    @Test func bestMatchComesFirst() {
        let ranker = Ranker(chunks: chunks)
        let top = ranker.top("Did the minimum wage reduce employment?", limit: 2)
        #expect(top.map(\.index) == [3, 1])
    }

    @Test func leavesOutChunksWithNoSharedWords() {
        let ranker = Ranker(chunks: chunks)
        let top = ranker.top("coastal weather", limit: 4)
        #expect(top.map(\.index) == [2])
    }

    @Test func rareWordsCountMoreThanCommonOnes() {
        let ranker = Ranker(chunks: chunks)
        // "data" is in two chunks and "teachers" in one, so the teachers chunk wins.
        #expect(ranker.score("teachers data", chunkAt: 0) > ranker.score("teachers data", chunkAt: 2))
    }

    @Test func respectsExclusions() {
        let ranker = Ranker(chunks: chunks)
        let top = ranker.top("minimum wage", limit: 4, excluding: [3])
        #expect(!top.map(\.index).contains(3))
    }

    @Test func emptyQueryOrStopWordsGiveNothing() {
        let ranker = Ranker(chunks: chunks)
        #expect(ranker.top("").isEmpty)
        #expect(ranker.top("the of and").isEmpty)
    }

    @Test func emptyPaperIsSafe() {
        let ranker = Ranker(chunks: [])
        #expect(ranker.top("anything").isEmpty)
        #expect(ranker.score("anything", chunkAt: 0) == 0)
    }
}
