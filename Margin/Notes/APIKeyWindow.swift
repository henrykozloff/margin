import AppKit
import MarginKit
import SwiftUI

/// A small window to paste the Anthropic API key into. The key goes to the login keychain.
@MainActor
final class APIKeyWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClose: () -> Void

    init(service: NoteService, onChange: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onClose = onClose
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 440, height: 300),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "API Key"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(Theme.background)
        window.delegate = self
        let view = APIKeyView(apiKey: service.apiKey, checkKey: service.checkKey, onChange: onChange,
                              done: { [weak self] in self?.window.close() })
        window.contentView = NSHostingView(rootView: view)
    }

    func present() {
        NSApp.activate()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

struct APIKeyView: View {
    let apiKey: CachedSecret
    let checkKey: (String) async -> AnthropicProvider.KeyCheck
    let onChange: () -> Void
    let done: () -> Void

    private enum Status: Equatable {
        case idle
        case checking
        case saved(String)
        case problem(String)
    }

    @State private var draft = ""
    @State private var hasKey = false
    @State private var status = Status.idle

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Anthropic API key")
                .font(Theme.font(20, weight: .semibold))

            Text("Margin writes its notes with Claude, using your own API key. The key stays in your Mac's keychain. When you ask for a note, the text you highlighted is sent to Anthropic.")
                .fixedSize(horizontal: false, vertical: true)

            SecureField(hasKey ? "Paste a new key to replace the saved one" : "sk-ant-…", text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .onSubmit(save)

            HStack(spacing: 12) {
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || status == .checking)
                if hasKey {
                    Button("Remove Saved Key", action: remove)
                }
                Spacer()
                Button("Done", action: done)
            }

            statusLine

            Text("Create a key in the Claude Console under API Keys. Notes are billed to that account.")
                .font(Theme.font(12))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Theme.font(14))
        .foregroundStyle(Theme.text)
        .padding(28)
        .padding(.top, 8)
        .frame(width: 440, alignment: .leading)
        .preferredColorScheme(.dark)
        .onAppear { hasKey = apiKey.isSet }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch status {
        case .idle:
            Text(hasKey ? "A key is saved." : "No key saved yet.")
                .foregroundStyle(Theme.secondaryText)
        case .checking:
            Text("Checking the key with Anthropic…")
                .foregroundStyle(Theme.secondaryText)
        case .saved(let message), .problem(let message):
            Text(message)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func save() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, status != .checking else { return }
        status = .checking
        Task {
            let result = await checkKey(key)
            switch result {
            case .rejected(.api(let failure)) where failure.status == 401 || failure.status == 403:
                status = .problem(LLMError.api(failure).userMessage)
                return
            default:
                break
            }
            do {
                try apiKey.save(key)
            } catch {
                status = .problem("Couldn't save the key to the keychain: \(error.localizedDescription)")
                return
            }
            draft = ""
            hasKey = true
            onChange()
            if case .rejected(let error) = result {
                status = .saved("Saved, but Anthropic couldn't confirm it yet: \(error.userMessage)")
            } else {
                status = .saved("Saved. Margin is ready to write notes.")
            }
        }
    }

    private func remove() {
        do {
            try apiKey.remove()
            hasKey = false
            status = .saved("The key was removed from the keychain.")
            onChange()
        } catch {
            status = .problem("Couldn't remove the key: \(error.localizedDescription)")
        }
    }
}
