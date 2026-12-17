import AppKit
import Testing
@testable import MarginKit

@MainActor
struct ClipboardTests {
    /// A private pasteboard so the tests never touch the real clipboard.
    let pasteboard = NSPasteboard(name: .init("margin-tests-\(UUID().uuidString)"))

    @Test func readsTheCopyAndPutsTheOldClipboardBack() async {
        pasteboard.clearContents()
        let image = NSPasteboard.PasteboardType.png
        let oldItem = NSPasteboardItem()
        oldItem.setString("what the user had copied", forType: .string)
        oldItem.setData(Data([1, 2, 3]), forType: image)
        pasteboard.writeObjects([oldItem])

        let copier = ClipboardCopier(pasteboard: pasteboard) { [pasteboard] in
            pasteboard.clearContents()
            pasteboard.setString("the highlighted sentence", forType: .string)
        }
        let text = await copier.copySelection()

        #expect(text == "the highlighted sentence")
        #expect(pasteboard.string(forType: .string) == "what the user had copied")
        #expect(pasteboard.data(forType: image) == Data([1, 2, 3]))
    }

    @Test func returnsNilAndLeavesTheClipboardAloneWhenNothingIsCopied() async {
        pasteboard.clearContents()
        pasteboard.setString("untouched", forType: .string)
        let before = pasteboard.changeCount

        let copier = ClipboardCopier(pasteboard: pasteboard, timeout: .milliseconds(80)) {}
        let text = await copier.copySelection()

        #expect(text == nil)
        #expect(pasteboard.changeCount == before)
        #expect(pasteboard.string(forType: .string) == "untouched")
    }

    @Test func keepsEveryItemWhenSeveralWereCopied() async {
        pasteboard.clearContents()
        let first = NSPasteboardItem(), second = NSPasteboardItem()
        first.setString("one", forType: .string)
        second.setString("two", forType: .string)
        pasteboard.writeObjects([first, second])

        let copier = ClipboardCopier(pasteboard: pasteboard) { [pasteboard] in
            pasteboard.clearContents()
            pasteboard.setString("selection", forType: .string)
        }
        _ = await copier.copySelection()

        let strings = pasteboard.pasteboardItems?.compactMap { $0.string(forType: .string) }
        #expect(strings == ["one", "two"])
    }

    @Test func treatsAWhitespaceCopyAsNothingSelected() async {
        pasteboard.clearContents()
        let copier = ClipboardCopier(pasteboard: pasteboard) { [pasteboard] in
            pasteboard.clearContents()
            pasteboard.setString("  \n ", forType: .string)
        }
        #expect(await copier.copySelection() == nil)
    }
}
