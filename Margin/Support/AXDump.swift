#if DEBUG
import AppKit
import ApplicationServices

/// Debug-build tools that show what another app exposes through Accessibility, using Margin's own
/// grant. Each writes its result to a file and quits. See "Checking an app" in docs/app-notes.md.
///
/// - `--dump-ax <pid> <file>`: the focused element, the elements above it, and the window's tree.
/// - `--locate <pid> <file>`: the document Margin finds through Accessibility.
/// - `--post-test <file>`: posts a mouse move to where the pointer already is, which changes nothing
///   on screen, to see whether macOS lets this copy of Margin synthesize events.
@MainActor
enum AXDump {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--post-test"), args.count > i + 1 {
            let location = CGEvent(source: nil)?.location ?? .zero
            CGEvent(mouseEventSource: CGEventSource(stateID: .combinedSessionState), mouseType: .mouseMoved,
                    mouseCursorPosition: location, mouseButton: .left)?.post(tap: .cghidEventTap)
            try? "preflight: \(CGPreflightPostEventAccess())\n".write(toFile: args[i + 1], atomically: true, encoding: .utf8)
            return true
        }
        if let i = args.firstIndex(of: "--locate"), args.count > i + 2, let pid = pid_t(args[i + 1]) {
            let found = DocumentLocator.locateWithoutScripting(pid: pid)
            try? "\(found.map { String(describing: $0) } ?? "nothing")\n".write(toFile: args[i + 2], atomically: true, encoding: .utf8)
            return true
        }
        guard let i = args.firstIndex(of: "--dump-ax"), args.count > i + 2, let pid = pid_t(args[i + 1]) else {
            return false
        }
        try? dump(pid: pid).write(toFile: args[i + 2], atomically: true, encoding: .utf8)
        return true
    }

    static func dump(pid: pid_t) -> String {
        var out = ["trusted: \(AXIsProcessTrusted())"]
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        if let window = AX.element(app, kAXFocusedWindowAttribute) {
            out.append("== focused window")
            out += describe(window)
        }
        var current = AX.element(app, kAXFocusedUIElementAttribute)
        var depth = 0
        while let element = current, depth < 25 {
            out.append("== focused element, \(depth) up")
            out += describe(element)
            if depth == 0, let children = AX.copy(element, kAXChildrenAttribute) as? [AXUIElement] {
                for (n, child) in children.prefix(8).enumerated() {
                    out.append("-- child \(n)")
                    out += describe(child)
                }
            }
            if AX.string(element, kAXRoleAttribute) == kAXWindowRole { break }
            current = AX.element(element, kAXParentAttribute)
            depth += 1
        }
        let windows = AX.copy(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let window = AX.element(app, kAXFocusedWindowAttribute) ?? AX.element(app, kAXMainWindowAttribute) ?? windows.first {
            out.append("== window tree")
            out += tree(window)
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// Every element in the window, one line each, with the details that matter for web areas,
    /// PDF views and anything holding a selection.
    private static func tree(_ window: AXUIElement) -> [String] {
        var lines: [String] = []
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var seen = 0
        while !queue.isEmpty, seen < 600 {
            let (element, depth) = queue.removeFirst()
            seen += 1
            let role = AX.string(element, kAXRoleAttribute) ?? "?"
            let subrole = AX.string(element, kAXSubroleAttribute).map { "/" + $0 } ?? ""
            let description = (AX.string(element, kAXDescriptionAttribute) ?? AX.string(element, kAXRoleDescriptionAttribute))
                .map { " \"" + $0.prefix(40) + "\"" } ?? ""
            var line = String(repeating: "  ", count: depth) + role + subrole + description
            if let url = AX.copy(element, kAXURLAttribute) { line += " URL=" + short(url) }
            if let selected = AX.string(element, kAXSelectedTextAttribute), !selected.isEmpty {
                line += " SELECTED=" + short(selected as CFString)
            }
            if let marker = AX.copy(element, "AXSelectedTextMarkerRange"),
               let text = AX.copy(element, "AXStringForTextMarkerRange", parameter: marker) as? String, !text.isEmpty {
                line += " MARKER-SELECTED=" + short(text as CFString)
            }
            if role == "AXPage" {
                let selected = AX.copy(element, kAXSelectedTextAttribute)
                line += " page-selection=" + (selected.map(short) ?? "nil")
                if let focused = AX.copy(element, kAXFocusedAttribute) { line += " focused=" + short(focused) }
                var parameterized: CFArray?
                AXUIElementCopyParameterizedAttributeNames(element, &parameterized)
                line += " parameterized=[" + ((parameterized as? [String]) ?? []).joined(separator: ",") + "]"
            }
            if role == "AXWebArea" || role == "AXScrollArea" || subrole.contains("PDF") {
                var names: CFArray?
                AXUIElementCopyAttributeNames(element, &names)
                line += " attrs=[" + ((names as? [String]) ?? []).joined(separator: ",") + "]"
            }
            lines.append(line)
            guard depth < 14, let children = AX.copy(element, kAXChildrenAttribute) as? [AXUIElement] else { continue }
            queue.append(contentsOf: children.prefix(40).map { ($0, depth + 1) })
        }
        return lines
    }

    private static func describe(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        AXUIElementCopyAttributeNames(element, &names)
        var parameterized: CFArray?
        AXUIElementCopyParameterizedAttributeNames(element, &parameterized)
        var lines = ["attributes: " + ((names as? [String]) ?? []).joined(separator: ", "),
                     "parameterized: " + ((parameterized as? [String]) ?? []).joined(separator: ", ")]
        for name in ["AXRole", "AXSubrole", "AXRoleDescription", "AXTitle", "AXDescription", "AXDocument", "AXURL",
                     "AXSelectedText", "AXSelectedTextRange", "AXNumberOfCharacters", "AXFocused", "AXValue"] {
            if let value = AX.copy(element, name) { lines.append("\(name): \(short(value))") }
        }
        if let marker = AX.copy(element, "AXSelectedTextMarkerRange") {
            let text = AX.copy(element, "AXStringForTextMarkerRange", parameter: marker)
            lines.append("AXSelectedTextMarkerRange text: \(text.map(short) ?? "nil")")
        }
        return lines
    }

    private static func short(_ value: CFTypeRef) -> String {
        let text: String
        if let string = value as? String {
            text = string
        } else if let url = value as? URL {
            text = url.absoluteString
        } else {
            text = String(describing: value)
        }
        let flat = text.replacingOccurrences(of: "\n", with: "⏎")
        return flat.count > 160 ? String(flat.prefix(160)) + "…(\(flat.count) chars)" : flat
    }
}
#endif
