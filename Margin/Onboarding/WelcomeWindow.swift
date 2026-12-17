import AppKit
import Combine
import KeyboardShortcuts
import Observation
import SwiftUI

/// The first run screen: what Margin does, a button to turn on Accessibility access,
/// and one to add the Anthropic API key.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onDone: () -> Void
    private let choices = WelcomeChoices()

    init(showAPIKey: @escaping () -> Void, hasAPIKey: @escaping () -> Bool, onDone: @escaping () -> Void) {
        self.onDone = onDone
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 380),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(Theme.background)
        window.delegate = self
        window.contentView = NSHostingView(rootView: WelcomeView(
            choices: choices,
            showAPIKey: showAPIKey,
            hasAPIKey: hasAPIKey,
            done: { [weak self] in self?.window.close() }))
    }

    func present() {
        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // The login checkbox is asked about once. Closing the window answers it either way.
        if choices.askAboutLogin {
            UserDefaults.standard.set(true, forKey: DefaultsKey.loginItemDecided)
            if choices.openAtLogin && !LoginItem.isOn { LoginItem.set(true) }
        }
        onDone()
    }
}

/// What the reader picks on the first-run screen.
@MainActor
@Observable
final class WelcomeChoices {
    /// Margin is meant to be always running, so this starts ticked.
    var openAtLogin = true
    let askAboutLogin = !UserDefaults.standard.bool(forKey: DefaultsKey.loginItemDecided) && !LoginItem.isOn
}

struct WelcomeView: View {
    @Bindable var choices: WelcomeChoices
    let showAPIKey: () -> Void
    let hasAPIKey: () -> Bool
    let done: () -> Void
    @State private var isTrusted = Accessibility.isTrusted
    @State private var keySaved = false
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Margin")
                .font(Theme.font(24, weight: .semibold))

            Text("Highlight text in any app and press \(shortcut). A short note appears beside it, like one written in the margin.")
                .fixedSize(horizontal: false, vertical: true)

            Text("To read what you highlight, Margin needs Accessibility access. It only reads a selection when you press the shortcut.")
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if isTrusted {
                Text("Accessibility access is on.")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Button("Open Accessibility Settings") {
                    Accessibility.requestAccess()
                }
                .keyboardShortcut(keySaved ? nil : .defaultAction)
                Text("Switch Margin on in the list. This window notices on its own.")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
            }

            Text("The notes are written by Claude, using your own Anthropic API key.")
                .fixedSize(horizontal: false, vertical: true)
            if keySaved {
                Text("Your API key is saved.")
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Button("Add API Key…", action: showAPIKey)
            }

            if choices.askAboutLogin {
                Toggle("Open Margin when you log in, so it's always ready", isOn: $choices.openAtLogin)
                    .toggleStyle(.checkbox)
            }

            if isTrusted && keySaved {
                Text("All set. Highlight a sentence anywhere and press \(shortcut).")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Done", action: done)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .font(Theme.font(14))
        .foregroundStyle(Theme.text)
        .padding(28)
        .padding(.top, 8)
        .frame(width: 460, alignment: .leading)
        .preferredColorScheme(.dark)
        .onAppear {
            keySaved = hasAPIKey()
        }
        .onReceive(poll) { _ in
            isTrusted = Accessibility.isTrusted
            keySaved = hasAPIKey()
        }
    }

    private var shortcut: String {
        KeyboardShortcuts.getShortcut(for: .explainSelection)?.description ?? "your shortcut"
    }
}
