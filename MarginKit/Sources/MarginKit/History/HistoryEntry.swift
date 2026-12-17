import Foundation

/// One note as history keeps it: the highlight, the note and its follow-ups, and the paper it came from.
public struct HistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public struct Exchange: Codable, Sendable, Equatable {
        /// The reader's question, or nil for the note itself.
        public var question: String?
        public var answer: String
        /// The reply hit the length limit before it finished.
        public var cutShort: Bool

        public init(question: String? = nil, answer: String, cutShort: Bool = false) {
            self.question = question
            self.answer = answer
            self.cutShort = cutShort
        }
    }

    public struct Paper: Codable, Sendable, Equatable, Hashable {
        public var title: String
        /// A file path for a paper on disk, or a web address.
        public var source: String

        public init(title: String, source: String) {
            self.title = title
            self.source = source
        }

        public init(title: String, url: URL) {
            self.init(title: title, source: url.isFileURL ? url.path : url.absoluteString)
        }

        /// Where to open the paper again.
        public var url: URL? {
            source.hasPrefix("/") ? URL(fileURLWithPath: source) : URL(string: source)
        }

        /// A short line saying where the paper lives: the file's folder or the website.
        public var location: String {
            if source.hasPrefix("/") {
                let path = (source as NSString).deletingLastPathComponent
                return (path as NSString).abbreviatingWithTildeInPath
            }
            return URL(string: source)?.host() ?? source
        }
    }

    public var id: UUID
    public var createdAt: Date
    /// When the last follow-up was answered.
    public var updatedAt: Date
    public var selection: String
    public var appName: String?
    public var bundleID: String?
    /// Nil when Margin found no document.
    public var paper: Paper?
    public var styleName: String
    /// The note first, then each follow-up.
    public var exchanges: [Exchange]

    public init(id: UUID = UUID(), createdAt: Date = Date(), updatedAt: Date? = nil, selection: String,
                appName: String? = nil, bundleID: String? = nil, paper: Paper? = nil, styleName: String,
                exchanges: [Exchange]) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.selection = selection
        self.appName = appName
        self.bundleID = bundleID
        self.paper = paper
        self.styleName = styleName
        self.exchanges = exchanges
    }

    /// The note itself.
    public var note: String { exchanges.first?.answer ?? "" }

    /// The questions asked after the note, with their answers.
    public var followUps: [Exchange] { Array(exchanges.dropFirst()) }
}
