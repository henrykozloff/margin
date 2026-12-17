import AppKit
import Carbon.HIToolbox

/// Keeps track of the panels on screen.
///
/// There is at most one unpinned panel. It closes on Esc or a click anywhere else.
/// Pinning a panel keeps it open and draggable, and the next selection gets a new panel.
@MainActor
final class PanelManager {
    var onOpenAccessibilitySettings: (() -> Void)?
    var onAddAPIKey: (() -> Void)?

    private let service: NoteService
    private var active: PanelController?
    private var pinned: [PanelController] = []
    private var keyMonitor: Any?
    private var clickMonitor: Any?

    init(service: NoteService) {
        self.service = service
    }

    func show(_ capture: Capture) {
        let panel = active ?? makePanel()
        panel.model.load(capture)
        panel.startNote()
        open(panel, at: capture.anchor)
    }

    func showMessage(_ message: PanelModel.Message, near anchor: CGRect) {
        let panel = active ?? makePanel()
        panel.stopNote()
        panel.model.load(message)
        open(panel, at: anchor)

        if message == .nothingSelected {
            Task { [weak self, weak panel] in
                try? await Task.sleep(for: .seconds(1.6))
                guard let self, let panel, self.active === panel, panel.model.message == .nothingSelected else { return }
                self.closeActive()
            }
        }
    }

    func closeActive() {
        active?.close()
        active = nil
        updateMonitors()
    }

    /// Closes the unpinned panel if it holds keyboard focus. Called before reading a new
    /// selection, so a Cmd+C meant for the reading app doesn't land in the panel instead.
    func closeActiveIfKey() {
        if active?.window.isKeyWindow == true {
            closeActive()
        }
    }

    /// Lets panels that were waiting for an API key carry on.
    func apiKeyChanged() {
        for panel in (active.map { [$0] } ?? []) + pinned {
            panel.apiKeyChanged()
        }
    }

    private func open(_ panel: PanelController, at anchor: CGRect) {
        active = panel
        panel.present(at: anchor)
        updateMonitors()
    }

    private func makePanel() -> PanelController {
        let panel = PanelController(service: service)
        panel.onTogglePin = { [weak self, weak panel] in
            guard let self, let panel else { return }
            panel.model.isPinned ? self.unpin(panel) : self.pin(panel)
        }
        panel.onClose = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.close(panel)
        }
        panel.onOpenAccessibility = { [weak self] in
            self?.closeActive()
            self?.onOpenAccessibilitySettings?()
        }
        panel.onAddAPIKey = { [weak self] in
            self?.onAddAPIKey?()
        }
        return panel
    }

    private func pin(_ panel: PanelController) {
        panel.model.isPinned = true
        if active === panel { active = nil }
        pinned.append(panel)
        updateMonitors()
    }

    private func unpin(_ panel: PanelController) {
        panel.model.isPinned = false
        pinned.removeAll { $0 === panel }
        if let current = active, current !== panel { current.close() }
        active = panel
        updateMonitors()
    }

    private func close(_ panel: PanelController) {
        panel.close()
        pinned.removeAll { $0 === panel }
        if active === panel { active = nil }
        updateMonitors()
    }

    /// Closes the panel in the window with this number. Returns false if it isn't one of ours.
    private func closePanel(windowNumber: Int) -> Bool {
        let all = (active.map { [$0] } ?? []) + pinned
        guard let panel = all.first(where: { $0.window.windowNumber == windowNumber }) else { return false }
        close(panel)
        return true
    }

    /// Esc closes the focused panel. A click in another app closes the unpinned one.
    private func updateMonitors() {
        let needed = active != nil || !pinned.isEmpty
        if needed, keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == UInt16(kVK_Escape) else { return event }
                let windowNumber = event.windowNumber
                let handled = MainActor.assumeIsolated {
                    self?.closePanel(windowNumber: windowNumber) ?? false
                }
                return handled ? nil : event
            }
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.closeActive()
                }
            }
        } else if !needed {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
            keyMonitor = nil
            clickMonitor = nil
        }
    }
}
