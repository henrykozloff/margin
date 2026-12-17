import SwiftUI

/// The buttons and window moves the view asks its controller for.
struct PanelActions {
    var togglePin: () -> Void = {}
    var close: () -> Void = {}
    var openAccessibility: () -> Void = {}
    var sizeChanged: (CGSize) -> Void = { _ in }
    var drag: () -> Void = {}
    var endDrag: () -> Void = {}
}

/// The note in the margin: plain text on a small dark card, one font, no icons.
struct PanelView: View {
    let model: PanelModel
    let actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message = model.message {
                messageView(message)
            } else {
                header
                MaxHeight(Theme.maxBodyHeight) {
                    Scrolling {
                        selectionQuote
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(Theme.padding)
        .frame(width: Theme.panelWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(Theme.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
        .font(Theme.font())
        .foregroundStyle(Theme.text)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { actions.sizeChanged($0) }
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in actions.drag() }
                .onEnded { _ in actions.endDrag() },
            including: model.isPinned ? .all : .subviews
        )
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(model.sourceName ?? "")
                .font(Theme.font(11.5))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 0)
            if model.isPinned {
                TextButton("Close", action: actions.close)
            }
            TextButton(model.isPinned ? "Unpin" : "Pin", action: actions.togglePin)
        }
    }

    /// The highlighted text, set off by a thin highlighter rule.
    private var selectionQuote: some View {
        HStack(alignment: .top, spacing: 9) {
            Rectangle()
                .fill(Theme.highlighter)
                .frame(width: 2)
            Text(model.selection)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func messageView(_ message: PanelModel.Message) -> some View {
        switch message {
        case .nothingSelected:
            Text("Nothing selected.")
                .foregroundStyle(Theme.secondaryText)
        case .needsAccess:
            VStack(alignment: .leading, spacing: 8) {
                Text("Margin needs Accessibility access to read what you select.")
                    .fixedSize(horizontal: false, vertical: true)
                TextButton("Turn it on", action: actions.openAccessibility)
            }
        }
    }
}

/// A button that is only a word, in the panel's font.
struct TextButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(11.5))
                .foregroundStyle(Theme.secondaryText)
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
struct Scrolling<Content: View>: View {
    @Environment(\.isPanelPreview) private var isPreview
    @ViewBuilder let content: Content

    var body: some View {
        if isPreview {
            content.clipped()
        } else {
            ScrollView { content }
        }
    }
}

extension EnvironmentValues {
    /// True while the panel is being drawn to an image by the debug preview renderer.
    @Entry var isPanelPreview = false
}
