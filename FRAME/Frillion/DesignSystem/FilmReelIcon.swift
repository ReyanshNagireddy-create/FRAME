import SwiftUI

/// FRILLION's tab icon: an original miniature film reel with six openings and a short film tail,
/// drawn at the tab bar's icon size and line weight. Selected, the reel fills (as SF Symbols do).
struct FilmReelIcon: View {
    var isFilled = false
    var lineWidth: CGFloat = 1.6

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            // The reel sits left of centre so the tail has room on the right.
            let radius = side * 0.43
            let center = CGPoint(x: size.width / 2 - side * 0.06, y: size.height / 2 - side * 0.02)
            let reel = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

            // Six openings around a small hub.
            var openings = Path()
            let openingRadius = radius * 0.2
            for index in 0..<6 {
                let angle = Double(index) * .pi / 3 - .pi / 2
                let point = CGPoint(x: center.x + cos(angle) * radius * 0.56, y: center.y + sin(angle) * radius * 0.56)
                openings.addEllipse(in: CGRect(x: point.x - openingRadius, y: point.y - openingRadius, width: openingRadius * 2, height: openingRadius * 2))
            }
            let hubRadius = radius * 0.12
            let hub = Path(ellipseIn: CGRect(x: center.x - hubRadius, y: center.y - hubRadius, width: hubRadius * 2, height: hubRadius * 2))

            // The film tail leaves the bottom of the reel and runs right.
            var tail = Path()
            let tailStart = CGPoint(x: center.x + radius * 0.1, y: center.y + radius)
            tail.move(to: tailStart)
            tail.addLine(to: CGPoint(x: size.width - lineWidth / 2, y: center.y + radius))

            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            if isFilled {
                var cut = reel
                cut.addPath(openings)
                cut.addPath(hub)
                context.fill(cut, with: .foreground, style: FillStyle(eoFill: true))
                context.fill(hub, with: .foreground)
            } else {
                context.stroke(reel, with: .foreground, style: style)
                context.stroke(openings, with: .foreground, style: StrokeStyle(lineWidth: lineWidth * 0.85))
                context.fill(hub, with: .foreground)
            }
            context.stroke(tail, with: .foreground, style: style)
            // Two perforation ticks on the tail.
            for step in 1...2 {
                let x = tailStart.x + (size.width - tailStart.x) * CGFloat(step) / 3 + radius * 0.15
                let tick = Path(CGRect(x: x - lineWidth * 0.5, y: center.y + radius - lineWidth * 1.9, width: lineWidth, height: lineWidth * 1.1))
                context.fill(tick, with: .foreground)
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 24) {
        FilmReelIcon().frame(width: 24, height: 22)
        FilmReelIcon(isFilled: true).frame(width: 24, height: 22)
        FilmReelIcon().frame(width: 80, height: 72)
    }
    .foregroundStyle(.white)
    .padding()
    .background(.black)
}
