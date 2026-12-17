import CoreGraphics

/// Works out where the panel goes on screen. All rects use AppKit coordinates (origin at the bottom left).
public enum PanelPlacement {

    public enum Mode: String, CaseIterable, Sendable {
        /// Next to the selection, in the margin to its right when there is room.
        case besideSelection
        /// Against the right edge of the screen, level with the selection.
        case rightEdge
    }

    /// Space between the panel and the selection or the screen edge.
    public static let gap: CGFloat = 12

    /// The panel's frame for a selection at `anchor` on a screen whose usable area is `visible`.
    ///
    /// Beside the selection, the panel's top lines up with the top of the selection.
    /// It goes to the right of the selection, then to the left, then below or above it.
    public static func frame(size: CGSize, anchor: CGRect, visible: CGRect, mode: Mode = .besideSelection) -> CGRect {
        var x: CGFloat
        var y = anchor.maxY - size.height

        switch mode {
        case .rightEdge:
            x = visible.maxX - gap - size.width

        case .besideSelection:
            let right = anchor.maxX + gap
            let left = anchor.minX - gap - size.width
            if right + size.width <= visible.maxX - gap {
                x = right
            } else if left >= visible.minX + gap {
                x = left
            } else {
                // No room on either side, so sit under the selection, or over it.
                x = anchor.minX
                let below = anchor.minY - gap - size.height
                y = below >= visible.minY + gap ? below : anchor.maxY + gap
            }
        }

        return clamp(CGRect(x: x, y: y, width: size.width, height: size.height), to: visible)
    }

    /// The same panel at a new height, keeping its top edge where it is so text grows downwards.
    public static func resize(_ frame: CGRect, toHeight height: CGFloat, visible: CGRect) -> CGRect {
        let resized = CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
        return clamp(resized, to: visible)
    }

    /// Moves a rect so it sits inside `visible`, keeping `gap` from the edges where it fits.
    static func clamp(_ rect: CGRect, to visible: CGRect) -> CGRect {
        var r = rect
        let minX = visible.minX + gap, maxX = visible.maxX - gap - r.width
        let minY = visible.minY + gap, maxY = visible.maxY - gap - r.height
        r.origin.x = maxX >= minX ? min(max(r.minX, minX), maxX) : visible.minX
        r.origin.y = maxY >= minY ? min(max(r.minY, minY), maxY) : visible.maxY - r.height
        return r
    }

    /// Converts a rect from Accessibility coordinates (origin at the top left of the main screen)
    /// to AppKit coordinates (origin at its bottom left).
    public static func appKitRect(fromAX rect: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}
