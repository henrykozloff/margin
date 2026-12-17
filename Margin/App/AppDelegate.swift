import AppKit
import MarginKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MarginController!
    private var statusMenu: StatusMenu!
    private var settings: SettingsStore!
    private var history: HistoryStore!
    private var welcome: WelcomeWindowController?
    private var apiKeyWindow: APIKeyWindowController?
    private var settingsWindow: SettingsWindowController?
    private var historyWindow: HistoryWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SingleCopy.takeOver()
        installEditMenu()
        settings = SettingsStore(presets: NoteService.bundledPresets())
        history = HistoryStore(url: HistoryStore.defaultURL)
        controller = MarginController(notes: .live(settings: settings, history: history))
        statusMenu = StatusMenu(controller: controller,
                                showWelcome: { [weak self] in self?.showWelcome() },
                                showAPIKey: { [weak self] in self?.showAPIKey() },
                                showSettings: { [weak self] in self?.showSettings() },
                                showHistory: { [weak self] in self?.showHistory() })
        controller.showWelcome = { [weak self] in self?.showWelcome() }
        controller.showAPIKey = { [weak self] in self?.showAPIKey() }

        let hasSeenWelcome = UserDefaults.standard.bool(forKey: DefaultsKey.hasSeenWelcome)
        if !hasSeenWelcome || !Accessibility.isTrusted {
            showWelcome()
        }
    }

    /// The first run screen, which explains the app and asks for Accessibility access.
    func showWelcome() {
        if welcome == nil {
            welcome = WelcomeWindowController(
                showAPIKey: { [weak self] in self?.showAPIKey() },
                hasAPIKey: { [weak self] in self?.controller.notes.apiKey.isSet ?? false },
                onDone: { [weak self] in
                    UserDefaults.standard.set(true, forKey: DefaultsKey.hasSeenWelcome)
                    self?.welcome = nil
                })
        }
        welcome?.present()
    }

    /// Margin shows no menu bar of its own, but copy, paste, select all and undo only work
    /// in its text fields when a main menu carries those shortcuts.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(NSMenuItem(title: "Margin", action: nil, keyEquivalent: ""))
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    /// Styles, length, background, style per app, panel and shortcuts.
    func showSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                settings: settings,
                showAPIKey: { [weak self] in self?.showAPIKey() },
                onClose: { [weak self] in self?.settingsWindow = nil })
        }
        settingsWindow?.present()
    }

    /// Every note so far, by paper.
    func showHistory() {
        if historyWindow == nil {
            historyWindow = HistoryWindowController(
                history: history,
                onClose: { [weak self] in self?.historyWindow = nil })
        }
        historyWindow?.present()
    }

    /// The window for pasting the Anthropic API key.
    func showAPIKey() {
        if apiKeyWindow == nil {
            apiKeyWindow = APIKeyWindowController(
                service: controller.notes,
                onChange: { [weak self] in self?.controller.apiKeyChanged() },
                onClose: { [weak self] in self?.apiKeyWindow = nil })
        }
        apiKeyWindow?.present()
    }
}

enum DefaultsKey {
    static let isOn = "isOn"
    static let hasSeenWelcome = "hasSeenWelcome"
    static let styleID = "styleID"
    static let lengthID = "lengthID"
    static let background = "background"
    static let styleEdits = "styleEdits"
    static let customStyles = "customStyles"
    static let appStyles = "appStyles"
    static let knownApps = "knownApps"
    static let panelPosition = "panelPosition"
    static let look = "look"
    /// Set once the reader has said, on the first-run screen, whether Margin opens at login.
    static let loginItemDecided = "loginItemDecided"
}
