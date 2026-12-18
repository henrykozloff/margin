import AppKit
import KeyboardShortcuts
import MarginKit
import SwiftUI
import UniformTypeIdentifiers

/// The settings: one page, no tabs.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClose: () -> Void

    init(settings: SettingsStore, showAPIKey: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.onClose = onClose
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 700),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Margin Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = CGSize(width: 500, height: 420)
        let hosting = NSHostingView(rootView: SettingsView(settings: settings, showAPIKey: showAPIKey))
        // The form scrolls on its own, so the window keeps whatever size the reader gives it.
        hosting.sizingOptions = []
        window.contentView = hosting
        if !window.setFrameUsingName("MarginSettings") { window.center() }
        window.setFrameAutosaveName("MarginSettings")
    }

    func present() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

struct SettingsView: View {
    @Bindable var settings: SettingsStore
    let showAPIKey: () -> Void
    @State private var editingID: String = ""
    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginProblem: String?

    var body: some View {
        Form {
            general
            notes
            styles
            apps
            panel
            shortcuts
            Section("Anthropic") {
                LabeledContent("API key") {
                    Button("Change…", action: showAPIKey)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if editingID.isEmpty { editingID = currentStyleID }
        }
    }

    // MARK: Margin

    private var general: some View {
        Section {
            Text("Highlight text in any app and press \(shortcutText).")
            Toggle("Open Margin at login", isOn: Binding(
                get: { opensAtLogin },
                set: { on in
                    loginProblem = LoginItem.set(on)
                    opensAtLogin = LoginItem.isOn
                    UserDefaults.standard.set(true, forKey: DefaultsKey.loginItemDecided)
                }))
            if LoginItem.needsApproval {
                LabeledContent("macOS is waiting for you to allow it under Login Items.") {
                    Button("Open Login Items…", action: LoginItem.openSystemSettings)
                }
                .foregroundStyle(.secondary)
            }
            if let loginProblem {
                Text(loginProblem)
                    .foregroundStyle(.secondary)
            }
            // The menu bar icon can be hidden behind the notch, so quitting can't depend on it.
            LabeledContent("Margin runs in the menu bar") {
                Button("Quit Margin") { NSApp.terminate(nil) }
            }
        } header: {
            Text("Margin")
        }
    }

    private var shortcutText: String {
        KeyboardShortcuts.getShortcut(for: .explainSelection)?.description ?? "the Explain Selection shortcut"
    }

    // MARK: Notes

    private var notes: some View {
        Section {
            Picker("Style", selection: Binding(get: { currentStyleID }, set: { settings.styleID = $0 })) {
                ForEach(settings.catalog.styles) { style in
                    Text(style.name).tag(style.id)
                }
            }
            Picker("Length", selection: Binding(get: { settings.lengthID ?? settings.presets.defaultLength },
                                                set: { settings.lengthID = $0 })) {
                ForEach(settings.presets.lengths, id: \.id) { length in
                    Text(length.name).tag(length.id)
                }
            }
            .pickerStyle(.segmented)
            TextField("My background", text: $settings.background, prompt: Text("e.g. economics and statistics student"), axis: .vertical)
                .lineLimit(1...3)
        } header: {
            Text("Notes")
        } footer: {
            Text("Your background goes in with every note, so explanations start from what you know.")
                .foregroundStyle(.secondary)
        }
    }

    private var currentStyleID: String {
        settings.catalog.styleID(forApp: nil, appStyles: [:], defaultID: settings.styleID)
    }

    // MARK: Styles

    private var styles: some View {
        Section {
            Picker("Edit style", selection: $editingID) {
                ForEach(settings.catalog.styles) { style in
                    Text(style.name).tag(style.id)
                }
            }
            if let style = settings.catalog.style(id: editingID) {
                if !style.builtIn {
                    TextField("Name", text: Binding(get: { style.name },
                                                    set: { settings.catalog.rename(style.id, to: $0) }))
                }
                TextEditor(text: Binding(get: { style.instruction },
                                         set: { settings.catalog.setInstruction($0, for: style.id) }))
                    .font(.body)
                    .frame(minHeight: 96)
                    .scrollContentBackground(.hidden)
                HStack {
                    if style.builtIn {
                        Button("Reset to Default") { settings.catalog.reset(style.id) }
                            .disabled(!settings.catalog.isEdited(style.id))
                    } else {
                        Button("Delete Style", role: .destructive) {
                            settings.removeStyle(style.id)
                            editingID = currentStyleID
                        }
                    }
                    Spacer()
                    Button("Add Style") {
                        editingID = settings.catalog.addStyle().id
                    }
                }
            }
        } header: {
            Text("Styles")
        } footer: {
            Text("Each style is a short instruction added after Margin's own rules, so it only needs to say how notes in that style differ.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Apps

    private var apps: some View {
        Section {
            if settings.knownApps.isEmpty {
                Text("Apps you highlight in show up here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(knownApps, id: \.bundleID) { app in
                Picker(app.name, selection: Binding(
                    get: { settings.appStyles[app.bundleID] ?? "" },
                    set: { settings.appStyles[app.bundleID] = $0.isEmpty ? nil : $0 })) {
                    Text("Default").tag("")
                    ForEach(settings.catalog.styles) { style in
                        Text(style.name).tag(style.id)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Add App…", action: addApp)
            }
        } header: {
            Text("Style per app")
        }
    }

    private var knownApps: [(bundleID: String, name: String)] {
        settings.knownApps.map { (bundleID: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else { return }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        settings.noteApp(bundleID: bundleID, name: name)
    }

    // MARK: Panel and shortcuts

    private var panel: some View {
        Section("Panel") {
            Picker("Position", selection: $settings.panelPosition) {
                Text("Beside the selection").tag(PanelPlacement.Mode.besideSelection)
                Text("Docked to the right edge").tag(PanelPlacement.Mode.rightEdge)
            }
            .pickerStyle(.radioGroup)
            Picker("Look", selection: $settings.look) {
                ForEach(SettingsStore.Look.allCases) { look in
                    Text(look.name).tag(look)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var shortcuts: some View {
        Section("Shortcuts") {
            KeyboardShortcuts.Recorder("Explain the selection", name: .explainSelection)
            KeyboardShortcuts.Recorder("Turn Margin on or off", name: .toggleMargin)
        }
    }
}
