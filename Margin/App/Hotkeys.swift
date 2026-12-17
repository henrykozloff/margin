import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Reads the selection and opens the panel. Option+Space unless the user changes it.
    static let explainSelection = Self("explainSelection", initial: .init(.space, modifiers: [.option]))
    /// Turns Margin on or off without going to the menu bar.
    static let toggleMargin = Self("toggleMargin", initial: .init(.m, modifiers: [.control, .option]))
}
