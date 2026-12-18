import AppKit
import ApplicationServices
import MarginKit

/// Where the document behind a selection lives.
enum DocumentSource: Equatable, Sendable {
    /// A file on disk, from Preview, Acrobat, a local PDF in a browser, or a Zotero attachment.
    case file(URL)
    /// A page or PDF in a browser. `pageText` is the page's own text, read through Accessibility,
    /// when the page is HTML rather than a PDF.
    case web(URL, title: String?, pageText: String?)
}

/// Finds the document open in the app the reader highlighted in. See docs/app-notes.md.
///
/// Accessibility comes first: `AXDocument` on the window (Preview and other document apps), then
/// `AXURL` on the web area (Safari, Chrome and friends). AppleScript is the fallback, so most
/// readers never see the Automation prompt. Acrobat Reader and Zotero, which expose neither,
/// are matched by the window title.
struct DocumentLocator: Sendable {
    func locate(processID pid: pid_t, bundleID: String?) async -> DocumentSource? {
        let found = await Task.detached(priority: .userInitiated) {
            Self.locateWithAccessibility(pid: pid)
        }.value
        if let source = found.source { return source }

        if let bundleID, let source = await Self.locateWithAppleScript(bundleID: bundleID) {
            return source
        }
        if let title = found.windowTitle {
            if bundleID == Self.zotero, let file = await ZoteroLookup().pdf(matchingTitle: title) {
                return .file(file)
            }
            if let file = await Self.spotlightLookup(windowTitle: title) {
                return .file(file)
            }
        }
        return nil
    }

    #if DEBUG
    /// The Accessibility half of `locate`, without the AppleScript and window title lookups after it.
    static func locateWithoutScripting(pid: pid_t) -> DocumentSource? {
        locateWithAccessibility(pid: pid).source
    }
    #endif

    // MARK: Accessibility

    private struct AXFindings {
        var source: DocumentSource?
        var windowTitle: String?
    }

    private static func locateWithAccessibility(pid: pid_t) -> AXFindings {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let window = AX.element(app, kAXFocusedWindowAttribute) ?? AX.element(app, kAXMainWindowAttribute)
        let title = window.flatMap { AX.string($0, kAXTitleAttribute) }

        if let window, let document = AX.string(window, kAXDocumentAttribute),
           let url = URL(string: document), url.isFileURL {
            return AXFindings(source: .file(url), windowTitle: title)
        }

        if let webArea = findWebArea(app: app, window: window), let url = webAreaURL(webArea) {
            if url.isFileURL {
                return AXFindings(source: .file(url), windowTitle: title)
            }
            let pageTitle = AX.string(webArea, kAXTitleAttribute) ?? AX.string(webArea, kAXDescriptionAttribute) ?? title
            let text = DocumentLink.looksLikePDF(url) ? nil : pageText(of: webArea)
            return AXFindings(source: .web(url, title: pageTitle, pageText: text), windowTitle: title)
        }

        // Safari shows a PDF in a viewer of its own, with no web area to ask for its address, but it
        // then titles the window with that address when the PDF has no title of its own.
        if let title, let url = DocumentLink.webAddress(inTitle: title) {
            return AXFindings(source: .web(url, title: nil, pageText: nil), windowTitle: title)
        }
        return AXFindings(source: nil, windowTitle: title)
    }

    /// The web area holding the focused element, or failing that, the first one in the window.
    private static func findWebArea(app: AXUIElement, window: AXUIElement?) -> AXUIElement? {
        var current = AX.element(app, kAXFocusedUIElementAttribute)
        for _ in 0..<40 {
            guard let element = current else { break }
            if AX.string(element, kAXRoleAttribute) == "AXWebArea" { return element }
            current = AX.element(element, kAXParentAttribute)
        }

        guard let window else { return nil }
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while !queue.isEmpty, visited < 400 {
            let (element, depth) = queue.removeFirst()
            visited += 1
            if AX.string(element, kAXRoleAttribute) == "AXWebArea" { return element }
            guard depth < 8, let children = AX.copy(element, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return nil
    }

    private static func webAreaURL(_ webArea: AXUIElement) -> URL? {
        let value = AX.copy(webArea, kAXURLAttribute)
        if let url = value as? URL { return url }
        if let text = value as? String { return URL(string: text) }
        return nil
    }

    /// The whole page's text, through the web area's text markers. Capped, since some pages are huge.
    private static func pageText(of webArea: AXUIElement) -> String? {
        guard let start = AX.copy(webArea, "AXStartTextMarker"),
              let end = AX.copy(webArea, "AXEndTextMarker"),
              let range = AX.copy(webArea, "AXTextMarkerRangeForUnorderedTextMarkers", parameter: [start, end] as CFArray),
              let text = AX.copy(webArea, "AXStringForTextMarkerRange", parameter: range) as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Short pages are menus and search results, not reading.
        guard trimmed.count >= 1500 else { return nil }
        return String(trimmed.prefix(600_000))
    }

    // MARK: AppleScript

    static let zotero = "org.zotero.zotero"
    private static let chromeLike: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    private static func locateWithAppleScript(bundleID: String) async -> DocumentSource? {
        let script: String
        switch bundleID {
        case "com.apple.Preview":
            script = #"tell application id "com.apple.Preview" to get path of front document"#
        case "com.adobe.Acrobat.Pro":
            script = """
            tell application id "com.adobe.Acrobat.Pro"
                set theFile to file alias of active doc
            end tell
            return POSIX path of theFile
            """
        case "com.apple.Safari", "com.apple.SafariTechnologyPreview":
            script = #"tell application id "\#(bundleID)" to get URL of front document"#
        case _ where chromeLike.contains(bundleID):
            script = #"tell application id "\#(bundleID)" to get URL of active tab of front window"#
        default:
            return nil
        }

        guard let output = await Subprocess.run("/usr/bin/osascript", ["-e", "with timeout of 3 seconds\n\(script)\nend timeout"], timeout: 4),
              !output.isEmpty else { return nil }
        if output.hasPrefix("/") { return .file(URL(fileURLWithPath: output)) }
        guard let url = URL(string: output), url.scheme != nil else { return nil }
        return url.isFileURL ? .file(url) : .web(url, title: nil, pageText: nil)
    }

    // MARK: Window titles

    /// "paper.pdf - Adobe Acrobat Reader" names the file. Spotlight finds where it lives,
    /// and the most recently used match wins.
    private static func spotlightLookup(windowTitle: String) async -> URL? {
        guard let name = pdfFileName(in: windowTitle) else { return nil }
        let escaped = name.replacingOccurrences(of: "\"", with: "\\\"")
        guard let output = await Subprocess.run("/usr/bin/mdfind", ["kMDItemFSName == \"\(escaped)\"c"], timeout: 3) else {
            return nil
        }
        let matches = output.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
        return matches.max { lastUsed($0) < lastUsed($1) }
    }

    static func pdfFileName(in title: String) -> String? {
        guard let range = title.range(of: #"[^/\\:]+?\.pdf"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(title[range]).trimmingCharacters(in: .whitespaces)
    }

    private static func lastUsed(_ url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey])
        return values?.contentAccessDate ?? values?.contentModificationDate ?? .distantPast
    }
}

/// Zotero keeps attachments in ~/Zotero/storage/<key>/<file>.pdf, and its reader window is
/// titled after the item. The best match by shared words wins, if it shares enough.
struct ZoteroLookup: Sendable {
    var storage = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Zotero/storage", isDirectory: true)

    func pdf(matchingTitle title: String) async -> URL? {
        await Task.detached(priority: .userInitiated) { () -> URL? in
            let wanted = Self.words(title)
            guard wanted.count >= 2,
                  let folders = try? FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: nil) else { return nil }

            var best: (url: URL, score: Double)?
            for folder in folders.prefix(20_000) {
                guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
                for file in files where file.pathExtension.lowercased() == "pdf" {
                    let have = Self.words(file.deletingPathExtension().lastPathComponent)
                    guard !have.isEmpty else { continue }
                    let score = Double(wanted.intersection(have).count) / Double(wanted.count)
                    if score > (best?.score ?? 0) { best = (file, score) }
                }
            }
            guard let best, best.score >= 0.6 else { return nil }
            return best.url
        }.value
    }

    static func words(_ text: String) -> Set<String> {
        let small: Set<String> = ["the", "a", "an", "of", "and", "in", "on", "for", "to", "with", "pdf", "zotero"]
        return Set(text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            .subtracting(small)
            .filter { $0.count > 1 }
    }
}

/// Runs a command with a time limit and returns its trimmed standard output.
enum Subprocess {
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                let output = Pipe()
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }
                let deadline = DispatchTime.now() + timeout
                DispatchQueue.global().asyncAfter(deadline: deadline) {
                    if process.isRunning { process.terminate() }
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: text)
            }
        }
    }
}
