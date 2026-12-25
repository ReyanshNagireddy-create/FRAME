import SwiftUI

/// Paints an abstract, cinematic one-sheet for a title from its palette and motif.
struct GeneratedArtwork: View {
    let artwork: Artwork
    let seed: String
    var isWide = false

    var body: some View {
        Canvas { context, size in
            var renderer = ArtworkRenderer(
                palette: artwork.palette,
                rng: SeededRandom(string: seed),
                isWide: isWide
            )
            renderer.draw(artwork.motif, in: &context, size: size)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Renderer

private struct ArtworkRenderer {
    let palette: ArtworkPalette
    var rng: SeededRandom
    let isWide: Bool

    private var shadow: Color { Color(hex: palette.shadow) }
    private var base: Color { Color(hex: palette.base) }
    private var light: Color { Color(hex: palette.light) }
    private var accent: Color { Color(hex: palette.accent) }

    mutating func draw(_ motif: ArtworkMotif, in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(rect), with: .color(shadow))

        switch motif {
        case .horizon: drawHorizon(in: &context, rect: rect)
        case .eclipse: drawEclipse(in: &context, rect: rect)
        case .beam: drawBeam(in: &context, rect: rect)
        case .curtain: drawCurtain(in: &context, rect: rect)
        case .blinds: drawBlinds(in: &context, rect: rect)
        case .bloom: drawBloom(in: &context, rect: rect)
        case .haze: drawHaze(in: &context, rect: rect)
        case .split: drawSplit(in: &context, rect: rect)
        case .monolith: drawMonolith(in: &context, rect: rect)
        }

        drawVignette(in: &context, rect: rect)
    }

    // MARK: Motifs

    private mutating func drawHorizon(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let horizon = h * (isWide ? 0.64 : 0.6)

        // Sky.
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: horizon + h * 0.05)),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: shadow, location: 0),
                    .init(color: base, location: 0.5),
                    .init(color: light.opacity(0.9), location: 0.96),
                ]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: horizon)
            )
        )

        // Sun and halo.
        let radius = min(w, h) * (isWide ? 0.15 : 0.19)
        let sun = CGPoint(x: w * rng.unit(0.32...0.68), y: horizon - radius * 0.3)
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [light.opacity(0.55), light.opacity(0)]),
                center: sun, startRadius: radius * 0.6, endRadius: radius * 3.6
            )
        )
        context.fill(
            Path(ellipseIn: CGRect(x: sun.x - radius, y: sun.y - radius, width: radius * 2, height: radius * 2)),
            with: .radialGradient(
                Gradient(colors: [accent, light]),
                center: sun, startRadius: 0, endRadius: radius
            )
        )

        // Far ridge.
        var far = Path()
        far.move(to: CGPoint(x: 0, y: horizon - h * 0.015))
        far.addQuadCurve(to: CGPoint(x: w * 0.6, y: horizon - h * 0.03), control: CGPoint(x: w * 0.3, y: horizon - h * 0.07))
        far.addQuadCurve(to: CGPoint(x: w, y: horizon), control: CGPoint(x: w * 0.82, y: horizon - h * 0.01))
        far.addLine(to: CGPoint(x: w, y: h))
        far.addLine(to: CGPoint(x: 0, y: h))
        far.closeSubpath()
        context.fill(far, with: .color(base.opacity(0.85)))

        // Near ridge.
        let lift = rng.unit(0...0.03)
        var near = Path()
        near.move(to: CGPoint(x: 0, y: horizon + h * (0.06 + lift)))
        near.addQuadCurve(to: CGPoint(x: w * 0.5, y: horizon + h * 0.03), control: CGPoint(x: w * 0.22, y: horizon + h * 0.01))
        near.addQuadCurve(to: CGPoint(x: w, y: horizon + h * 0.1), control: CGPoint(x: w * 0.78, y: horizon + h * 0.04))
        near.addLine(to: CGPoint(x: w, y: h))
        near.addLine(to: CGPoint(x: 0, y: h))
        near.closeSubpath()
        context.fill(
            near,
            with: .linearGradient(
                Gradient(colors: [base.opacity(0.9), shadow]),
                startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)
            )
        )

        // Rim light along the near ridge.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.2))
            layer.stroke(near, with: .color(light.opacity(0.35)), lineWidth: 1)
        }
    }

    private mutating func drawEclipse(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let center = CGPoint(x: w * 0.5, y: h * (isWide ? 0.5 : 0.42))
        let radius = min(w, h) * (isWide ? 0.24 : 0.26)

        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [base, shadow]),
                center: center, startRadius: 0, endRadius: max(w, h) * 0.8
            )
        )
        // Corona.
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: light.opacity(0.95), location: 0),
                    .init(color: light.opacity(0.35), location: 0.18),
                    .init(color: light.opacity(0), location: 1),
                ]),
                center: center, startRadius: radius * 0.95, endRadius: radius * 2.6
            )
        )
        // Accretion band.
        let tilt = rng.unit(-0.06...0.06)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: radius * 0.05))
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .radians(tilt))
            let band = CGRect(x: -radius * 2.3, y: -radius * 0.09, width: radius * 4.6, height: radius * 0.18)
            layer.fill(
                Path(ellipseIn: band),
                with: .linearGradient(
                    Gradient(colors: [light.opacity(0), accent.opacity(0.9), light.opacity(0)]),
                    startPoint: CGPoint(x: band.minX, y: 0), endPoint: CGPoint(x: band.maxX, y: 0)
                )
            )
        }
        // Disc.
        let disc = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: disc), with: .color(shadow))
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.5))
            layer.stroke(Path(ellipseIn: disc), with: .color(accent.opacity(0.9)), lineWidth: max(1, radius * 0.035))
        }
    }

    private mutating func drawBeam(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [shadow, base.opacity(0.55), shadow]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)
            )
        )

        let cx = w * rng.unit(0.42...0.58)
        let floor = h * 0.86
        func cone(top: CGFloat, bottom: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: cx - top, y: -h * 0.02))
            path.addLine(to: CGPoint(x: cx + top, y: -h * 0.02))
            path.addLine(to: CGPoint(x: cx + bottom, y: floor))
            path.addLine(to: CGPoint(x: cx - bottom, y: floor))
            path.closeSubpath()
            return path
        }

        context.drawLayer { layer in
            layer.addFilter(.blur(radius: w * 0.045))
            layer.fill(
                cone(top: w * 0.06, bottom: w * 0.36),
                with: .linearGradient(
                    Gradient(colors: [light.opacity(0.7), light.opacity(0.1)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: floor)
                )
            )
        }
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: w * 0.015))
            layer.fill(
                cone(top: w * 0.015, bottom: w * 0.12),
                with: .linearGradient(
                    Gradient(colors: [accent.opacity(0.8), light.opacity(0.05)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: floor)
                )
            )
        }
        // Pool of light on the floor.
        let pool = CGRect(x: cx - w * 0.42, y: floor - h * 0.035, width: w * 0.84, height: h * 0.07)
        context.fill(
            Path(ellipseIn: pool),
            with: .radialGradient(
                Gradient(colors: [light.opacity(0.55), light.opacity(0)]),
                center: CGPoint(x: pool.midX, y: pool.midY), startRadius: 0, endRadius: pool.width / 2
            )
        )
        // Dust motes.
        for _ in 0..<14 {
            let y = rng.unit(0.08...0.8) * h
            let spread = (w * 0.06) + (y / floor) * w * 0.26
            let x = cx + rng.unit(-1...1) * spread
            let r = rng.unit(0.4...1.1)
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(accent.opacity(Double(rng.unit(0.25...0.7))))
            )
        }
    }

    private mutating func drawCurtain(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let doorWidth = w * (isWide ? 0.18 : 0.26)
        let door = CGRect(x: (w - doorWidth) / 2 + w * rng.unit(-0.04...0.04), y: h * 0.2, width: doorWidth, height: h * 0.72)

        // Lit room beyond the doorway.
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [light.opacity(0.4), shadow.opacity(0)]),
                center: CGPoint(x: door.midX, y: door.midY), startRadius: 0, endRadius: max(w, h) * 0.6
            )
        )
        context.fill(
            Path(door),
            with: .linearGradient(
                Gradient(colors: [light.opacity(0.95), light.opacity(0.55), accent.opacity(0.4)]),
                startPoint: CGPoint(x: 0, y: door.minY), endPoint: CGPoint(x: 0, y: door.maxY)
            )
        )

        // Drapery on both sides with fabric folds.
        let panels = [
            CGRect(x: 0, y: 0, width: door.minX + w * 0.01, height: h),
            CGRect(x: door.maxX - w * 0.01, y: 0, width: w - door.maxX + w * 0.01, height: h),
        ]
        for panel in panels {
            context.fill(Path(panel), with: .color(base))
            let folds = isWide ? 7 : 5
            let foldWidth = panel.width / CGFloat(folds)
            for index in 0..<folds {
                let fold = CGRect(x: panel.minX + CGFloat(index) * foldWidth, y: 0, width: foldWidth, height: h)
                context.fill(
                    Path(fold),
                    with: .linearGradient(
                        Gradient(colors: [shadow.opacity(0.65), light.opacity(0.12), shadow.opacity(0.45)]),
                        startPoint: CGPoint(x: fold.minX, y: 0), endPoint: CGPoint(x: fold.maxX, y: 0)
                    )
                )
            }
        }
        // Inner edge glow where light spills onto the drapery.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: w * 0.02))
            layer.fill(Path(door.insetBy(dx: -w * 0.012, dy: 0)), with: .color(light.opacity(0.35)))
        }
        // Valance.
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: h * 0.07)),
            with: .linearGradient(
                Gradient(colors: [shadow, shadow.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.07)
            )
        )
    }

    private mutating func drawBlinds(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [base, shadow]),
                startPoint: CGPoint(x: w, y: 0), endPoint: CGPoint(x: 0, y: h)
            )
        )

        let slats = isWide ? 8 : 11
        let top = h * 0.1, bottom = h * (isWide ? 0.92 : 0.8)
        let pitch = (bottom - top) / CGFloat(slats)
        let skew = w * 0.22
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.4))
            for index in 0..<slats {
                let y = top + CGFloat(index) * pitch
                let thickness = pitch * 0.46
                var slat = Path()
                slat.move(to: CGPoint(x: w * 0.06, y: y + skew * 0.35))
                slat.addLine(to: CGPoint(x: w * 1.05, y: y))
                slat.addLine(to: CGPoint(x: w * 1.05, y: y + thickness))
                slat.addLine(to: CGPoint(x: w * 0.06, y: y + thickness + skew * 0.35))
                slat.closeSubpath()
                let falloff = 1 - Double(index) / Double(slats) * 0.55
                layer.fill(
                    slat,
                    with: .linearGradient(
                        Gradient(colors: [light.opacity(0), light.opacity(0.75 * falloff), accent.opacity(0.35 * falloff)]),
                        startPoint: CGPoint(x: w * 0.06, y: 0), endPoint: CGPoint(x: w, y: 0)
                    )
                )
            }
        }

        // A figure in silhouette, catching the slats.
        let onLeft = rng.unit(0...1) < 0.5
        let fx = w * (onLeft ? 0.3 : 0.7)
        let headR = min(w, h) * (isWide ? 0.085 : 0.1)
        let headY = h * (isWide ? 0.5 : 0.56)
        var figure = Path(ellipseIn: CGRect(x: fx - headR, y: headY - headR, width: headR * 2, height: headR * 2.2))
        figure.addRoundedRect(
            in: CGRect(x: fx - headR * 2.6, y: headY + headR * 1.55, width: headR * 5.2, height: h),
            cornerSize: CGSize(width: headR * 1.8, height: headR * 1.8),
            style: .continuous
        )
        context.fill(figure, with: .color(shadow.opacity(0.92)))
    }

    private mutating func drawBloom(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let center = CGPoint(x: w * rng.unit(0.44...0.56), y: h * (isWide ? 0.55 : 0.58))
        let radius = max(w, h) * 0.6

        // Rays.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 3))
            let count = 30
            let offset = Double(rng.unit(0...1)) * .pi
            for index in 0..<count {
                let angle = offset + Double(index) / Double(count) * 2 * .pi
                let spread = 0.018 + Double(index % 3) * 0.006
                var ray = Path()
                ray.move(to: center)
                ray.addLine(to: CGPoint(x: center.x + cos(angle - spread) * radius * 1.4, y: center.y + sin(angle - spread) * radius * 1.4))
                ray.addLine(to: CGPoint(x: center.x + cos(angle + spread) * radius * 1.4, y: center.y + sin(angle + spread) * radius * 1.4))
                ray.closeSubpath()
                layer.fill(ray, with: .color(light.opacity(index.isMultiple(of: 2) ? 0.1 : 0.05)))
            }
        }
        // Core.
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: accent, location: 0),
                    .init(color: light.opacity(0.95), location: 0.1),
                    .init(color: base.opacity(0.7), location: 0.38),
                    .init(color: base.opacity(0), location: 1),
                ]),
                center: center, startRadius: 0, endRadius: radius
            )
        )
        // Embers.
        for _ in 0..<18 {
            let angle = Double(rng.unit(0...1)) * 2 * .pi
            let distance = rng.unit(0.15...0.7) * radius
            let point = CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance * 0.8)
            let r = rng.unit(0.5...1.4)
            context.fill(
                Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                with: .color(accent.opacity(Double(rng.unit(0.3...0.8))))
            )
        }
        // Ground.
        context.fill(
            Path(CGRect(x: 0, y: h * 0.78, width: w, height: h * 0.22)),
            with: .linearGradient(
                Gradient(colors: [shadow.opacity(0), shadow]),
                startPoint: CGPoint(x: 0, y: h * 0.78), endPoint: CGPoint(x: 0, y: h)
            )
        )
    }

    private mutating func drawHaze(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: shadow, location: 0),
                    .init(color: base, location: 0.45),
                    .init(color: light.opacity(0.85), location: 0.78),
                    .init(color: base, location: 1),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)
            )
        )
        // Diffused sun.
        let sun = CGPoint(x: w * rng.unit(0.3...0.7), y: h * 0.34)
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [accent.opacity(0.55), light.opacity(0.2), light.opacity(0)]),
                center: sun, startRadius: 0, endRadius: min(w, h) * 0.42
            )
        )
        // Skyline, far then near.
        for (layerIndex, tone) in [(0, base.opacity(0.6)), (1, shadow.opacity(0.95))] {
            let baseline = h * (layerIndex == 0 ? 0.74 : 0.86)
            var x: CGFloat = -w * 0.02
            var skyline = Path()
            while x < w {
                let width = w * rng.unit(0.05...0.13)
                let height = h * rng.unit(layerIndex == 0 ? 0.08...0.28 : 0.1...0.38)
                skyline.addRect(CGRect(x: x, y: baseline - height, width: width - w * 0.008, height: h - baseline + height))
                x += width
            }
            context.fill(skyline, with: .color(tone))
        }
        // Fog bands.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: h * 0.02))
            for (y, alpha) in [(0.6, 0.22), (0.72, 0.28), (0.86, 0.18)] as [(CGFloat, Double)] {
                let band = CGRect(x: -w * 0.1, y: h * y, width: w * 1.2, height: h * 0.07)
                layer.fill(Path(band), with: .color(light.opacity(alpha)))
            }
        }
    }

    private mutating func drawSplit(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        let start = CGPoint(x: w * rng.unit(0.1...0.3), y: h)
        let end = CGPoint(x: w * rng.unit(0.7...0.9), y: 0)

        var upper = Path()
        upper.move(to: .zero)
        upper.addLine(to: end)
        upper.addLine(to: start)
        upper.addLine(to: CGPoint(x: 0, y: h))
        upper.closeSubpath()

        var lower = Path()
        lower.move(to: end)
        lower.addLine(to: CGPoint(x: w, y: 0))
        lower.addLine(to: CGPoint(x: w, y: h))
        lower.addLine(to: start)
        lower.closeSubpath()

        context.fill(
            upper,
            with: .linearGradient(
                Gradient(colors: [light.opacity(0.75), base]),
                startPoint: .zero, endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )
        context.fill(
            lower,
            with: .linearGradient(
                Gradient(colors: [base.opacity(0.9), shadow]),
                startPoint: CGPoint(x: w, y: 0), endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // Lens circle straddling the seam, with inverted tones inside.
        let t = rng.unit(0.38...0.55)
        let lensCenter = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
        let lensRadius = min(w, h) * (isWide ? 0.17 : 0.2)
        let lens = Path(ellipseIn: CGRect(x: lensCenter.x - lensRadius, y: lensCenter.y - lensRadius, width: lensRadius * 2, height: lensRadius * 2))
        context.drawLayer { layer in
            layer.clip(to: lens)
            layer.fill(upper, with: .color(shadow.opacity(0.9)))
            layer.fill(lower, with: .color(light.opacity(0.7)))
        }
        context.stroke(lens, with: .color(accent.opacity(0.7)), lineWidth: 0.8)

        // Seam glow.
        var seam = Path()
        seam.move(to: start)
        seam.addLine(to: end)
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 5))
            layer.stroke(seam, with: .color(accent.opacity(0.6)), lineWidth: 5)
        }
        context.stroke(seam, with: .color(accent), lineWidth: 1)
    }

    private mutating func drawMonolith(in context: inout GraphicsContext, rect: CGRect) {
        let w = rect.width, h = rect.height
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: base, location: 0),
                    .init(color: light.opacity(0.9), location: 0.5),
                    .init(color: base, location: 0.82),
                    .init(color: shadow, location: 1),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)
            )
        )

        let cx = w * rng.unit(0.45...0.55)
        let formWidth = w * (isWide ? 0.13 : 0.24)
        let formHeight = h * (isWide ? 0.62 : 0.56)
        let form = CGRect(x: cx - formWidth / 2, y: h * 0.16, width: formWidth, height: formHeight)
        let isLens = rng.unit(0...1) < 0.5
        let shape = isLens
            ? Path(ellipseIn: form)
            : Path(roundedRect: form, cornerSize: CGSize(width: formWidth * 0.08, height: formWidth * 0.08), style: .continuous)

        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 0.8))
            layer.fill(
                shape,
                with: .linearGradient(
                    Gradient(colors: [shadow.opacity(0.95), shadow.opacity(0.7)]),
                    startPoint: CGPoint(x: 0, y: form.minY), endPoint: CGPoint(x: 0, y: form.maxY)
                )
            )
        }
        // Accent sliver of light along one edge.
        context.drawLayer { layer in
            layer.clip(to: shape)
            layer.addFilter(.blur(radius: 2))
            layer.fill(
                Path(CGRect(x: form.maxX - formWidth * 0.1, y: form.minY, width: formWidth * 0.1, height: form.height)),
                with: .color(accent.opacity(0.45))
            )
        }
        // Low fog swallowing the base of the form.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: h * 0.03))
            layer.fill(
                Path(CGRect(x: -w * 0.1, y: form.maxY - h * 0.12, width: w * 1.2, height: h * 0.16)),
                with: .color(light.opacity(0.55))
            )
        }
    }

    // MARK: Finishing

    private func drawVignette(in context: inout GraphicsContext, rect: CGRect) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let diagonal = hypot(rect.width, rect.height) / 2
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [Color.black.opacity(0), Color.black.opacity(0.55)]),
                center: center, startRadius: diagonal * 0.55, endRadius: diagonal * 1.05
            )
        )
    }
}

#if DEBUG
#Preview("Motifs") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 12) {
            ForEach(PlaceholderCatalog.all) { title in
                GeneratedArtwork(artwork: title.artwork, seed: title.id.value)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 8))
            }
        }
        .padding()
    }
    .background(FrameColor.canvas)
}
#endif
