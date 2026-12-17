import AppKit
import MarginKit
import Observation

/// The reader's settings, kept in UserDefaults. One shared instance backs the settings window,
/// the notes and the panel.
@Observable
@MainActor
final class SettingsStore {
    enum Look: String, CaseIterable, Identifiable {
        case dark, light
        var id: String { rawValue }
        var name: String { self == .dark ? "Dark" : "Light" }
    }

    private let defaults: UserDefaults

    /// The reader's default style, or nil for the presets' default.
    var styleID: String? { didSet { defaults.set(styleID, forKey: DefaultsKey.styleID) } }
    var lengthID: String? { didSet { defaults.set(lengthID, forKey: DefaultsKey.lengthID) } }
    /// "My background": added to every prompt.
    var background: String { didSet { defaults.set(background, forKey: DefaultsKey.background) } }
    var catalog: StyleCatalog { didSet { saveCatalog() } }
    /// Style per app, by bundle ID.
    var appStyles: [String: String] { didSet { defaults.set(appStyles, forKey: DefaultsKey.appStyles) } }
    /// Apps notes have come from, by bundle ID, so the settings can list them.
    var knownApps: [String: String] { didSet { defaults.set(knownApps, forKey: DefaultsKey.knownApps) } }
    var panelPosition: PanelPlacement.Mode { didSet { defaults.set(panelPosition.rawValue, forKey: DefaultsKey.panelPosition) } }
    var look: Look { didSet { defaults.set(look.rawValue, forKey: DefaultsKey.look) } }

    init(presets: Presets, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        styleID = defaults.string(forKey: DefaultsKey.styleID)
        lengthID = defaults.string(forKey: DefaultsKey.lengthID)
        background = defaults.string(forKey: DefaultsKey.background) ?? ""
        let edits = (defaults.dictionary(forKey: DefaultsKey.styleEdits) as? [String: String]) ?? [:]
        let custom = defaults.data(forKey: DefaultsKey.customStyles)
            .flatMap { try? JSONDecoder().decode([Presets.Style].self, from: $0) } ?? []
        catalog = StyleCatalog(presets: presets, edits: edits, custom: custom)
        appStyles = (defaults.dictionary(forKey: DefaultsKey.appStyles) as? [String: String]) ?? [:]
        knownApps = (defaults.dictionary(forKey: DefaultsKey.knownApps) as? [String: String]) ?? [:]
        panelPosition = defaults.string(forKey: DefaultsKey.panelPosition).flatMap(PanelPlacement.Mode.init) ?? .besideSelection
        look = defaults.string(forKey: DefaultsKey.look).flatMap(Look.init) ?? .dark
    }

    private func saveCatalog() {
        defaults.set(catalog.edits, forKey: DefaultsKey.styleEdits)
        defaults.set(try? JSONEncoder().encode(catalog.custom), forKey: DefaultsKey.customStyles)
    }

    var presets: Presets { catalog.presets }

    /// The prompt options for a note from an app.
    func options(forApp bundleID: String?) -> PromptOptions {
        PromptOptions(
            styleID: catalog.styleID(forApp: bundleID, appStyles: appStyles, defaultID: styleID),
            lengthID: lengthID ?? presets.defaultLength,
            background: background,
            customStyles: catalog.styles)
    }

    /// Remembers an app notes came from, for the per-app list in the settings.
    func noteApp(bundleID: String?, name: String?) {
        guard let bundleID, let name, knownApps[bundleID] != name else { return }
        knownApps[bundleID] = name
    }

    /// Removes a style and every app setting that used it.
    func removeStyle(_ id: String) {
        catalog.removeStyle(id)
        appStyles = appStyles.filter { $0.value != id }
        if styleID == id { styleID = nil }
    }
}
