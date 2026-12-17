import Foundation
import Testing
@testable import MarginKit

private func day(_ n: Int, hour: Int = 9) -> Date {
    Date(timeIntervalSince1970: 1_800_000_000 + Double(n) * 86_400 + Double(hour) * 3_600)
}

private let borders = HistoryEntry.Paper(title: "Minimum Wages and Employment Across State Borders",
                                         source: "/Users/reader/Papers/dube-2010.pdf")
private let resnet = HistoryEntry.Paper(title: "Deep Residual Learning for Image Recognition",
                                        source: "https://arxiv.org/pdf/1512.03385")

private func note(_ selection: String, _ answer: String, paper: HistoryEntry.Paper?, on date: Date,
                  followUps: [(String, String)] = [], app: String = "Preview") -> HistoryEntry {
    HistoryEntry(createdAt: date, selection: selection, appName: app, bundleID: "com.apple.Preview", paper: paper,
                 styleName: "Plain English",
                 exchanges: [.init(answer: answer)] + followUps.map { .init(question: $0.0, answer: $0.1) })
}

struct HistoryIndexTests {
    let entries = [
        note("We estimate the employment effect (EE).", "EE is the gap in job growth between the two sides.", paper: borders, on: day(1)),
        note("Restaurants show the largest earnings gains.", "Pay rose most where wages were lowest.", paper: borders, on: day(3),
             followUps: [("How does this tie to the main claim?", "It shows higher pay without fewer jobs.")]),
        note("We reformulate the layers as learning residual functions.", "Each block learns a correction to its input.", paper: resnet, on: day(2)),
        note("Inflation expectations are anchored.", "People expect prices to keep rising at about the same pace.", paper: nil, on: day(4), app: "Safari"),
    ]

    @Test func groupsNotesByPaperMostRecentFirst() {
        let groups = HistoryIndex.groups(entries)
        #expect(groups.map(\.paper?.title) == [nil, borders.title, resnet.title])
        #expect(groups[1].entries.map(\.createdAt) == [day(3), day(1)])
        #expect(groups[1].total == 2)
        #expect(groups[0].id == HistoryIndex.noDocumentID)
    }

    @Test func aMatchingTitleShowsEveryNoteForThePaper() {
        let groups = HistoryIndex.groups(entries, matching: "state borders")
        #expect(groups.count == 1)
        #expect(groups[0].entries.count == 2)
    }

    @Test func searchesNotesFollowUpsAndHighlights() {
        let byAnswer = HistoryIndex.groups(entries, matching: "correction")
        #expect(byAnswer.map(\.paper?.title) == [resnet.title])

        let byQuestion = HistoryIndex.groups(entries, matching: "main claim")
        #expect(byQuestion.count == 1)
        #expect(byQuestion[0].entries.map(\.createdAt) == [day(3)])
        #expect(byQuestion[0].total == 2)

        let byHighlight = HistoryIndex.groups(entries, matching: "RESTAURANTS earnings")
        #expect(byHighlight.first?.entries.count == 1)

        #expect(HistoryIndex.groups(entries, matching: "safari inflation").map(\.id) == [HistoryIndex.noDocumentID])
        #expect(HistoryIndex.groups(entries, matching: "nothing like this").isEmpty)
    }

    @Test func everyWordHasToMatch() {
        #expect(HistoryIndex.groups(entries, matching: "residual restaurants").isEmpty)
        #expect(HistoryIndex.groups(entries, matching: "  residual   layers ").count == 1)
    }

    @Test func keepsAPaperTogetherAcrossCaseAndPunctuation() {
        let web = HistoryEntry.Paper(title: "Minimum wages and employment across state borders.", source: "https://example.org/dube.pdf")
        #expect(HistoryIndex.key(for: web) == HistoryIndex.key(for: borders))
        let more = entries + [note("Contiguous pairs.", "Neighboring counties.", paper: web, on: day(5))]
        let groups = HistoryIndex.groups(more)
        #expect(groups.count == 3)
        #expect(groups[0].paper == web)
        #expect(groups[0].total == 3)
    }

    @Test func describesWhereAPaperLives() {
        #expect(resnet.location == "arxiv.org")
        #expect(resnet.url == URL(string: "https://arxiv.org/pdf/1512.03385"))
        #expect(borders.url == URL(fileURLWithPath: "/Users/reader/Papers/dube-2010.pdf"))
        #expect(HistoryEntry.Paper(title: "x", url: URL(fileURLWithPath: "/tmp/a b.pdf")).source == "/tmp/a b.pdf")
    }
}

@MainActor
struct HistoryStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "margin-history-\(UUID().uuidString)")
    var url: URL { folder.appending(path: "History.store") }

    @Test func keepsNotesAcrossLaunches() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = note("We estimate the employment effect (EE).", "The gap in job growth.", paper: borders, on: day(1))
        let second = note("Residual functions.", "Each block learns a correction.", paper: resnet, on: day(2))
        let third = note("Anchored expectations.", "Prices keep rising at the same pace.", paper: nil, on: day(3))

        let store = HistoryStore(url: url)
        #expect(store.problem == nil)
        store.save(first)
        store.save(third)
        store.save(second)
        #expect(store.entries.map(\.id) == [third.id, second.id, first.id])

        let reopened = HistoryStore(url: url)
        #expect(reopened.entries == [third, second, first])
    }

    @Test func updatesANoteWhenFollowUpsArrive() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var entry = note("Restaurants show the largest earnings gains.", "Pay rose most.", paper: borders, on: day(1))
        let store = HistoryStore(url: url)
        store.save(entry)

        entry.exchanges.append(.init(question: "Why restaurants?", answer: "They pay closest to the minimum.", cutShort: true))
        entry.updatedAt = day(1, hour: 10)
        store.save(entry)
        #expect(store.entries.count == 1)

        let reopened = HistoryStore(url: url)
        #expect(reopened.entries == [entry])
        #expect(reopened.entries.first?.followUps.first?.cutShort == true)
    }

    @Test func deletesANote() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let keep = note("Keep me.", "Kept.", paper: borders, on: day(1))
        let drop = note("Drop me.", "Dropped.", paper: borders, on: day(2))
        let store = HistoryStore(url: url)
        store.save(keep)
        store.save(drop)
        store.delete(drop.id)
        #expect(store.entries == [keep])
        #expect(HistoryStore(url: url).entries == [keep])
    }

    @Test func fallsBackToMemoryWhenTheStoreCantOpen() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // A file where the folder should be.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let blocked = folder.appending(path: "blocked")
        FileManager.default.createFile(atPath: blocked.path, contents: Data("x".utf8))
        let store = HistoryStore(url: blocked.appending(path: "History.store"))
        #expect(store.problem != nil)
        store.save(note("Still works.", "In memory.", paper: nil, on: day(1)))
        #expect(store.entries.count == 1)
    }
}
