#if DEBUG
import AppKit
import MarginKit
import SwiftUI

/// Debug builds only. `Margin --render-previews <folder>` draws the panel's main states
/// to PNG files and quits, so its look can be checked without using the app by hand.
@MainActor
enum PreviewRenderer {
    /// `Margin --render-settings <file.png>` draws the settings window, offscreen.
    static func renderSettingsIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-settings"), flag + 1 < args.count else { return false }
        _ = NSApplication.shared
        let suite = "com.hkozloff4.margin.preview"
        UserDefaults().removePersistentDomain(forName: suite)
        let settings = SettingsStore(presets: NoteService.bundledPresets(), defaults: UserDefaults(suiteName: suite)!)
        settings.background = "econ + stats student at Penn"
        settings.knownApps = ["com.apple.Preview": "Preview", "com.google.Chrome": "Google Chrome", "org.zotero.zotero": "Zotero"]
        settings.appStyles = ["org.zotero.zotero": "technical"]

        let view = SettingsView(settings: settings, showAPIKey: {})
            .frame(width: 560, height: 1500)
            .environment(\.colorScheme, .light)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(x: 0, y: 0, width: 560, height: 1500)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[flag + 1]))
        }
        UserDefaults().removePersistentDomain(forName: suite)
        return true
    }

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

    private enum LLMErrorSamples {
        static let overloaded = LLMError.api(APIFailure(status: 529, type: "overloaded_error")).userMessage
    }

    static func samples() -> [(String, PanelModel)] {
        func model(_ text: String, source: String = "Preview", pinned: Bool = false,
                   _ exchanges: [Exchange] = []) -> PanelModel {
            let m = PanelModel()
            m.selection = text
            m.sourceName = source
            m.isPinned = pinned
            m.exchanges = exchanges
            return m
        }
        func exchange(_ state: Exchange.State, _ answer: String = "", question: String? = nil) -> Exchange {
            var e = Exchange()
            e.question = question
            e.answer = answer
            e.state = state
            return e
        }
        let short = "We estimate the employment effect (EE) of the minimum wage using contiguous county pairs that straddle state borders."
        let long = Array(repeating: "Our identification strategy compares adjacent counties across state lines, which share local labor market shocks but face different minimum wages. ", count: 9).joined()
        let note = "The authors compare neighboring counties that sit on opposite sides of a state line. They share the same local economy, so when one side's minimum wage rises and the other's doesn't, the gap in jobs afterward is a fair estimate of what the higher wage did. EE is the paper's shorthand for that gap."
        let longNote = Array(repeating: note, count: 3).joined(separator: "\n\n")

        let nothing = PanelModel()
        nothing.load(.nothingSelected)
        let access = PanelModel()
        access.load(.needsAccess)

        return [
            ("note-waiting", model(short, [exchange(.waiting)])),
            ("note-writing", model(short, [exchange(.writing, "The authors compare neighboring counties that sit on opposite sides")])),
            ("note-done", model(short, [exchange(.done, note)])),
            ("note-light", { let m = model(short, [exchange(.done, note)]); m.look = .light; m.document = .found(title: "Minimum Wages and Employment Across State Borders"); return m }()),
            ("note-with-paper", { let m = model(short, [exchange(.done, note)]); m.document = .found(title: "Minimum Wages and Employment Across State Borders: Evidence from Contiguous Counties"); return m }()),
            ("note-no-document", { let m = model(short, source: "Chrome", [exchange(.writing, "The authors compare neighboring counties")]); m.document = .none("No document found. Explaining the selection alone."); return m }()),
            ("note-long", model(long, source: "Safari", [exchange(.done, longNote)])),
            ("note-pinned", model(short, pinned: true, [exchange(.done, note)])),
            ("note-cut-short", model(short, [exchange(.cutShort, "The authors compare neighboring counties that sit on opposite sides of a state line, and")])),
            ("follow-up-ready", model(short, [exchange(.done, note)])),
            ("follow-up-typing", { let m = model(short, [exchange(.done, note)]); m.draft = "How does this tie to the paper's main claim?"; return m }()),
            ("follow-up-waiting", model(short, [exchange(.done, note), exchange(.waiting, question: "How is this used today?")])),
            ("follow-up-done", model(short, pinned: true, [
                exchange(.done, note),
                exchange(.done, "Border-pair designs are now a standard check in minimum wage studies. Most recent state increases have been studied this way, and the method has spread to other place-based policies such as paid leave mandates.", question: "How is this used today?"),
            ])),
            ("needs-key", model(short, [exchange(.needsKey)])),
            ("failed", model(short, [exchange(.failed(LLMErrorSamples.overloaded))])),
            ("declined", model(short, [exchange(.declined)])),
            ("nothing-selected", nothing),
            ("needs-access", access),
        ]
    }
}
#endif
