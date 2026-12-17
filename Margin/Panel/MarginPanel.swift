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

    // Borderless windows can't take focus unless they say so. The panel needs it for Esc and the chat box.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
