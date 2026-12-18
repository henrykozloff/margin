# App notes: reading the selection and the open document

How Margin gets the selected text, where to put the panel, and which document is open, for each app we care about. Each section ends with what to try first and when to fall back to Cmd+C.

Status: written from Apple, Electron and Chromium docs, forum reports, and known behavior. Items marked **verify** have not been tested on a real machine yet. Please update this file as milestones 1 and 4 confirm or correct things.

Implemented in milestone 4 (`Margin/Documents/DocumentLocator.swift`), in this order: `AXDocument` on the focused window; `AXURL` on the web area (from the focused element up, else the first one in the window); for web pages that aren't PDFs, the page's whole text through `AXStartTextMarker`/`AXEndTextMarker` and `AXStringForTextMarkerRange` (**verify** in Safari and Chrome); a window title that is nothing but a web address (Safari's PDF viewer); AppleScript through `osascript` with a 3 second limit for Preview, Acrobat Pro, Safari and Chromium browsers; then the window title, matched against `~/Zotero/storage` for Zotero and looked up with Spotlight (`mdfind`) for anything else that names a `.pdf`. None of this has been run against the real apps yet.

## Summary

| App | Bundle ID | AX selected text | Selection bounds | Document | Cmd+C fallback |
|---|---|---|---|---|---|
| Preview | `com.apple.Preview` | Usually works | `AXBoundsForRange` | `AXDocument` on the window | Rarely |
| Acrobat / Reader | `com.adobe.Acrobat.Pro`, `com.adobe.Reader` | Often missing | Often missing | AppleScript (Pro), window title (Reader) | Often |
| Chrome (web pages) | `com.google.Chrome` | Works after enabling AX | Text markers | `AXURL` on the web area | First hotkey press only |
| Chrome (PDF viewer) | same | Usually missing | Usually missing | `AXURL` or AppleScript | Always |
| Safari | `com.apple.Safari` | Works | Text markers | `AXURL` on the web area | Rarely |
| Safari (PDF viewer) | same | Missing | Missing | Window title is the address | Always |
| Zotero 7 | `org.zotero.zotero` | Unreliable | Unreliable | Window title plus Zotero lookup | Almost always |

Practical rule: try Accessibility, and if the text is empty, do the Cmd+C fallback. For position, try AX bounds, and if that fails use the mouse location (the user just finished dragging, so the pointer is almost always at the end of the selection).

## General setup

- Accessibility does not work in a sandboxed app. Margin must ship without App Sandbox, which is fine for a Developer ID .dmg.
- Check trust with `AXIsProcessTrustedWithOptions` and show the first run screen if it returns false.
- Each rebuild with a different signature can silently drop the Accessibility grant. Sign debug builds with the same team, and if things stop working run `tccutil reset Accessibility <bundle id>` and grant again.
- AX calls are synchronous IPC to the other app and can hang when that app is busy. Set a short timeout and do the work off the main thread.
- AX rects use a top left origin on the primary screen. AppKit uses bottom left. Convert before placing the panel.

```swift
import ApplicationServices
import AppKit

let systemWide = AXUIElementCreateSystemWide()

func setupAX() {
    // 250 ms is plenty; a stuck app should not freeze Margin.
    AXUIElementSetMessagingTimeout(systemWide, 0.25)
}

func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
    return value as? T
}

func paramAttr<T>(_ el: AXUIElement, _ name: String, _ param: CFTypeRef) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyParameterizedAttributeValue(el, name as CFString, param, &value) == .success else { return nil }
    return value as? T
}

func focusedElement() -> AXUIElement? {
    attr(systemWide, kAXFocusedUIElementAttribute)
}

/// AX gives top left origin rects. Flip to AppKit coordinates.
func toAppKit(_ r: CGRect) -> CGRect {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
}
```

## Reading the selection

### Plain AX (Preview, Safari, most native apps)

```swift
func axSelectedText() -> String? {
    guard let el = focusedElement(),
          let text: String = attr(el, kAXSelectedTextAttribute),
          !text.isEmpty else { return nil }
    return text
}
```

### Web content (Safari and Chrome)

Web views also expose the selection as a text marker range. This is the most reliable way to get bounds in a browser, because the focused element is often the whole web area and `AXSelectedTextRange` there can be missing.

```swift
func webSelection(in el: AXUIElement) -> (text: String?, bounds: CGRect?) {
    guard let marker: CFTypeRef = attr(el, "AXSelectedTextMarkerRange") else { return (nil, nil) }
    let text: String? = paramAttr(el, "AXStringForTextMarkerRange", marker)
    var rect: CGRect?
    if let v: AXValue = paramAttr(el, "AXBoundsForTextMarkerRange", marker) {
        var r = CGRect.zero
        if AXValueGetValue(v, .cgRect, &r) { rect = r }
    }
    return (text, rect)
}
```

### Selection bounds for native text

```swift
func axSelectionBounds(_ el: AXUIElement) -> CGRect? {
    guard let rangeValue: AXValue = attr(el, kAXSelectedTextRangeAttribute),
          let boundsValue: AXValue = paramAttr(el, kAXBoundsForRangeParameterizedAttribute, rangeValue)
    else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(boundsValue, .cgRect, &rect), rect.width > 0 || rect.height > 0 else { return nil }
    return rect
}
```

For a selection spanning many lines this returns the union rect. Anchor the panel to its right edge, or to the last line if the rect is taller than the screen.

### Cmd+C fallback

Needed for Acrobat, the Chrome PDF viewer and Zotero, and as a safety net everywhere else.

Things that bite:

- The user is still holding Option when the hotkey fires. Set the event flags explicitly to `.maskCommand` only, otherwise the app may see Cmd+Option+C (in Chrome that opens the element inspector).
- The copy is asynchronous. Poll `changeCount` for up to about 300 ms instead of sleeping a fixed time.
- Save every pasteboard item with all its types, not just the string, or you will wipe the user's copied image or file.
- Clipboard managers may record the temporary copy. We cannot mark another app's copy as transient, so restore as soon as the text is read.
- If `changeCount` never changes, there was no selection. Show "Nothing selected" rather than old clipboard text.
- macOS refuses synthetic key presses from a process whose app was replaced on disk while it ran (checked Dec 18, 2026 on macOS 26). The window server logs "Sender is prohibited from synthesizing events" and the copy never happens, so it looks like nothing was selected. Quit Margin and open it again after replacing it.

```swift
func copyFallback() async -> String? {
    let pb = NSPasteboard.general
    let saved = pb.pasteboardItems?.map { item -> NSPasteboardItem in
        let copy = NSPasteboardItem()
        for type in item.types {
            if let data = item.data(forType: type) { copy.setData(data, forType: type) }
        }
        return copy
    } ?? []
    let before = pb.changeCount

    let src = CGEventSource(stateID: .combinedSessionState)
    let cKey: CGKeyCode = 8 // kVK_ANSI_C
    let down = CGEvent(keyboardEventSource: src, virtualKey: cKey, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: cKey, keyDown: false)
    down?.flags = .maskCommand
    up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)

    var text: String?
    for _ in 0..<30 {
        try? await Task.sleep(nanoseconds: 10_000_000)
        if pb.changeCount != before {
            text = pb.string(forType: .string)
            break
        }
    }

    pb.clearContents()
    if !saved.isEmpty { pb.writeObjects(saved) }
    return text?.isEmpty == false ? text : nil
}
```

## Finding the open document

Try in this order: `AXDocument` on the focused window, then `AXURL` on the web area, then per app AppleScript, then the window title.

```swift
func focusedWindow(pid: pid_t) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    return attr(app, kAXFocusedWindowAttribute)
}

/// Preview and other document based apps. Returns a file URL.
func axDocumentURL(pid: pid_t) -> URL? {
    guard let win = focusedWindow(pid: pid),
          let s: String = attr(win, kAXDocumentAttribute) else { return nil }
    return URL(string: s)
}

/// Safari and Chrome. Walk up from the focused element to the AXWebArea.
func webAreaURL() -> URL? {
    var el = focusedElement()
    while let current = el {
        if let role: String = attr(current, kAXRoleAttribute), role == "AXWebArea" {
            return attr(current, kAXURLAttribute) as URL?
        }
        el = attr(current, kAXParentAttribute)
    }
    return nil
}
```

AppleScript needs the Automation permission (`NSAppleEventsUsageDescription` in Info.plist plus a one time prompt per target app) and, under Hardened Runtime, the `com.apple.security.automation.apple-events` entitlement. Use it only when AX gives nothing, so most users never see that prompt.

```swift
func runAppleScript(_ source: String) -> String? {
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    return error == nil ? result?.stringValue : nil
}
```

## Per app notes

### Preview

- `AXSelectedText` on the focused element generally works for PDF text. Preview's AX tree has changed across macOS versions, so always start from `kAXFocusedUIElementAttribute` rather than walking a fixed path.
- Bounds: `AXBoundsForRange` with `AXSelectedTextRange`. **Verify** on multi page selections.
- Document: `AXDocument` on the focused window returns a `file://` URL. No extra permission needed.
- AppleScript fallback: `tell application "Preview" to get path of front document`.
- Scanned PDFs with no text layer return nothing for both AX and Cmd+C. Say so in the panel.

### Adobe Acrobat and Acrobat Reader

- Page content is drawn by Adobe's own engine and its macOS AX support is thin. Expect `AXSelectedText` to be nil and go straight to Cmd+C. **Verify** on the current Acrobat version.
- Acrobat sometimes copies with odd line breaks and hyphenation. Normalize: join lines, remove a hyphen at a line end when the next line starts lowercase.
- Bounds: usually unavailable. Use the mouse location.
- Document (Acrobat Pro): AppleScript `tell application "Adobe Acrobat" to get file alias of active doc` and convert the alias to a POSIX path. The app name in the script may be "Adobe Acrobat" or "Adobe Acrobat Pro" depending on install. **Verify**.
- Document (Reader): its AppleScript support is minimal. Try `AXDocument` first. If that is empty, take the file name from the window title (`kAXTitleAttribute`) and look it up with Spotlight (`NSMetadataQuery` on `kMDItemFSName`), preferring the most recently opened match.

### Google Chrome

- Chrome builds its accessibility tree lazily. Until an assistive app asks for it, `AXSelectedText` and text markers return nothing. Set `AXManualAccessibility` on Chrome's app element (and on any Electron app). Do this once when Margin sees the app become active, not on every hotkey, because the first call after enabling is slow.
- Avoid `AXEnhancedUserInterface` unless `AXManualAccessibility` fails. It also turns on VoiceOver style behavior and is known to break window managers like Magnet.
- Even after enabling, the very first hotkey press may come back empty. Fall back to Cmd+C that once.
- Selection and bounds: text marker attributes above.
- Document: `AXURL` on the `AXWebArea`. AppleScript fallback: `tell application "Google Chrome" to get URL of active tab of front window`.
- Same approach should work for Arc, Brave and Edge, with their own bundle IDs and app names. **Verify**.

Built in PDF viewer:

- The viewer runs in a separate process and its text is not exposed in a way that returns a selection. Use Cmd+C.
- The URL is the PDF itself (or a `file://` path for local files). For remote PDFs, download with `URLSession`, then check the response starts with `%PDF`. Paywalled papers return a login page because Margin does not have Chrome's cookies. Treat that as "no document found". For arXiv, rewrite `arxiv.org/abs/<id>` to `arxiv.org/pdf/<id>` so abstract pages also get the full paper.

### Safari

- WebKit enables accessibility for any trusted client, no extra flag needed.
- Selection and bounds: text marker attributes. `AXSelectedText` on the focused element also works in most pages.
- Document: `AXURL` on the `AXWebArea`. AppleScript fallback: `tell application "Safari" to get URL of front document`.
- PDFs (checked Dec 18, 2026, Safari on macOS 26): Safari shows a PDF in its own viewer, an `AXGroup` with subrole `AXPDFPluginSubrole` holding one `AXPage` per page. There is no `AXWebArea`, no `AXURL` anywhere and no `AXDocument` on the window, and Safari doesn't report a focused element while it is in the background. The `AXPage` elements list `AXSelectedText`, but it came back empty in every check (no PDF selection to test against yet), so the selection comes from Cmd+C. The window title is the PDF's address when the PDF has no title of its own, as on arXiv, and Margin takes the document from it. Otherwise it falls back to AppleScript.
- Same paywall and `%PDF` check as Chrome.

### Zotero 7

- Zotero is built on Firefox and its reader is pdf.js inside an iframe. Forum reports say VoiceOver could not read reader text on Zotero 6, and Zotero 7 improved accessibility but macOS results are unconfirmed. Plan on Cmd+C. Try `AXManualAccessibility` and then `AXEnhancedUserInterface` once, and keep AX only if it proves reliable. **Verify**.
- Bounds: plan on the mouse location.
- Document: no `AXDocument` and no AppleScript. Options, best first:
  1. Zotero 7 local API. The user turns on "Allow other applications on this computer to communicate with Zotero" in Zotero settings, then `http://localhost:23119/api/users/0/items?q=<title>` finds the item by the reader tab title, and its PDF attachment lives in `~/Zotero/storage/<attachment key>/`. **Verify** the exact endpoints.
  2. Read `~/Zotero/zotero.sqlite` read only. Zotero holds a lock, so copy the file first. Match the window title against item titles. As a last resort, ask the user to drag the PDF onto the panel once, and remember the mapping from title to path.
- Zotero can also be set to open PDFs in Preview, which makes everything above work. Worth a hint in the panel when the document is not found.

## Putting it together

```swift
struct Capture {
    var text: String
    var anchor: CGRect      // AppKit coordinates
    var document: URL?
}

func capture() async -> Capture? {
    guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
    let pid = app.processIdentifier
    let el = focusedElement()

    var text: String?
    var rect: CGRect?

    if let el {
        let web = webSelection(in: el)
        text = web.text ?? axSelectedText()
        rect = web.bounds ?? axSelectionBounds(el)
    }
    if text == nil { text = await copyFallback() }
    guard let text else { return nil }

    let mouse = NSEvent.mouseLocation
    let anchor = rect.map(toAppKit) ?? CGRect(x: mouse.x, y: mouse.y, width: 1, height: 1)
    let doc = axDocumentURL(pid: pid) ?? webAreaURL()
    return Capture(text: text, anchor: anchor, document: doc)
}
```

## Checking an app

Debug builds can print what an app exposes, using Margin's own Accessibility access. Open them with `open -n -g` so Margin's grant applies; each writes its file and quits.

- `open -n -g build.noindex/Margin.app --args --dump-ax <pid> <file>`: the focused element and the elements above it, then the window's tree, with any selection found.
- `open -n -g build.noindex/Margin.app --args --locate <pid> <file>`: the document Margin finds through Accessibility, without AppleScript.
- `open -n -g build.noindex/Margin.app --args --post-test <file>`: moves the pointer to where it already is, to see whether macOS lets Margin synthesize events (look for "prohibited from synthesizing" in `log show --last 1m --predicate 'process == "WindowServer"'`).

## Sources

- [Electron accessibility guide](https://electronjs.org/docs/latest/tutorial/accessibility) (`AXManualAccessibility`)
- [accessibility-dev list on `AXEnhancedUserInterface` side effects](https://lists.apple.com/archives/accessibility-dev/2020/Sep/msg00007.html)
- [Chromium accessibility overview](https://chromium.googlesource.com/chromium/src/+/da170c2267b2201954efe1c8fa5d2d89ab09f7bf/docs/accessibility/overview.md) (tree is enabled on demand)
- [MacScripter on Preview `AXSelectedText` after the AX tree changed](https://macscripter.net/t/el-cap-returns-no-value-for-axselectedtext/69406)
- [Zotero forums on reader accessibility on macOS](https://forums.zotero.org/discussion/comment/465359)
- [Acrobat interapplication communication (AppleScript) guide](https://opensource.adobe.com/dc-acrobat-sdk-docs/library/interapp/index.html)
