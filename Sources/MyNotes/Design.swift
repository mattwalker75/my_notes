// The design tokens every window uses (the same family as Bookmark Manager, Data Syncer and App Starter): one type
// scale, hairline-edged surfaces, and colours that follow the light or dark look. The accent comes from `Theme`.
import SwiftUI
import MyNotesCore

enum DS {
    static let title = Font.system(size: 24, weight: .bold)
    static let heading = Font.system(size: 17, weight: .semibold)
    static let section = Font.system(size: 14, weight: .semibold)
    static let body = Font.system(size: 14)
    static let secondary = Font.system(size: 13)
    static let small = Font.system(size: 12)
    static let mono = Font.system(size: 12.5, design: .monospaced)

    static let radius: CGFloat = 10
    static let radiusSmall: CGFloat = 7
    static let pad: CGFloat = 16
    static let gap: CGFloat = 12

    static func surface(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.06) : Color(nsColor: .controlBackgroundColor) }
    static func edge(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.09) }
    /// the folder tree's ground
    static func panel(_ s: ColorScheme) -> Color { Theme.palette?.panel ?? (s == .dark ? Color.black.opacity(0.18) : Color.black.opacity(0.03)) }
    static func hover(_ s: ColorScheme) -> Color { s == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05) }
    /// the strip the tabs and the formatting bar sit on
    static func bar(_ s: ColorScheme) -> Color { Theme.palette?.bar ?? (s == .dark ? Color(white: 0.13) : Color(white: 0.955)) }
    /// the note's ground in the plain view
    static func noteGround(_ s: ColorScheme) -> Color { Theme.palette?.note ?? Color(nsColor: .textBackgroundColor) }
    /// the page view: the desk behind the page, and the page
    static func desk(_ s: ColorScheme) -> Color { if let p = Theme.palette { return p.desk }; return s == .dark ? Color(red: 0.07, green: 0.075, blue: 0.085) : Color(red: 0.91, green: 0.885, blue: 0.83) }
    static func page(_ s: ColorScheme) -> Color { if let p = Theme.palette { return p.page }; return s == .dark ? Color(red: 0.135, green: 0.14, blue: 0.155) : Color(red: 1.0, green: 0.992, blue: 0.972) }
}

/// A card: the surface colour and a hairline edge.
struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = DS.pad
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.surface(scheme), in: RoundedRectangle(cornerRadius: DS.radius))
            .overlay(RoundedRectangle(cornerRadius: DS.radius).strokeBorder(DS.edge(scheme)))
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(DS.section) }
}

/// A small capsule holding a tag.
struct TagChip: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "tag").font(.system(size: 9, weight: .semibold))
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(DS.hover(scheme), in: Capsule())
    }
}

/// A button of the formatting bar: a symbol or short text, lit while its style is on.
struct BarButton: View {
    @Environment(\.colorScheme) private var scheme
    var symbol: String?
    var text: String?
    var on = false
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
                else { Text(text ?? "").font(.system(size: 13, weight: .semibold)) }
            }
            .frame(minWidth: 26, minHeight: 24)
            .padding(.horizontal, 2)
            .background(on ? Theme.accent.opacity(scheme == .dark ? 0.35 : 0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct BarDivider: View {
    var body: some View { Divider().frame(height: 18).padding(.horizontal, 3) }
}

/// Small things (tags) set out in rows like words on a line: as many as fit, then the next row.
struct FlowRows: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (i, x, size) in row.items {
                subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
            }
        }
    }

    private struct Row { var y: CGFloat; var height: CGFloat = 0; var width: CGFloat = 0; var items: [(Int, CGFloat, CGSize)] = [] }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [], row = Row(y: 0)
        for (i, v) in subviews.enumerated() {
            var size = v.sizeThatFits(.unspecified)
            size.width = min(size.width, width)   // one too long for a row is cut short (its words end in …)
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            let x = row.items.isEmpty ? 0 : row.width + spacing
            row.items.append((i, x, size))
            row.width = x + size.width
            row.height = max(row.height, size.height)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
