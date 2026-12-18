import AppKit
import ApplicationServices
import Carbon.HIToolbox
import MarginKit

/// What was selected, where, and in which app.
struct Capture {
    enum Method: String {
        case accessibility
        case copy
    }

    let text: String
    /// The selection's bounds in AppKit coordinates, or a point at the mouse when the app doesn't say.
    let anchor: CGRect
    let appName: String?
    let bundleID: String?
    /// The app the selection came from, to find its open document.
    var processID: pid_t?
    let method: Method
}

enum CaptureResult {
    case selection(Capture)
    /// Nothing selected. The capture has no text, only where the pointer is and which app is
    /// in front, so a question typed instead can still use that app's document.
    case nothingSelected(Capture)
}

/// Reads the selection in the frontmost app: Accessibility first, then a Cmd+C round trip.
/// See docs/app-notes.md for what each app supports.
@MainActor
final class SelectionReader {

    func capture() async -> CaptureResult {
        let app = NSWorkspace.shared.frontmostApplication
        let mouse = Self.mouseAnchor()
        guard let app, app.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return .nothingSelected(Self.nothing(at: mouse))
        }

        let pid = app.processIdentifier
        let ax = await Task.detached(priority: .userInitiated) { AXSelection.read(pid: pid) }.value
        let anchor = ax.bounds.map(Self.appKitRect) ?? mouse

        // Never copy out of a password field, and don't go looking for its document either.
        if ax.isSecureField {
            return .nothingSelected(Self.nothing(at: anchor))
        }

        if let text = ax.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .selection(Capture(text: text, anchor: anchor, appName: app.localizedName,
                                      bundleID: app.bundleIdentifier, processID: pid, method: .accessibility))
        }

        await Keyboard.waitForModifiersReleased()
        let copier = ClipboardCopier { Keyboard.pressCommandC() }
        if let text = await copier.copySelection() {
            return .selection(Capture(text: text, anchor: anchor, appName: app.localizedName,
                                      bundleID: app.bundleIdentifier, processID: pid, method: .copy))
        }
        return .nothingSelected(Capture(text: "", anchor: anchor, appName: app.localizedName,
                                        bundleID: app.bundleIdentifier, processID: pid, method: .accessibility))
    }

    /// No selection and no app to ask about.
    private static func nothing(at anchor: CGRect) -> Capture {
        Capture(text: "", anchor: anchor, appName: nil, bundleID: nil, processID: nil, method: .accessibility)
    }

    /// A tiny rect at the mouse pointer. Right after a drag-select the pointer sits at the end of the selection.
    static func mouseAnchor() -> CGRect {
        let point = NSEvent.mouseLocation
        return CGRect(x: point.x, y: point.y, width: 1, height: 1)
    }

    private static func appKitRect(fromAX rect: CGRect) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return PanelPlacement.appKitRect(fromAX: rect, mainScreenHeight: mainHeight)
    }
}

/// The Accessibility side of reading a selection. Runs off the main thread.
enum AXSelection {
    struct Result: Sendable {
        var text: String?
        /// In Accessibility coordinates (origin at the top left of the main screen).
        var bounds: CGRect?
        var isSecureField = false
    }

    static func read(pid: pid_t) -> Result {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let focused = AX.element(app, kAXFocusedUIElementAttribute) else { return Result() }

        if AX.string(focused, kAXSubroleAttribute) == kAXSecureTextFieldSubrole {
            return Result(isSecureField: true)
        }

        // Web pages in Safari and Chrome expose the selection as a text marker range,
        // on the focused element or on the web area that holds it.
        if let web = webSelection(startingAt: focused), let text = web.text, !text.isEmpty {
            return web
        }

        let text = AX.string(focused, kAXSelectedTextAttribute)
        return Result(text: text, bounds: selectionBounds(in: focused))
    }

    private static func webSelection(startingAt element: AXUIElement) -> Result? {
        var current: AXUIElement? = element
        for _ in 0..<12 {
            guard let el = current else { return nil }
            if let marker = AX.copy(el, "AXSelectedTextMarkerRange") {
                let text = AX.copy(el, "AXStringForTextMarkerRange", parameter: marker) as? String
                let bounds = AX.rect(AX.copy(el, "AXBoundsForTextMarkerRange", parameter: marker))
                if let text, !text.isEmpty {
                    return Result(text: text, bounds: bounds)
                }
            }
            if AX.string(el, kAXRoleAttribute) == "AXWebArea" { return nil }
            current = AX.element(el, kAXParentAttribute)
        }
        return nil
    }

    private static func selectionBounds(in element: AXUIElement) -> CGRect? {
        guard let range = AX.copy(element, kAXSelectedTextRangeAttribute) else { return nil }
        return AX.rect(AX.copy(element, kAXBoundsForRangeParameterizedAttribute, parameter: range))
    }
}

/// Synthetic key presses for the Cmd+C fallback.
enum Keyboard {
    /// Waits, briefly, for the user to let go of the hotkey's modifiers, so the app sees Cmd+C
    /// and not Cmd+Option+C (which opens the element inspector in Chrome).
    static func waitForModifiersReleased(timeout: Duration = .milliseconds(300)) async {
        let modifiers: CGEventFlags = [.maskAlternate, .maskShift, .maskControl, .maskCommand]
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline, !CGEventSource.flagsState(.hidSystemState).intersection(modifiers).isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    static func pressCommandC() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let key = keyCode(for: "c") ?? CGKeyCode(kVK_ANSI_C)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// The key that types `character` in the user's keyboard layout, so Cmd+C works on Dvorak and friends.
    static func keyCode(for character: Character) -> CGKeyCode? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let layoutData = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data

        return layoutData.withUnsafeBytes { raw -> CGKeyCode? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var deadKeys: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0,
                                            UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                            &deadKeys, chars.count, &length, &chars)
                if status == noErr, length == 1, String(utf16CodeUnits: chars, count: 1) == String(character) {
                    return CGKeyCode(code)
                }
            }
            return nil
        }
    }
}
