import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: MarginController!
    private var statusMenu: StatusMenu!
    private var welcome: WelcomeWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = MarginController()
        statusMenu = StatusMenu(controller: controller, showWelcome: { [weak self] in self?.showWelcome() })
        controller.showWelcome = { [weak self] in self?.showWelcome() }

        let hasSeenWelcome = UserDefaults.standard.bool(forKey: DefaultsKey.hasSeenWelcome)
        if !hasSeenWelcome || !Accessibility.isTrusted {
            showWelcome()
        }
    }

    /// The first run screen, which explains the app and asks for Accessibility access.
    func showWelcome() {
        if welcome == nil {
            welcome = WelcomeWindowController { [weak self] in
                UserDefaults.standard.set(true, forKey: DefaultsKey.hasSeenWelcome)
                self?.welcome = nil
            }
        }
        welcome?.present()
    }
}

enum DefaultsKey {
    static let isOn = "isOn"
    static let hasSeenWelcome = "hasSeenWelcome"
}
