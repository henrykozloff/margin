import AppKit

/// A floating panel that takes keyboard focus without pulling focus away from the app being read,
/// the way Spotlight does. Its look comes entirely from the SwiftUI view inside it.
final class MarginPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        // The panel is always dark, so text fields, the caret and selections should be too.
        appearance = NSAppearance(named: .darkAqua)
    }

    #if DEBUG
    /// The self-test turns this off, so its panel never takes focus from the app in front.
    var canTakeFocus = true
    override var canBecomeKey: Bool { canTakeFocus }
    #else
    // Borderless windows can't take focus unless they say so. The panel needs it for Esc and the chat box.
    override var canBecomeKey: Bool { true }
    #endif
    override var canBecomeMain: Bool { false }

    /// AppKit spends the first click on a window that isn't focused on focusing it. Taking focus
    /// first means that click reaches the panel too, so a drag or a button works straight away.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow {
            makeKey()
        }
        super.sendEvent(event)
    }
}
