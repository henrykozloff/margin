import AppKit

/// Margin is a menu bar app with no Dock icon (LSUIElement is set in Info.plist).
@main
enum Main {
    @MainActor
    static func main() {
        #if DEBUG
        if PreviewRenderer.runIfRequested() { return }
        if SelfTest.runIfRequested() { return }
        if PreviewRenderer.renderSettingsIfRequested() { return }
        if PreviewRenderer.renderHistoryIfRequested() { return }
        if AXDump.runIfRequested() { return }
        #endif

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
