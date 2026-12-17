import AppKit
import MarginKit
import SwiftUI

/// One panel on screen: its window, what it shows, and where it sits.
@MainActor
final class PanelController {
    let model = PanelModel()
    let window = MarginPanel()

    var onTogglePin: (() -> Void)?
    var onClose: (() -> Void)?
    var onOpenAccessibility: (() -> Void)?

    private var hosting: NSHostingView<PanelView>!
    private var dragStart: (mouse: CGPoint, origin: CGPoint)?

    init() {
        var actions = PanelActions()
        actions.togglePin = { [weak self] in self?.onTogglePin?() }
        actions.close = { [weak self] in self?.onClose?() }
        actions.openAccessibility = { [weak self] in self?.onOpenAccessibility?() }
        actions.sizeChanged = { [weak self] size in self?.fit(height: size.height) }
        actions.drag = { [weak self] in self?.drag() }
        actions.endDrag = { [weak self] in self?.dragStart = nil }

        hosting = NSHostingView(rootView: PanelView(model: model, actions: actions))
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
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let visible = Self.screen(containing: anchor).visibleFrame
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: visible, mode: .besideSelection)
        window.setFrame(frame, display: true)
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        window.orderFrontRegardless()
        window.makeKey()
    }

    func close() {
        window.orderOut(nil)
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
        let mouse = NSEvent.mouseLocation
        if dragStart == nil {
            dragStart = (mouse, window.frame.origin)
        }
        guard let start = dragStart else { return }
        window.setFrameOrigin(CGPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                      y: start.origin.y + mouse.y - start.mouse.y))
    }

    private static func screen(containing rect: CGRect) -> NSScreen {
        let point = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(point) }
            ?? NSScreen.screens.first { $0.frame.intersects(rect) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}
