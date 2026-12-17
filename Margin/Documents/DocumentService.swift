import AppKit
import MarginKit
import os

/// What the document lookup found for a selection.
enum DocumentLookup: Sendable {
    case found(PaperBrief)
    /// No document, or one Margin can't read (a paywall, a web page with little text).
    case notFound
    /// A document with no text layer, such as a scanned PDF.
    case noText(title: String)
}

/// Finds the document behind a selection and reads it, within a time limit, so a slow
/// download never holds a note back for long.
enum DocumentService {
    static let timeLimit: Duration = .seconds(15)

    static func live(locator: DocumentLocator = DocumentLocator(), library: PaperLibrary = PaperLibrary())
        -> @Sendable (Capture) async -> DocumentLookup {
        { capture in
            await withTaskGroup(of: DocumentLookup?.self) { group in
                group.addTask { await lookup(capture, locator: locator, library: library) }
                group.addTask {
                    try? await Task.sleep(for: timeLimit)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                if first == nil { Logger.documents.info("Gave up looking for the document after the time limit") }
                return first ?? .notFound
            }
        }
    }

    private static func lookup(_ capture: Capture, locator: DocumentLocator, library: PaperLibrary) async -> DocumentLookup {
        guard let pid = capture.processID,
              let source = await locator.locate(processID: pid, bundleID: capture.bundleID) else {
            Logger.documents.info("No document found in \(capture.bundleID ?? "?", privacy: .public)")
            return .notFound
        }

        do {
            let brief: PaperBrief
            switch source {
            case .file(let url) where url.pathExtension.lowercased() == "pdf":
                brief = try await library.brief(forFile: url)
            case .file(let url):
                guard let text = await readText(of: url) else { return .notFound }
                brief = await library.brief(forText: text, title: url.deletingPathExtension().lastPathComponent, source: url)
            case .web(let url, let title, let pageText?):
                brief = await library.brief(forText: pageText, title: title ?? url.host() ?? "Web page", source: url)
            case .web(let url, _, nil):
                brief = try await library.brief(forWeb: url)
            }
            Logger.documents.info("Using a document with \(brief.passageCount) passages")
            return brief.hasText ? .found(brief) : .noText(title: brief.title)
        } catch {
            Logger.documents.info("Couldn't read the document: \(String(describing: error), privacy: .public)")
            return .notFound
        }
    }

    /// Text from documents other than PDFs: plain text, RTF, Word and web archives.
    private static func readText(of url: URL) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
            guard size > 0, size < 20_000_000,
                  let text = try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string,
                  text.count >= 500 else { return nil }
            return text
        }.value
    }
}

extension Logger {
    static let documents = Logger(subsystem: "com.hkozloff4.margin", category: "documents")
}
