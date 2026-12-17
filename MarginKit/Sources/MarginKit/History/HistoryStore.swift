import Foundation
import Observation
import os
import SwiftData

/// How a note is kept on disk. The exchanges are JSON, so adding a field to them needs no migration.
@Model
final class StoredNote {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var selection: String
    var appName: String?
    var bundleID: String?
    var paperTitle: String?
    var paperSource: String?
    var styleName: String
    var exchangesJSON: Data

    init(_ entry: HistoryEntry) {
        id = entry.id
        createdAt = entry.createdAt
        updatedAt = entry.updatedAt
        selection = entry.selection
        styleName = entry.styleName
        exchangesJSON = Data()
        update(from: entry)
    }

    func update(from entry: HistoryEntry) {
        updatedAt = entry.updatedAt
        appName = entry.appName
        bundleID = entry.bundleID
        paperTitle = entry.paper?.title
        paperSource = entry.paper?.source
        styleName = entry.styleName
        exchangesJSON = (try? JSONEncoder().encode(entry.exchanges)) ?? Data()
    }

    var entry: HistoryEntry? {
        guard let exchanges = try? JSONDecoder().decode([HistoryEntry.Exchange].self, from: exchangesJSON) else { return nil }
        let paper = paperTitle.flatMap { title in paperSource.map { HistoryEntry.Paper(title: title, source: $0) } }
        return HistoryEntry(id: id, createdAt: createdAt, updatedAt: updatedAt, selection: selection,
                            appName: appName, bundleID: bundleID, paper: paper, styleName: styleName,
                            exchanges: exchanges)
    }
}

/// Every note Margin has written, kept with SwiftData and held in memory for the history window.
@MainActor
@Observable
public final class HistoryStore {
    /// Newest first.
    public private(set) var entries: [HistoryEntry] = []
    /// Set when the store on disk couldn't be opened, so history lasts only until Margin quits.
    public private(set) var problem: String?

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private static let log = Logger(subsystem: "com.hkozloff4.margin", category: "history")

    /// `~/Library/Application Support/Margin/History.store`
    public static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Margin/History.store")
    }

    /// Opens the store at `url`, making it if needed. If it can't be opened, history is kept in memory instead.
    public init(url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let configuration = ModelConfiguration(url: url, cloudKitDatabase: .none)
            context = ModelContext(try ModelContainer(for: StoredNote.self, configurations: configuration))
        } catch {
            Self.log.error("Couldn't open history at \(url.path, privacy: .public): \(String(describing: error), privacy: .public)")
            problem = "History couldn't be opened, so notes from this session won't be kept."
            context = Self.memoryContext()
        }
        load()
    }

    /// A store that keeps nothing on disk.
    public init() {
        context = Self.memoryContext()
    }

    private static func memoryContext() -> ModelContext {
        let configuration = ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        // An in-memory store has nothing on disk to fail on.
        return ModelContext(try! ModelContainer(for: StoredNote.self, configurations: configuration))
    }

    private func load() {
        let newestFirst = FetchDescriptor<StoredNote>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        do {
            entries = try context.fetch(newestFirst).compactMap(\.entry)
        } catch {
            Self.log.error("Couldn't read history: \(String(describing: error), privacy: .public)")
        }
    }

    public func entry(id: UUID) -> HistoryEntry? {
        entries.first { $0.id == id }
    }

    /// Adds a note, or updates it if it's already kept.
    public func save(_ entry: HistoryEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            let index = entries.firstIndex { $0.createdAt < entry.createdAt } ?? entries.endIndex
            entries.insert(entry, at: index)
        }

        if let stored = stored(entry.id) {
            stored.update(from: entry)
        } else {
            context.insert(StoredNote(entry))
        }
        commit()
    }

    public func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        if let stored = stored(id) {
            context.delete(stored)
            commit()
        }
    }

    private func stored(_ id: UUID) -> StoredNote? {
        var descriptor = FetchDescriptor<StoredNote>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private func commit() {
        do {
            try context.save()
        } catch {
            Self.log.error("Couldn't save history: \(String(describing: error), privacy: .public)")
        }
    }
}
