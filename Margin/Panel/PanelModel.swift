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

    func load(_ capture: Capture) {
        selection = capture.text
        sourceName = capture.appName
        message = nil
    }

    func load(_ message: Message) {
        selection = ""
        sourceName = nil
        self.message = message
    }
}
