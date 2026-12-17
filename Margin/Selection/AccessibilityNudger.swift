import AppKit
import ApplicationServices

/// Chrome and Electron apps only build their accessibility tree once an assistive app asks for it.
/// Margin asks once per app, when the app comes to the front, so the first hotkey press there works.
@MainActor
final class AccessibilityNudger {
    var isActive = true

    private var nudged = Set<pid_t>()
    private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app { self?.nudge(app) }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication { nudge(front) }
    }

    private func nudge(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard isActive, Accessibility.isTrusted, !nudged.contains(pid),
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        nudged.insert(pid)

        Task.detached(priority: .utility) {
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.5)
            // Native apps don't know this attribute and ignore it.
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
    }
}
