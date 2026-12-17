#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only. `Margin --render-previews <folder>` draws the panel's main states
/// to PNG files and quits, so its look can be checked without using the app by hand.
@MainActor
enum PreviewRenderer {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-previews"), flag + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[flag + 1])
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for (name, model) in samples() {
            let view = PanelView(model: model, actions: PanelActions())
                .padding(40)
                .background(Color(red: 0.96, green: 0.95, blue: 0.92))
                .environment(\.isPanelPreview, true)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let cgImage = renderer.cgImage else { continue }
            let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
            try? png?.write(to: folder.appendingPathComponent("\(name).png"))
        }
        return true
    }

    static func samples() -> [(String, PanelModel)] {
        func model(_ text: String, source: String = "Preview", pinned: Bool = false) -> PanelModel {
            let m = PanelModel()
            m.selection = text
            m.sourceName = source
            m.isPinned = pinned
            return m
        }
        let short = "We estimate the employment effect (EE) of the minimum wage using contiguous county pairs that straddle state borders."
        let long = Array(repeating: "Our identification strategy compares adjacent counties across state lines, which share local labor market shocks but face different minimum wages. ", count: 9).joined()

        let nothing = PanelModel()
        nothing.load(.nothingSelected)
        let access = PanelModel()
        access.load(.needsAccess)

        return [
            ("selection", model(short)),
            ("selection-long", model(long, source: "Safari")),
            ("pinned", model(short, pinned: true)),
            ("nothing-selected", nothing),
            ("needs-access", access),
        ]
    }
}
#endif
