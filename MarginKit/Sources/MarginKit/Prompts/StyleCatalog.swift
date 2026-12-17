import Foundation

/// The explanation styles as the reader sees them: the built-in presets with any edits
/// to their instructions, then the reader's own styles.
public struct StyleCatalog: Sendable, Equatable {
    public let presets: Presets
    /// Edited instructions for built-in styles, by style ID.
    public private(set) var edits: [String: String]
    /// The reader's own styles, in the order they were added.
    public private(set) var custom: [Presets.Style]

    public init(presets: Presets, edits: [String: String] = [:], custom: [Presets.Style] = []) {
        self.presets = presets
        self.edits = edits.filter { id, text in presets.styles.contains { $0.id == id && $0.instruction != text } }
        self.custom = custom
    }

    /// Every style, built-in first.
    public var styles: [Presets.Style] {
        presets.styles.map { style in
            var style = style
            if let edit = edits[style.id] { style.instruction = edit }
            return style
        } + custom
    }

    public func style(id: String) -> Presets.Style? {
        styles.first { $0.id == id }
    }

    public func isEdited(_ id: String) -> Bool {
        edits[id] != nil
    }

    public func isBuiltIn(_ id: String) -> Bool {
        presets.styles.contains { $0.id == id }
    }

    /// Changes a style's instruction. For a built-in style this is kept as an edit,
    /// and setting it back to the preset's text drops the edit.
    public mutating func setInstruction(_ text: String, for id: String) {
        if let preset = presets.styles.first(where: { $0.id == id }) {
            edits[id] = text == preset.instruction ? nil : text
        } else if let index = custom.firstIndex(where: { $0.id == id }) {
            custom[index].instruction = text
        }
    }

    /// Puts a built-in style's instruction back to the preset.
    public mutating func reset(_ id: String) {
        edits[id] = nil
    }

    public mutating func rename(_ id: String, to name: String) {
        guard let index = custom.firstIndex(where: { $0.id == id }) else { return }
        custom[index].name = name
    }

    /// Adds a style of the reader's own, starting from the presets' template.
    @discardableResult
    public mutating func addStyle(id: String = "custom_\(UUID().uuidString.lowercased())") -> Presets.Style {
        let template = presets.customStyleTemplate
        let taken = Set(styles.map(\.name))
        var name = template.name
        var number = 2
        while taken.contains(name) {
            name = "\(template.name) \(number)"
            number += 1
        }
        let style = Presets.Style(id: id, name: name, builtIn: false, instruction: template.instruction)
        custom.append(style)
        return style
    }

    public mutating func removeStyle(_ id: String) {
        custom.removeAll { $0.id == id }
    }

    /// The style to use for a note from an app: the app's own choice if it still exists,
    /// else the reader's default, else the presets' default.
    public func styleID(forApp bundleID: String?, appStyles: [String: String], defaultID: String?) -> String {
        if let bundleID, let chosen = appStyles[bundleID], style(id: chosen) != nil { return chosen }
        if let defaultID, style(id: defaultID) != nil { return defaultID }
        return presets.defaultStyle
    }
}
