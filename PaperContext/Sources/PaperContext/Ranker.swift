import Foundation

/// Ranks chunks against a question with BM25, the classic keyword search formula.
/// It runs locally and needs no model or network.
public struct Ranker: Sendable {
    public let chunks: [Chunk]

    // BM25 settings. These are the usual defaults.
    private let k1 = 1.2
    private let b = 0.75

    private let termCounts: [[String: Int]]
    private let lengths: [Int]
    private let averageLength: Double
    private let documentFrequency: [String: Int]

    public init(chunks: [Chunk]) {
        self.chunks = chunks

        let counts = chunks.map { chunk in
            Text.terms(chunk.text).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        }
        self.termCounts = counts
        self.lengths = counts.map { $0.values.reduce(0, +) }
        self.averageLength = lengths.isEmpty ? 0 : Double(lengths.reduce(0, +)) / Double(lengths.count)

        var frequency: [String: Int] = [:]
        for termsInChunk in counts {
            for term in termsInChunk.keys { frequency[term, default: 0] += 1 }
        }
        self.documentFrequency = frequency
    }

    /// The BM25 score of one chunk for the query. Higher means more relevant.
    public func score(_ query: String, chunkAt index: Int) -> Double {
        score(terms: Text.terms(query), chunkAt: index)
    }

    /// The best chunks for the query, best first. Chunks that share no words with the query are left out.
    public func top(_ query: String, limit: Int = 4, excluding excluded: Set<Int> = []) -> [Chunk] {
        let terms = Text.terms(query)
        guard !terms.isEmpty, limit > 0 else { return [] }

        var scored: [(index: Int, score: Double)] = []
        for index in chunks.indices where !excluded.contains(index) {
            let value = score(terms: terms, chunkAt: index)
            if value > 0 { scored.append((index, value)) }
        }
        // Best score first. Ties go to the chunk that comes earlier in the paper.
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }

        return scored.prefix(limit).map { chunks[$0.index] }
    }

    private func score(terms: [String], chunkAt index: Int) -> Double {
        guard chunks.indices.contains(index), averageLength > 0 else { return 0 }
        let counts = termCounts[index]
        let length = Double(lengths[index])
        let total = Double(chunks.count)
        var score = 0.0

        for term in Set(terms) {
            guard let count = counts[term] else { continue }
            let df = Double(documentFrequency[term] ?? 0)
            let idf = log(1 + (total - df + 0.5) / (df + 0.5))
            let tf = Double(count)
            score += idf * (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * length / averageLength))
        }
        return score
    }
}
