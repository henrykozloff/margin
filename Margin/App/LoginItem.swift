import AppKit
import os
import ServiceManagement

/// Opening Margin when you log in, through the system's Login Items.
@MainActor
enum LoginItem {
    private static let log = Logger(subsystem: "com.hkozloff4.margin", category: "login")

    static var isOn: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// macOS can hold a new login item back until it's allowed in System Settings.
    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Turns opening at login on or off. Returns what went wrong, if macOS refused.
    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            log.error("Couldn't turn opening at login \(on ? "on" : "off", privacy: .public): \(String(describing: error), privacy: .public)")
            return "macOS didn't allow that: \(error.localizedDescription)"
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// Only one copy of Margin runs at a time. A copy opened later, such as a new version
/// dropped into Applications, takes over from the one already running, so two copies
/// never answer the same shortcut.
@MainActor
enum SingleCopy {
    static func takeOver() {
        let me = NSRunningApplication.current
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        where other.processIdentifier != me.processIdentifier {
            // Margin keeps nothing unsaved, so a plain SIGTERM is a clean way to end the old copy,
            // and unlike a quit Apple event it needs no permission.
            kill(other.processIdentifier, SIGTERM)
        }
    }
}
