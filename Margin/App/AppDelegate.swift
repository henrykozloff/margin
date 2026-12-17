import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MarginController!
    private var statusMenu: StatusMenu!
    private var welcome: WelcomeWindowController?
    private var apiKeyWindow: APIKeyWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = MarginController(notes: .live())
        statusMenu = StatusMenu(controller: controller,
                                showWelcome: { [weak self] in self?.showWelcome() },
                                showAPIKey: { [weak self] in self?.showAPIKey() })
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
}
