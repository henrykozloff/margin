import AppKit
import SwiftUI

/// The buttons and window moves the view asks its controller for.
struct PanelActions {
    var togglePin: () -> Void = {}
    var close: () -> Void = {}
    var openAccessibility: () -> Void = {}
    var addAPIKey: () -> Void = {}
    var retry: () -> Void = {}
    var ask: (String) -> Void = { _ in }
    var sizeChanged: (CGSize) -> Void = { _ in }
    var drag: () -> Void = {}
    var endDrag: () -> Void = {}
}

/// The note in the margin: plain text on a small dark card, one font, no icons.
struct PanelView: View {
    let model: PanelModel
    let actions: PanelActions

    private var palette: Palette { model.look == .light ? .light : .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = model.message {
                messageView(message)
            } else {
                header
                if hasBody {
                    MaxHeight(Theme.maxBodyHeight) {
                        Scrolling(follow: latestQuestion) {
                            VStack(alignment: .leading, spacing: 14) {
                                if !model.selection.isEmpty {
                                    selectionQuote
                                }
                                if case .none(let note) = model.document {
                                    Text(note)
                                        .font(Theme.font(11.5))
                                        .foregroundStyle(palette.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                ForEach(model.exchanges) { exchange in
                                    ExchangeView(exchange: exchange, actions: actions)
                                        .id(exchange.id)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if model.showsAskField {
                    AskField(model: model, ask: actions.ask)
                }
            }
        }
        .padding(Theme.padding)
        .frame(width: Theme.panelWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(palette.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: 1)
        )
        .font(Theme.font())
        .foregroundStyle(palette.text)
        .environment(\.palette, palette)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { actions.sizeChanged($0) }
        // Drag anywhere on the panel to move it off the text, pinned or not.
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in actions.drag() }
                .onEnded { _ in actions.endDrag() }
        )
    }

    /// Something to show above the question box. A panel opened to ask a question starts with none.
    private var hasBody: Bool {
        if !model.selection.isEmpty || !model.exchanges.isEmpty { return true }
        if case .none = model.document { return true }
        return false
    }

    /// The newest follow-up, which the scroll view brings into view when it's asked.
    private var latestQuestion: UUID? {
        model.exchanges.count > 1 ? model.exchanges.last?.id : nil
    }

    /// The paper's title once it's found, otherwise the app the text came from.
    private var headerTitle: String {
        if case .found(let title) = model.document { return title }
        return model.sourceName ?? ""
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(headerTitle)
                .font(Theme.font(11.5))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(headerTitle)
            Spacer(minLength: 0)
            if model.isPinned {
                TextButton("Close", action: actions.close)
            }
            TextButton(model.isPinned ? "Unpin" : "Pin", action: actions.togglePin)
        }
    }

    /// The highlighted text, quieter than the note and set off by a thin highlighter rule.
    private var selectionQuote: some View {
        HStack(alignment: .top, spacing: 9) {
            Rectangle()
                .fill(palette.highlighter)
                .frame(width: 2)
            Text(model.selection)
                .font(Theme.font(12.5))
                .foregroundStyle(palette.secondaryText)
                .lineSpacing(2)
                .lineLimit(4)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func messageView(_ message: PanelModel.Message) -> some View {
        switch message {
        case .needsAccess:
            VStack(alignment: .leading, spacing: 8) {
                Text("Margin needs Accessibility access to read what you select.")
                    .fixedSize(horizontal: false, vertical: true)
                TextButton("Turn it on", action: actions.openAccessibility)
            }
        }
    }
}

/// The follow-up box: one plain line under a hairline. Return sends.
struct AskField: View {
    @Bindable var model: PanelModel
    @Environment(\.palette) private var palette
    let ask: (String) -> Void
    @FocusState private var isFocused: Bool
    @Environment(\.isPanelPreview) private var isPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(palette.hairline)
                .frame(height: 1)
            if isPreview {
                // Text fields are AppKit controls, which preview renders can't draw.
                Text(model.draft.isEmpty ? model.askPrompt : model.draft)
                    .foregroundStyle(model.draft.isEmpty ? palette.secondaryText : palette.text)
            } else {
                TextField(model.askPrompt, text: $model.draft)
                    .textFieldStyle(.plain)
                    .font(Theme.font())
                    .foregroundStyle(palette.text)
                    .focused($isFocused)
                    .onSubmit(send)
            }
        }
        .onAppear { isFocused = true }
    }

    private func send() {
        guard model.canAsk, !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        ask(model.draft)
        isFocused = true
    }
}

/// One answer: the note itself, or a follow-up question and its answer.
struct ExchangeView: View {
    let exchange: Exchange
    let actions: PanelActions
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let question = exchange.question {
                Text(question)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            answer
        }
    }

    @ViewBuilder
    private var answer: some View {
        switch exchange.state {
        case .waiting:
            WritingDots()
        case .writing, .done:
            note(exchange.answer)
        case .cutShort:
            note(exchange.answer)
            aside("The note was cut short.")
        case .declined:
            aside("Claude declined to write about this.")
        case .needsKey:
            VStack(alignment: .leading, spacing: 8) {
                Text("Add your Anthropic API key to get notes.")
                    .fixedSize(horizontal: false, vertical: true)
                TextButton("Add API Key…", action: actions.addAPIKey)
            }
        case .failed(let message):
            if !exchange.answer.isEmpty {
                note(exchange.answer)
            }
            VStack(alignment: .leading, spacing: 8) {
                aside(message)
                TextButton("Try Again", action: actions.retry)
            }
        }
    }

    /// Not selectable, so a drag on the text moves the panel. Right-click copies it.
    private func note(_ text: String) -> some View {
        Text(text)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .contextMenu {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
    }

    private func aside(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(12.5))
            .foregroundStyle(palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Three quiet dots while Claude thinks.
struct WritingDots: View {
    @Environment(\.palette) private var palette
    private let step = 0.35

    var body: some View {
        TimelineView(.periodic(from: .now, by: step)) { context in
            let lit = Int(context.date.timeIntervalSinceReferenceDate / step) % 3
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(palette.secondaryText)
                        .frame(width: 4, height: 4)
                        .opacity(index == lit ? 1 : 0.35)
                }
            }
            .frame(height: 18)
        }
        .accessibilityLabel("Writing the note")
    }
}

/// A button that is only a word, in the panel's font.
struct TextButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(11.5))
                .foregroundStyle(palette.secondaryText)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Takes its child's natural height, but never more than `limit`, so a ScrollView inside
/// hugs short text and scrolls long text.
struct MaxHeight: Layout {
    let limit: CGFloat

    init(_ limit: CGFloat) {
        self.limit = limit
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let natural = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? natural.width, height: min(natural.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A vertical ScrollView, except in preview renders, where ScrollView draws nothing.
/// When `follow` changes, the view with that id scrolls to the top.
struct Scrolling<Content: View>: View {
    @Environment(\.isPanelPreview) private var isPreview
    var follow: UUID?
    @ViewBuilder let content: Content

    var body: some View {
        if isPreview {
            // Fill the height MaxHeight gives, then cut off what doesn't fit.
            content
                .frame(maxHeight: .infinity, alignment: .top)
                .clipShape(Rectangle())
        } else {
            ScrollViewReader { proxy in
                ScrollView { content }
                    .onChange(of: follow) { _, id in
                        guard let id else { return }
                        // Let the new question lay out first.
                        DispatchQueue.main.async {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(id, anchor: .top)
                            }
                        }
                    }
            }
        }
    }
}

extension EnvironmentValues {
    /// True while the panel is being drawn to an image by the debug preview renderer.
    @Entry var isPanelPreview = false
}
