import CryptoKit
import Foundation
import PaperContext
import PDFKit

/// Turns documents into `PaperBrief`s and remembers them, so a paper is only read once.
///
/// Text pulled out of a PDF is kept in memory for the last few papers and on disk in the
/// caches folder, keyed by the file's path, size and modification date. PDFs from the web
/// are downloaded once into the same folder.
public actor PaperLibrary {
    public enum LoadError: Error, Equatable, Sendable {
        /// The link or file isn't a PDF (a web page, or a paywall's login page).
        case notPDF
        /// PDFKit couldn't open it.
        case unreadable
        case tooLarge
        case download(String)
    }

    private let folder: URL
    private let session: URLSession
    private var memory: [String: PaperBrief] = [:]
    private var recent: [String] = []
    private let memoryLimit = 6
    /// Bigger PDFs are books, not papers, and would take long to download and read.
    private let maxDownloadBytes: Int64 = 150_000_000
    private static let cacheVersion = 1

    public init(folder: URL = PaperLibrary.defaultFolder, session: URLSession? = nil) {
        self.folder = folder
        self.session = session ?? PaperLibrary.makeSession()
    }

    public static var defaultFolder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("com.hkozloff4.margin", isDirectory: true)
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 90
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    // MARK: Loading

    /// A PDF on disk.
    public func brief(forFile url: URL) throws -> PaperBrief {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = values?.fileSize ?? 0
        let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "file|\(url.standardizedFileURL.path)|\(size)|\(Int(modified))"

        if let cached = remembered(key) { return cached }
        if let stored = readStored(key: key) {
            let brief = PaperBrief(paper: Paper(pages: stored.pages), title: stored.title, source: url)
            remember(brief, as: key)
            return brief
        }

        guard let document = PDFDocument(url: url) else {
            throw (try? Data(contentsOf: url, options: .mappedIfSafe)).map(DocumentLink.isPDF) == false
                ? LoadError.notPDF : LoadError.unreadable
        }
        let pages = (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
        let paper = Paper(pages: pages)
        let metadata = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        let title = PaperTitle.choose(metadata: metadata, fromText: paper.title, fileName: url.lastPathComponent)

        store(Stored(version: Self.cacheVersion, title: title, pages: pages), key: key)
        let brief = PaperBrief(paper: paper, title: title, source: url)
        remember(brief, as: key)
        return brief
    }

    /// A PDF on the web. Downloads it once (arXiv abstract pages fetch their PDF), then reads it
    /// like a file. Throws `notPDF` for web pages and paywalls.
    public func brief(forWeb url: URL) async throws -> PaperBrief {
        if url.isFileURL { return try brief(forFile: url) }
        let link = DocumentLink.pdfURL(for: url)
        let key = "web|\(link.absoluteString)"
        if let cached = remembered(key) { return cached }

        let file = try await download(link)
        let local = try brief(forFile: file)
        let brief = PaperBrief(paper: local.paper, title: local.title, source: url)
        remember(brief, as: key)
        return brief
    }

    /// Text that came from somewhere other than a PDF, such as a web page read through Accessibility.
    /// Kept in memory only.
    public func brief(forText text: String, title: String, source: URL) -> PaperBrief {
        let key = "text|\(source.absoluteString)|\(text.count)|\(Self.digest(text))"
        if let cached = remembered(key) { return cached }
        let brief = PaperBrief(paper: Paper(text: text), title: title, source: source)
        remember(brief, as: key)
        return brief
    }

    // MARK: Downloads

    private func download(_ url: URL) async throws -> URL {
        let downloads = folder.appendingPathComponent("Downloads", isDirectory: true)
        let target = downloads.appendingPathComponent(Self.digest(url.absoluteString) + ".pdf")
        if let date = (try? target.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(date) < 7 * 24 * 3600 {
            return target
        }

        var request = URLRequest(url: url)
        request.setValue("application/pdf, */*;q=0.5", forHTTPHeaderField: "Accept")
        let (temporary, response): (URL, URLResponse)
        do {
            (temporary, response) = try await session.download(for: request)
        } catch {
            throw LoadError.download((error as? URLError)?.localizedDescription ?? String(describing: error))
        }
        defer { try? FileManager.default.removeItem(at: temporary) }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw http.statusCode == 401 || http.statusCode == 403 ? LoadError.notPDF : LoadError.download("HTTP \(http.statusCode)")
        }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
        guard Int64(size) <= maxDownloadBytes else { throw LoadError.tooLarge }

        let handle = try FileHandle(forReadingFrom: temporary)
        let head = try handle.read(upToCount: 1024) ?? Data()
        try? handle.close()
        guard DocumentLink.isPDF(head) else { throw LoadError.notPDF }

        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temporary, to: target)
        return target
    }

    // MARK: Memory cache

    private func remembered(_ key: String) -> PaperBrief? {
        guard let brief = memory[key] else { return nil }
        recent.removeAll { $0 == key }
        recent.append(key)
        return brief
    }

    private func remember(_ brief: PaperBrief, as key: String) {
        memory[key] = brief
        recent.removeAll { $0 == key }
        recent.append(key)
        while recent.count > memoryLimit {
            memory[recent.removeFirst()] = nil
        }
    }

    // MARK: Disk cache

    private struct Stored: Codable {
        var version: Int
        var title: String
        var pages: [String]
    }

    private func storedURL(for key: String) -> URL {
        folder.appendingPathComponent("Papers", isDirectory: true).appendingPathComponent(Self.digest(key) + ".json")
    }

    private func readStored(key: String) -> Stored? {
        guard let data = try? Data(contentsOf: storedURL(for: key)),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.version == Self.cacheVersion else { return nil }
        return stored
    }

    private func store(_ stored: Stored, key: String) {
        let url = storedURL(for: key)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// For tests: whether a paper's text is in the disk cache.
    func isStored(file url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let key = "file|\(url.standardizedFileURL.path)|\(values?.fileSize ?? 0)|\(Int(values?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
        return readStored(key: key) != nil
    }
}
