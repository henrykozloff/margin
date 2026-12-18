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

        renderWindow(SettingsView(settings: settings, showAPIKey: {}), size: CGSize(width: 560, height: 1100),
                     to: URL(fileURLWithPath: args[flag + 1]))
        UserDefaults().removePersistentDomain(forName: suite)
        return true
    }

    /// `Margin --render-history <file.png> [dark]` draws the history window with sample notes, offscreen.
    static func renderHistoryIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--render-history"), flag + 1 < args.count else { return false }
        _ = NSApplication.shared
        let history = HistoryStore()
        let borders = HistoryEntry.Paper(title: "Minimum Wages and Employment Across State Borders",
                                         source: NSHomeDirectory() + "/Papers/dube-lester-reich-2010.pdf")
        let resnet = HistoryEntry.Paper(title: "Deep Residual Learning for Image Recognition", source: "https://arxiv.org/pdf/1512.03385")
        let now = Date()
        let samples = [
            HistoryEntry(createdAt: now.addingTimeInterval(-86_400 * 2), selection: "We reformulate the layers as learning residual functions with reference to the layer inputs.",
                         appName: "Safari", paper: resnet, styleName: "Technical",
                         exchanges: [.init(answer: "Instead of asking each block of layers to learn the whole mapping, they ask it to learn only the change it should make to its input. Deep networks train more easily that way.")]),
            HistoryEntry(createdAt: now.addingTimeInterval(-3_600 * 5), selection: "We estimate the employment effect (EE) of the minimum wage using contiguous county pairs that straddle state borders.",
                         appName: "Preview", paper: borders, styleName: "Plain English",
                         exchanges: [.init(answer: "The authors compare neighboring counties on opposite sides of a state line. They share the same local economy, so the gap in jobs after one side raises its minimum wage is a fair estimate of what the higher wage did.")]),
            HistoryEntry(createdAt: now.addingTimeInterval(-60 * 12), updatedAt: now.addingTimeInterval(-60 * 9),
                         selection: "Restaurants show the largest earnings gains and no measurable job losses.",
                         appName: "Preview", paper: borders, styleName: "Plain English",
                         exchanges: [.init(answer: "Restaurant workers, who earn closest to the minimum, got the biggest raises, and restaurants didn't cut jobs to pay for them."),
                                     .init(question: "How does this tie to the paper's main claim?",
                                           answer: "It's the cleanest case for it: where the minimum wage bites hardest, pay rises and employment holds steady.")]),
            HistoryEntry(createdAt: now.addingTimeInterval(-86_400 * 4), selection: "Inflation expectations remain well anchored.",
                         appName: "Google Chrome", paper: nil, styleName: "Plain English",
                         exchanges: [.init(answer: "People expect prices to keep rising at about the pace the central bank targets, even after a few bad months.")]),
        ]
        for entry in samples { history.save(entry) }
        let dark = args.dropFirst(flag + 2).first == "dark"
        renderWindow(HistoryView(history: history), size: CGSize(width: 880, height: 620),
                     to: URL(fileURLWithPath: args[flag + 1]), appearance: dark ? .darkAqua : .aqua)
        return true
    }

    /// Draws a SwiftUI view in an offscreen window, so windows can be checked without a screen.
    private static func renderWindow(_ view: some View, size: CGSize, to url: URL, appearance: NSAppearance.Name = .aqua) {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
        }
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

        func question(_ exchanges: [Exchange] = [], found: Bool = true) -> PanelModel {
            let m = model("", exchanges)
            m.asksFirst = true
            m.document = found ? .found(title: "Minimum Wages and Employment Across State Borders") : .none("No document found. Claude will answer without one.")
            return m
        }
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
            ("ask-empty", question()),
            ("ask-no-document", question(found: false)),
            ("ask-waiting", question([exchange(.waiting, question: "What does the paper find for restaurants?")])),
            ("ask-done", question([exchange(.done, "Restaurants show the largest earnings gains and no measurable job losses, which the authors read as evidence that the wage floor raised pay without costing jobs in that sector.", question: "What does the paper find for restaurants?")])),
            ("needs-access", access),
        ]
    }
}
#endif
