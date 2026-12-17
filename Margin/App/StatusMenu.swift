import AppKit
import KeyboardShortcuts

/// The menu bar icon and its menu.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: MarginController
    private let showWelcome: () -> Void
    private let showAPIKey: () -> Void
    private let showSettings: () -> Void
    private let showHistory: () -> Void

    init(controller: MarginController, showWelcome: @escaping () -> Void, showAPIKey: @escaping () -> Void,
         showSettings: @escaping () -> Void, showHistory: @escaping () -> Void) {
        self.controller = controller
        self.showWelcome = showWelcome
        self.showAPIKey = showAPIKey
        self.showSettings = showSettings
        self.showHistory = showHistory
        super.init()

        let image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        image?.accessibilityDescription = "Margin"
        item.button?.image = image

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        controller.onStateChange = { [weak self] in self?.refreshIcon() }
        refreshIcon()
    }

    private func refreshIcon() {
        // A dimmed icon means Margin is off.
        item.button?.appearsDisabled = !controller.isOn
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = NSMenuItem(title: controller.isOn ? "Margin is on" : "Margin is off", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        let toggle = NSMenuItem(title: controller.isOn ? "Turn Off" : "Turn On", action: #selector(toggle), keyEquivalent: "")
        toggle.target = self
        toggle.setShortcut(for: .toggleMargin)
        menu.addItem(toggle)

        let explain = NSMenuItem(title: "Explain Selection", action: #selector(explain), keyEquivalent: "")
        explain.target = self
        explain.isEnabled = controller.isOn
        explain.setShortcut(for: .explainSelection)
        menu.addItem(explain)

        menu.addItem(.separator())

        if !Accessibility.isTrusted {
            let access = NSMenuItem(title: "Turn On Accessibility Access…", action: #selector(openWelcome), keyEquivalent: "")
            access.target = self
            menu.addItem(access)
        }

        let history = NSMenuItem(title: "History…", action: #selector(openHistory), keyEquivalent: "y")
        history.target = self
        menu.addItem(history)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let key = NSMenuItem(title: controller.notes.apiKey.isSet ? "API Key…" : "Add API Key…",
                             action: #selector(openAPIKey), keyEquivalent: "")
        key.target = self
        menu.addItem(key)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Margin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func toggle() {
        controller.toggle()
    }

    @objc private func explain() {
        // Let the menu close first, so focus is back in the app with the selection.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [controller] in
            controller.explainSelection()
        }
    }

    @objc private func openWelcome() {
        showWelcome()
    }

    @objc private func openAPIKey() {
        showAPIKey()
    }

    @objc private func openSettings() {
        showSettings()
    }

    @objc private func openHistory() {
        showHistory()
    }
}
