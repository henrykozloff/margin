import AppKit
import MarginKit
import SwiftUI

/// One panel on screen: its window, what it shows, and where it sits.
@MainActor
final class PanelController {
    let model = PanelModel()
    let window = MarginPanel()
    private let note: NoteSession

    var onTogglePin: (() -> Void)?
    var onClose: (() -> Void)?
    var onOpenAccessibility: (() -> Void)?
    var onAddAPIKey: (() -> Void)?

    private var hosting: PanelHostingView!
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?
    /// How many drag updates have reached the panel. The self-test reads it.
    private(set) var dragUpdates = 0

    private let settings: SettingsStore

    init(service: NoteService) {
        note = NoteSession(service: service, model: model)
        settings = service.settings

        var actions = PanelActions()
        actions.togglePin = { [weak self] in self?.onTogglePin?() }
        actions.close = { [weak self] in self?.onClose?() }
        actions.openAccessibility = { [weak self] in self?.onOpenAccessibility?() }
        actions.addAPIKey = { [weak self] in self?.onAddAPIKey?() }
        actions.retry = { [weak self] in self?.note.retry() }
        actions.ask = { [weak self] question in
            self?.model.draft = ""
            self?.note.ask(question)
        }
        actions.sizeChanged = { [weak self] size in self?.fit(height: size.height) }
        actions.drag = { [weak self] in self?.drag() }
        actions.endDrag = { [weak self] in self?.dragStart = nil }

        hosting = PanelHostingView(rootView: PanelView(model: model, actions: actions))
        hosting.sizingOptions = [.intrinsicContentSize]

        // A plain container, so the window never resizes itself to the SwiftUI content.
        let container = NSView()
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        window.contentView = container
    }

    var isVisible: Bool { window.isVisible }

    /// Shows the panel beside `anchor`, a rect in AppKit screen coordinates.
    func present(at anchor: CGRect) {
        model.look = settings.look
        window.appearance = NSAppearance(named: settings.look == .light ? .aqua : .darkAqua)
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let visible = Self.screen(containing: anchor).visibleFrame
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: visible, mode: settings.panelPosition)
        window.setFrame(frame, display: true)
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        window.orderFrontRegardless()
        window.makeKey()
    }

    func close() {
        note.cancel()
        window.orderOut(nil)
    }

    /// Starts writing the note for the selection the model holds.
    func startNote() {
        note.start()
    }

    /// Gets ready for a question with nothing highlighted: looks for the paper and waits.
    func startQuestion() {
        note.startQuestion()
    }

    func stopNote() {
        note.cancel()
    }

    /// Picks the note up again once an API key has been saved.
    func apiKeyChanged() {
        note.retryIfWaitingForKey()
    }

    /// Keeps the top edge still while the content grows or shrinks.
    private func fit(height: CGFloat) {
        guard window.isVisible, abs(height - window.frame.height) > 0.5 else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let frame = PanelPlacement.resize(window.frame, toHeight: height, visible: visible)
        window.setFrame(frame, display: true)
    }

    /// Moves the panel with the pointer. Uses screen coordinates, since the view moves with the window.
    private func drag() {
        dragUpdates += 1
        let mouse = NSEvent.mouseLocation
        if dragStart == nil {
            dragStart = (mouse, window.frame.origin)
        }
        guard let start = dragStart else { return }
        window.setFrameOrigin(CGPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                      y: start.origin.y + mouse.y - start.mouse.y))
    }

    #if DEBUG
    /// For the self-test: lays the panel out far off every screen, without showing it or taking focus.
    func placeOffscreen() {
        window.canTakeFocus = false
        model.look = settings.look
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        window.setFrame(CGRect(origin: CGPoint(x: -30000, y: -30000), size: size), display: true)
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        // In the window list, so events can find it, but on no screen and without focus.
        window.orderFrontRegardless()
    }

    /// The view a click at `point`, in window coordinates, would land on.
    func view(at point: CGPoint) -> NSView? {
        window.contentView?.hitTest(point)
    }
    #endif

    private static func screen(containing rect: CGRect) -> NSScreen {
        let point = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.screens.first { $0.frame.intersects(rect) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}

/// The panel's SwiftUI content. It takes the click that focuses the panel too, so a drag
/// or a button works on the first click.
final class PanelHostingView: NSHostingView<PanelView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
