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

    var selection = ""
    var sourceName: String?
    var message: Message?
    var isPinned = false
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
        message = nil
        exchanges = []
        draft = ""
    }

    func load(_ message: Message) {
        selection = ""
        sourceName = nil
        self.message = message
        exchanges = []
        draft = ""
    }
}
