import AppKit
import KeyboardShortcuts
import MarginKit
import SwiftUI

/// Every note so far, grouped by paper, with a search across papers and notes.
@MainActor
final class HistoryWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClose: () -> Void

    init(history: HistoryStore, onClose: @escaping () -> Void) {
        self.onClose = onClose
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 880, height: 620),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Margin History"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = CGSize(width: 640, height: 400)
        let hosting = NSHostingView(rootView: HistoryView(history: history))
        hosting.sizingOptions = []
        window.contentView = hosting
        if !window.setFrameUsingName("MarginHistory") { window.center() }
        window.setFrameAutosaveName("MarginHistory")
    }

    func present() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

struct HistoryView: View {
    let history: HistoryStore
    @State private var query = ""
    @State private var selection: String?

    var body: some View {
        let groups = HistoryIndex.groups(history.entries, matching: query)
        let shown = groups.first { $0.id == selection } ?? groups.first
        HStack(spacing: 0) {
            sidebar(groups, shown: shown?.id)
                .frame(width: 270)
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: 1)
            detail(shown)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(Theme.font())
    }

    // MARK: Papers

    private func sidebar(_ groups: [HistoryIndex.Group], shown: String?) -> some View {
        VStack(spacing: 0) {
            TextField("Search papers and notes", text: $query)
                .textFieldStyle(.roundedBorder)
                .font(Theme.font(13))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            List(selection: Binding(get: { shown }, set: { selection = $0 })) {
                ForEach(groups) { group in
                    PaperRow(group: group, searching: !query.isEmpty)
                        .tag(group.id)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Notes

    @ViewBuilder
    private func detail(_ group: HistoryIndex.Group?) -> some View {
        if let group {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PaperHeader(group: group)
                        .padding(.bottom, 18)
                    ForEach(group.entries) { entry in
                        Rectangle()
                            .fill(Color.primary.opacity(0.1))
                            .frame(height: 1)
                        HistoryNoteView(entry: entry, onDelete: { history.delete(entry.id) })
                    }
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 26)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(group.id)
            .background(Color(nsColor: .textBackgroundColor))
        } else {
            VStack(spacing: 6) {
                if history.entries.isEmpty {
                    Text("No notes yet.")
                    Text("Highlight text in any app and press \(shortcut) to start one.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Nothing matches \u{201C}\(query)\u{201D}.")
                        .foregroundStyle(.secondary)
                }
                if let problem = history.problem {
                    Text(problem)
                        .font(Theme.font(12))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
            }
            .multilineTextAlignment(.center)
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
    }

    private var shortcut: String {
        KeyboardShortcuts.getShortcut(for: .explainSelection)?.description ?? "the Margin shortcut"
    }
}

/// A paper in the list: its title, and how many notes it has.
private struct PaperRow: View {
    let group: HistoryIndex.Group
    let searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(group.paper?.title ?? "No document")
                .font(Theme.font(13.5))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Text(subtitle)
                .font(Theme.font(11.5))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .help(group.paper?.title ?? "Notes made without a document open")
    }

    private var subtitle: String {
        let count = searching && group.entries.count < group.total
            ? "\(group.entries.count) of \(group.total) notes"
            : group.total == 1 ? "1 note" : "\(group.total) notes"
        return "\(count) · \(group.lastActivity.formatted(.relative(presentation: .named)))"
    }
}

/// The paper's title, where it lives, and a way to open it again.
private struct PaperHeader: View {
    let group: HistoryIndex.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.paper?.title ?? "No document")
                .font(Theme.font(20, weight: .semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if let paper = group.paper {
                    Text(paper.location)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let url = paper.url, canOpen(url) {
                        QuietButton("Open") { NSWorkspace.shared.open(url) }
                    }
                } else {
                    Text("Notes made without a document open.")
                }
            }
            .font(Theme.font(12))
            .foregroundStyle(.secondary)
        }
    }

    private func canOpen(_ url: URL) -> Bool {
        !url.isFileURL || FileManager.default.fileExists(atPath: url.path)
    }
}

/// One note as it was in the panel: the highlight, the note, then each follow-up.
struct HistoryNoteView: View {
    let entry: HistoryEntry
    let onDelete: () -> Void
    @State private var confirmingDelete = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Text(details)
                Spacer(minLength: 0)
                // Copy and delete show while the pointer is over the note, so the page stays quiet.
                QuietButton("Copy", underlined: false, action: copy)
                    .opacity(hovering ? 1 : 0)
                QuietButton("Delete", underlined: false) { confirmingDelete = true }
                    .opacity(hovering ? 1 : 0)
            }
            .font(Theme.font(11.5))
            .foregroundStyle(.secondary)
            // A question asked with nothing highlighted has no quote.
            if !entry.selection.isEmpty {
                HStack(alignment: .top, spacing: 9) {
                    Rectangle()
                        .fill(Theme.highlighter)
                        .frame(width: 2)
                    Text(entry.selection)
                        .font(Theme.font(12.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(Array(entry.exchanges.enumerated()), id: \.offset) { _, exchange in
                VStack(alignment: .leading, spacing: 5) {
                    if let question = exchange.question {
                        Text(question)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(exchange.answer)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if exchange.cutShort {
                        Text("The note was cut short.")
                            .font(Theme.font(12.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, exchange.question == nil ? 0 : 4)
            }
        }
        .textSelection(.enabled)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Copy Note", action: copy)
            Divider()
            Button("Delete Note…", role: .destructive) { confirmingDelete = true }
        }
        .confirmationDialog("Delete this note?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        } message: {
            Text("It will be removed from history for good.")
        }
    }

    /// The note and its follow-ups as plain text, each answer under its question.
    private func copy() {
        let parts = entry.exchanges.map { exchange in
            exchange.question.map { $0 + "\n" + exchange.answer } ?? exchange.answer
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: "\n\n"), forType: .string)
    }

    private var details: String {
        var parts = [entry.createdAt.formatted(date: .abbreviated, time: .shortened)]
        if let app = entry.appName { parts.append(app) }
        parts.append(entry.styleName)
        return parts.joined(separator: " · ")
    }
}

/// A word that acts as a button, quiet like the text around it.
private struct QuietButton: View {
    let title: String
    let underlined: Bool
    let action: () -> Void

    init(_ title: String, underlined: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.underlined = underlined
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .underline(underlined)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
