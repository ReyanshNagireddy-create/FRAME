import SwiftUI

/// A small rounded label.
struct TagChip: View {
    let text: String
    var systemImage: String?
    var isAccent = false

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .lineLimit(1)
        }
        .frameFont(.caption)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .foregroundStyle(isAccent ? FrameColor.rose : FrameColor.textSecondary)
        .background(
            Capsule().fill(isAccent ? FrameColor.burgundyDeep.opacity(0.65) : Color.white.opacity(0.05))
        )
        .overlay(
            Capsule().strokeBorder(isAccent ? FrameColor.crimson.opacity(0.5) : FrameColor.hairline, lineWidth: 0.75)
        )
    }
}

/// A segmented control in FRAME's language: a glass track with a warm-white pill that glides.
struct FilterPills<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(FrameMotion.snappy) { selection = option }
                } label: {
                    Text(label(option))
                        .scaledFont(size: 13, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? FrameColor.ink : FrameColor.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(FrameColor.ivory)
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(FrameColor.surfaceRaised))
        // One row whatever the text size, so it stops growing where a narrow phone is full.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A row that becomes a column at the accessibility text sizes, where words would be cut off.
struct AdaptiveRow<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: spacing)) : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

/// Wraps children onto multiple lines, left-aligned.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews: subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let proposedWidth = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if proposedWidth > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row(y: current.y + current.height + lineSpacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

#Preview {
    @Previewable @State var selection = MediaFilter.all
    VStack(spacing: 24) {
        FilterPills(options: MediaFilter.allCases, selection: $selection) { $0.label }
        FlowLayout {
            TagChip(text: "Denis Villeneuve")
            TagChip(text: "Christopher Nolan")
            TagChip(text: "Confirmed", systemImage: "checkmark.seal.fill", isAccent: true)
            TagChip(text: "Wong Kar-wai")
        }
    }
    .padding()
    .background(FrameColor.canvas)
}
