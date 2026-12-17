import Foundation
import Observation

/// What one panel is showing.
@Observable
@MainActor
final class PanelModel {
    enum Message: Equatable {
        case nothingSelected
        case needsAccess
    }

    /// The paper behind the selection.
    enum Document: Equatable {
        case looking
        case found(title: String)
        /// Explaining the selection alone, and why.
        case none(String)
    }

    var selection = ""
    var sourceName: String?
    /// Where the selection came from, to find its document.
    var capture: Capture?
    var document = Document.looking
    var message: Message?
    var isPinned = false
    var look = SettingsStore.Look.dark
    /// The note, then any follow-up questions and their answers.
    var exchanges: [Exchange] = []
    /// What the reader is typing in the follow-up box.
    var draft = ""

    /// Follow-ups open once the note itself is written.
    var hasNote: Bool {
        guard let first = exchanges.first else { return false }
        return first.state == .done || first.state == .cutShort
    }

    /// A question can go out when there's a note and no answer is still coming.
    var canAsk: Bool {
        hasNote && !(exchanges.last?.isBusy ?? false)
    }

    func load(_ capture: Capture) {
        selection = capture.text
        sourceName = capture.appName
        self.capture = capture
        document = .looking
        message = nil
        exchanges = []
        draft = ""
    }

    func load(_ message: Message) {
        selection = ""
        sourceName = nil
        capture = nil
        document = .looking
        self.message = message
        exchanges = []
        draft = ""
    }
}
