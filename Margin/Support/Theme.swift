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

/// The panel's colors. Dark by default; light when the reader picks it in the settings.
struct Palette: Equatable {
    var background: Color
    var text: Color
    var secondaryText: Color
    var hairline: Color
    var highlighter: Color

    static let dark = Palette(background: Theme.background, text: Theme.text, secondaryText: Theme.secondaryText,
                              hairline: Theme.hairline, highlighter: Theme.highlighter)

    /// Warm paper with near-black ink, and a deeper yellow that still shows on white.
    static let light = Palette(
        background: Color(red: 0.985, green: 0.978, blue: 0.962),
        text: Color(red: 0.13, green: 0.12, blue: 0.11),
        secondaryText: Color(red: 0.13, green: 0.12, blue: 0.11).opacity(0.56),
        hairline: Color.black.opacity(0.1),
        highlighter: Color(red: 0.95, green: 0.71, blue: 0.05))
}

extension EnvironmentValues {
    @Entry var palette = Palette.dark
}
