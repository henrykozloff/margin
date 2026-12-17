import AppKit

/// Everything on a pasteboard, every item with every type, so it can be put back exactly.
public struct PasteboardSnapshot {
    /// One entry per item, with its types in the order the app wrote them.
    public let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]

    public init(_ pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                item.data(forType: type).map { (type: type, data: $0) }
            }
        }
    }

    /// Puts the saved items back. They are marked transient so clipboard managers
    /// don't record the user's own clipping a second time.
    public func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for entry in types { item.setData(entry.data, forType: entry.type) }
            item.setData(Data(), forType: .transient)
            return item
        }
        pasteboard.writeObjects(restored)
    }
}

extension NSPasteboard.PasteboardType {
    /// The nspasteboard.org marker that asks clipboard managers to ignore a change.
    public static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
}

/// Reads the selection by asking the frontmost app to copy it, then puts the user's clipboard back.
///
/// This is the fallback for apps that don't expose their selection through Accessibility,
/// such as Acrobat, Chrome's PDF viewer and Zotero.
@MainActor
public struct ClipboardCopier {
    let pasteboard: NSPasteboard
    let sendCopy: () -> Void
    let timeout: Duration

    /// - Parameters:
    ///   - sendCopy: makes the frontmost app copy, normally by posting Cmd+C.
    ///   - timeout: how long to wait for the copy to land on the pasteboard.
    public init(pasteboard: NSPasteboard = .general, timeout: Duration = .milliseconds(350), sendCopy: @escaping () -> Void) {
        self.pasteboard = pasteboard
        self.timeout = timeout
        self.sendCopy = sendCopy
    }

    /// The copied text, or nil when nothing was copied. The clipboard is left as it was either way.
    public func copySelection() async -> String? {
        let saved = PasteboardSnapshot(pasteboard)
        let before = pasteboard.changeCount
        sendCopy()

        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        var text: String?
        var changed = false
        while clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
            if pasteboard.changeCount != before {
                changed = true
                // An app clears the pasteboard and then writes to it, so the text can trail the change by a moment.
                text = pasteboard.string(forType: .string)
                if text != nil { break }
            }
        }

        // If the pasteboard never changed there was nothing selected, and it is untouched.
        if changed { saved.restore(to: pasteboard) }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : text
    }
}
