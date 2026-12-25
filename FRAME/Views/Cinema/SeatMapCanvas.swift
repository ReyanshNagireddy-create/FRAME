import SwiftUI

/// The zoomable grid. Zoom changes the cell size inside a scroll view, so panning comes free and
/// every seat stays a real, accessible button.
struct SeatMapCanvas: View {
    let map: SeatMap
    let selection: [Seat.ID]
    let onTap: (Seat.ID) -> Void

    @State private var zoom: CGFloat = 1
    @State private var width: CGFloat = 0
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGPoint = .zero
    @State private var pinchStartZoom: CGFloat?
    /// Fingers that pinch also touch seats; their lifts must not count as taps.
    @State private var ignoreTapsUntil = Date.distantPast

    private static let maxZoom: CGFloat = 2.8

    /// The cell size that fits the whole grid across the available width.
    private var fitCell: CGFloat {
        max(0, (width - 2 * SeatGrid.labelWidth) / CGFloat(map.columnCount))
    }

    var body: some View {
        // The viewport is exactly the grid at fit size; zooming in makes the grid scroll inside it.
        let viewportHeight = SeatGrid.height(for: map, cell: fitCell)
        VStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                SeatGrid(map: map, selection: selection, cell: fitCell * zoom) { id in
                    guard Date() >= ignoreTapsUntil else { return }
                    onTap(id)
                }
                .frame(minWidth: width, minHeight: viewportHeight, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGPoint.self) { $0.contentOffset } action: { _, new in offset = new }
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        ignoreTapsUntil = Date().addingTimeInterval(0.5)
                        let start = pinchStartZoom ?? zoom
                        if pinchStartZoom == nil { pinchStartZoom = zoom }
                        setZoom(start * value.magnification, keeping: value.startLocation, viewportHeight: viewportHeight)
                    }
                    .onEnded { _ in
                        pinchStartZoom = nil
                        ignoreTapsUntil = Date().addingTimeInterval(0.5)
                    }
            )
            // No double-tap-to-zoom: it would swallow two quick taps on two seats.
            .frame(maxWidth: .infinity)
            .frame(height: viewportHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }

            // Zoom controls live under the map so they never cover a seat.
            HStack(spacing: FrameSpacing.xs) {
                Text(zoom > 1 ? "Drag to move around" : "Pinch to zoom")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FrameColor.textTertiary)
                    .accessibilityHidden(true)
                Spacer()
                zoomButton("minus", label: "Zoom out", enabled: zoom > 1) {
                    setZoom(zoom - 0.6, keeping: CGPoint(x: width / 2, y: viewportHeight / 2), viewportHeight: viewportHeight)
                }
                zoomButton("plus", label: "Zoom in", enabled: zoom < Self.maxZoom) {
                    setZoom(zoom + 0.6, keeping: CGPoint(x: width / 2, y: viewportHeight / 2), viewportHeight: viewportHeight)
                }
            }
            .padding(.horizontal, FrameSpacing.sm)
            .frame(height: 44)
            .overlay(alignment: .top) {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous)
                .fill(Color.black.opacity(0.25))
        )
        .clipShape(.rect(cornerRadius: FrameRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous)
                .strokeBorder(FrameColor.hairline, lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Seat map")
    }

    private func zoomButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(FrameMotion.smooth) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 40, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? FrameColor.textPrimary : FrameColor.textTertiary)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    /// Zooms while keeping `focus` (a point in the viewport) over the same spot on the map.
    private func setZoom(_ proposed: CGFloat, keeping focus: CGPoint, viewportHeight: CGFloat) {
        let newZoom = min(max(proposed, 1), Self.maxZoom)
        guard newZoom != zoom, fitCell > 0 else { return }
        let ratio = newZoom / zoom
        zoom = newZoom
        let contentWidth = 2 * SeatGrid.labelWidth + CGFloat(map.columnCount) * fitCell * newZoom
        let contentHeight = SeatGrid.height(for: map, cell: fitCell * newZoom)
        let x = (offset.x + focus.x) * ratio - focus.x
        let y = (offset.y + focus.y) * ratio - focus.y
        let clamped = CGPoint(
            x: min(max(0, x), max(0, contentWidth - width)),
            y: min(max(0, y), max(0, contentHeight - viewportHeight))
        )
        position.scrollTo(point: clamped)
    }
}

private struct SeatGrid: View {
    let map: SeatMap
    let selection: [Seat.ID]
    let cell: CGFloat
    let onTap: (Seat.ID) -> Void

    static let labelWidth: CGFloat = 18
    private var screenHeight: CGFloat { max(44, cell * 2.6) }
    private var rowHeight: CGFloat { cell * 1.2 }
    private var width: CGFloat { 2 * Self.labelWidth + CGFloat(map.columnCount) * cell }
    private var height: CGFloat { Self.height(for: map, cell: cell) }

    static func height(for map: SeatMap, cell: CGFloat) -> CGFloat {
        max(44, cell * 2.6) + CGFloat(map.rows.count) * cell * 1.2 + cell
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenArc()
                .frame(width: CGFloat(map.columnCount) * cell * 0.86, height: screenHeight * 0.5)
                .position(x: width / 2, y: screenHeight * 0.36)
                .accessibilityElement()
                .accessibilityLabel("Screen")

            ForEach(map.rows) { row in
                let y = screenHeight + (CGFloat(row.index) + 0.5) * rowHeight
                rowLabel(row.label).position(x: Self.labelWidth / 2, y: y)
                rowLabel(row.label).position(x: width - Self.labelWidth / 2, y: y)
                ForEach(row.seats) { seat in
                    SeatButton(
                        seat: seat,
                        isSelected: selection.contains(seat.id),
                        size: cell * 0.84,
                        cell: CGSize(width: cell, height: rowHeight)
                    ) { onTap(seat.id) }
                    .position(x: Self.labelWidth + (CGFloat(seat.column) + 0.5) * cell, y: y)
                }
            }
        }
        .frame(width: width, height: height)
    }

    private func rowLabel(_ label: String) -> some View {
        Text(label)
            .font(.system(size: max(9, min(cell * 0.55, 13)), weight: .semibold).monospacedDigit())
            .foregroundStyle(FrameColor.textTertiary)
            .accessibilityHidden(true)
    }
}

/// The screen, drawn as a softly glowing arc.
private struct ScreenArc: View {
    var body: some View {
        ZStack(alignment: .top) {
            ArcShape()
                .stroke(FrameColor.textPrimary.opacity(0.85), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .shadow(color: FrameColor.textPrimary.opacity(0.55), radius: 8)
            ArcShape()
                .fill(LinearGradient(colors: [FrameColor.textPrimary.opacity(0.12), .clear], startPoint: .top, endPoint: .bottom))
                .offset(y: 3)
            Text("SCREEN")
                .font(.system(size: 9, weight: .semibold))
                .tracking(3)
                .foregroundStyle(FrameColor.textTertiary)
                .offset(y: 14)
        }
    }

    private struct ArcShape: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY * 0.55))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY * 0.55), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.15))
            return path
        }
    }
}

private struct SeatButton: View {
    let seat: Seat
    let isSelected: Bool
    let size: CGFloat
    /// The seat's grid cell: the whole cell is tappable, and cells never overlap.
    let cell: CGSize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SeatGlyph(kind: seat.kind, isSelected: isSelected, size: size)
                .frame(width: cell.width, height: cell.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Double-tap to sit here")
    }

    private var accessibilityLabel: String {
        seat.kind == .standard ? seat.displayName : "\(seat.displayName), \(seat.kind.label)"
    }
}

/// One seat, drawn as a seat back with rounded shoulders.
struct SeatGlyph: View {
    let kind: Seat.Kind
    let isSelected: Bool
    let size: CGFloat

    static let premiumTint = Color(hex: 0xE9C48F)
    static let accessibleTint = Color(hex: 0x7FB2E5)

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: size * 0.36, bottomLeadingRadius: size * 0.14,
            bottomTrailingRadius: size * 0.14, topTrailingRadius: size * 0.36,
            style: .continuous
        )
        ZStack {
            shape.fill(isSelected ? FrameColor.rose : tint.opacity(kind == .standard ? 0.82 : 0.9))
            shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(symbolColor)
            }
        }
        .frame(width: size, height: size)
    }

    private var tint: Color {
        switch kind {
        case .standard: FrameColor.textPrimary
        case .premium: Self.premiumTint
        case .wheelchair, .companion: Self.accessibleTint
        }
    }

    private var symbol: String? {
        if isSelected { return "checkmark" }
        switch kind {
        case .wheelchair: return "figure.roll"
        case .companion: return "person.fill"
        case .standard, .premium: return nil
        }
    }

    private var symbolColor: Color {
        isSelected ? .white : FrameColor.canvas.opacity(0.85)
    }
}
