import SwiftUI

/// Margin's whole visual language: one font, a dark panel, and a highlighter yellow used sparingly.
enum Theme {
    static let panelWidth: CGFloat = 340
    static let maxBodyHeight: CGFloat = 440
    static let cornerRadius: CGFloat = 12
    static let padding: CGFloat = 14

    /// The one font. New York, the system serif, so notes read like print rather than chat.
    static func font(_ size: CGFloat = 13.5, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static let background = Color(red: 0.105, green: 0.105, blue: 0.11)
    static let text = Color(red: 0.93, green: 0.91, blue: 0.88)
    static let secondaryText = text.opacity(0.58)
    static let hairline = Color.white.opacity(0.09)
    static let highlighter = Color(red: 1.0, green: 0.83, blue: 0.23)
}
