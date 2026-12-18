import Foundation
import Observation

/// What one panel is showing.
@Observable
@MainActor
final class PanelModel {
    enum Message: Equatable {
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
    /// Opened with nothing highlighted, so the reader's own question comes first.
    var asksFirst = false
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

    /// The question box shows once the note is written, or straight away with nothing highlighted.
    var showsAskField: Bool {
        hasNote || asksFirst
    }

    /// A question can go out when the box is showing and no answer is still coming.
    var canAsk: Bool {
        showsAskField && !(exchanges.last?.isBusy ?? false)
    }

    var askPrompt: String {
        guard asksFirst, exchanges.isEmpty else { return "Ask a follow-up" }
        if case .found = document { return "Ask about this paper" }
        return "Ask a question"
    }

    func load(_ capture: Capture) {
        selection = capture.text
        sourceName = capture.appName
        self.capture = capture
        document = .looking
        message = nil
        exchanges = []
        draft = ""
        asksFirst = false
    }

    /// Nothing highlighted: an empty question box, and the app in front to find the paper in.
    func load(question capture: Capture) {
        load(capture)
        selection = ""
        asksFirst = true
    }

    func load(_ message: Message) {
        selection = ""
        sourceName = nil
        capture = nil
        document = .looking
        self.message = message
        exchanges = []
        draft = ""
        asksFirst = false
    }
}
