import AppKit
import KeyboardShortcuts

/// Ties the pieces together: the hotkeys, reading the selection and showing the panel.
@MainActor
final class MarginController {
    /// When off, the explain hotkey is released so Option+Space types normally again.
    private(set) var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: DefaultsKey.isOn)
            applyOnState()
            onStateChange?()
        }
    }

    var onStateChange: (() -> Void)?
    var showWelcome: (() -> Void)?
    var showAPIKey: (() -> Void)?

    let notes: NoteService
    private let reader = SelectionReader()
    private let panels: PanelManager
    private let nudger = AccessibilityNudger()
    private var isCapturing = false

    init(notes: NoteService) {
        self.notes = notes
        panels = PanelManager(service: notes)
        isOn = UserDefaults.standard.object(forKey: DefaultsKey.isOn) as? Bool ?? true
        KeyboardShortcuts.onKeyDown(for: .explainSelection) { [weak self] in
            self?.explainSelection()
        }
        KeyboardShortcuts.onKeyDown(for: .toggleMargin) { [weak self] in
            self?.toggle()
        }
        panels.onOpenAccessibilitySettings = { [weak self] in self?.showWelcome?() }
        panels.onAddAPIKey = { [weak self] in self?.showAPIKey?() }
        applyOnState()
    }

    /// Called after a key is saved or removed.
    func apiKeyChanged() {
        panels.apiKeyChanged()
    }

    func toggle() {
        isOn.toggle()
    }

    func explainSelection() {
        guard isOn, !isCapturing else { return }
        guard Accessibility.isTrusted else {
            panels.showMessage(.needsAccess, near: SelectionReader.mouseAnchor())
            return
        }

        isCapturing = true
        panels.closeActiveIfKey()
        Task {
            defer { isCapturing = false }
            switch await reader.capture() {
            case .selection(let capture):
                notes.settings.noteApp(bundleID: capture.bundleID, name: capture.appName)
                panels.show(capture)
            case .nothingSelected(let capture):
                // Nothing highlighted: open the panel to ask a question instead.
                if let bundleID = capture.bundleID {
                    notes.settings.noteApp(bundleID: bundleID, name: capture.appName)
                }
                panels.showQuestion(capture)
            }
        }
    }

    private func applyOnState() {
        if isOn {
            KeyboardShortcuts.enable(.explainSelection)
        } else {
            KeyboardShortcuts.disable(.explainSelection)
            panels.closeActive()
        }
        nudger.isActive = isOn
    }
}
