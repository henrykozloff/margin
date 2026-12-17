import AppKit
import Combine
import KeyboardShortcuts
import SwiftUI

/// The first run screen: what Margin does, and a button to turn on Accessibility access.
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onDone: () -> Void

    init(onDone: @escaping () -> Void) {
        self.onDone = onDone
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 320),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(Theme.background)
        window.delegate = self
        window.contentView = NSHostingView(rootView: WelcomeView(done: { [weak self] in self?.window.close() }))
    }

    func present() {
        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onDone()
    }
}

struct WelcomeView: View {
    let done: () -> Void
    @State private var isTrusted = Accessibility.isTrusted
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
                Text("Access is on. Try it now: highlight a sentence anywhere and press \(shortcut).")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Done", action: done)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Open Accessibility Settings") {
                    Accessibility.requestAccess()
                }
                .keyboardShortcut(.defaultAction)
                Text("Switch Margin on in the list. This window notices on its own.")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .font(Theme.font(14))
        .foregroundStyle(Theme.text)
        .padding(28)
        .padding(.top, 8)
        .frame(width: 460, alignment: .leading)
        .preferredColorScheme(.dark)
        .onReceive(poll) { _ in
            isTrusted = Accessibility.isTrusted
        }
    }

    private var shortcut: String {
        KeyboardShortcuts.getShortcut(for: .explainSelection)?.description ?? "your shortcut"
    }
}
