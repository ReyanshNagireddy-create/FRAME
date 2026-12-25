import SwiftUI
import UniformTypeIdentifiers

/// The picture people share: score, reel number and seven developed frames. No films, no names.
struct FrillionShareCard: View {
    enum Shape: String, CaseIterable, Identifiable {
        case portrait = "Portrait", square = "Square"
        var id: String { rawValue }
        /// In points; exported at three pixels per point.
        var size: CGSize { self == .portrait ? CGSize(width: 360, height: 450) : CGSize(width: 360, height: 360) }
    }

    var reel: DailyReel
    var shape: Shape
    /// The wound reel, rendered from the 3D stage.
    var artwork: CGImage?

    var body: some View {
        let isSquare = shape == .square
        ZStack {
            FrillionTheme.obsidian
            if let artwork {
                Image(decorative: artwork, scale: 3).resizable().scaledToFill()
            }
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("FRILLION").font(.custom(FrillionTypography.postScriptName, fixedSize: 21)).tracking(4).foregroundStyle(FrillionTheme.champagne)
                    Text("DAILY").font(.custom(FrillionTypography.postScriptName, fixedSize: 11)).tracking(4).foregroundStyle(FrillionTheme.agedBrass)
                    Spacer()
                    Text(String(format: "REEL %03d", reel.number)).font(.custom(FrillionTypography.postScriptName, fixedSize: 11)).tracking(2).foregroundStyle(FrillionTheme.mutedText)
                }
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(reel.score)").font(.custom(FrillionTypography.postScriptName, fixedSize: isSquare ? 50 : 60)).tracking(2).foregroundStyle(FrillionTheme.ivory)
                    Text("/ 700").font(.custom(FrillionTypography.postScriptName, fixedSize: 19)).foregroundStyle(FrillionTheme.mutedText)
                    Spacer()
                }
                FrameIndicators(tiers: reel.rounds.map { $0.isResolved ? $0.tier : nil }, scale: 2.42)
                    .padding(.top, isSquare ? 10 : 14)
            }
            .padding(24)
        }
        .frame(width: shape.size.width, height: shape.size.height)
        .clipped()
    }

    @MainActor
    static func render(_ reel: DailyReel, shape: Shape, renderer: StageRenderer?) -> UIImage? {
        var director = StageDirector()
        director.sections = reel.rounds.map(\.tier)
        director.set(mode: .report, at: 0, animated: false)
        let size = shape.size, side = shape == .portrait ? 212.0 : 150.0
        director.layout.size = size
        director.layout.report = CGRect(x: (size.width - side) / 2 + (shape == .square ? 72 : 8), y: shape == .portrait ? 92 : 88, width: side, height: side)
        var frame = director.frame(at: 40, size: size)
        frame.grain = 0.04
        let image = ImageRenderer(content: FrillionShareCard(reel: reel, shape: shape, artwork: renderer?.image(frame, pixelScale: 3)))
        image.scale = 3
        image.isOpaque = true
        return image.uiImage
    }
}

/// Choose a shape, then share. The system sheet opens only from the buttons here.
struct FrillionShareSheet: View {
    var reel: DailyReel

    @Environment(\.dismiss) private var dismiss
    @State private var shape = FrillionShareCard.Shape.portrait
    @State private var images: [FrillionShareCard.Shape: UIImage] = [:]
    @State private var model = StageModel()

    var body: some View {
        FrillionSheet(title: "Share your reel", dismiss: { dismiss() }) {
            Picker("Shape", selection: $shape) {
                ForEach(FrillionShareCard.Shape.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Group {
                if let image = images[shape] {
                    Image(uiImage: image).resizable().scaledToFit()
                        .accessibilityLabel("Share card: \(reel.score) of 700, reel \(reel.number)")
                } else {
                    Color.black.opacity(0.3).aspectRatio(shape.size.width / shape.size.height, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: 400)
            if let image = images[shape] {
                let picture = Image(uiImage: image)
                ShareLink(item: picture, preview: SharePreview("FRILLION DAILY", image: picture)) { Text("Share picture") }
                    .buttonStyle(FrillionPrimaryButtonStyle())
            }
            ShareLink(item: ShareText.make(reel)) {
                Text("Share as text").frillionFont(.hint).foregroundStyle(FrillionTheme.champagne).frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text("Shows your score and seven frames. No film names.").frillionFont(.secondary).foregroundStyle(FrillionTheme.mutedText).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
        .task {
            await model.load()
            for shape in FrillionShareCard.Shape.allCases { images[shape] = FrillionShareCard.render(reel, shape: shape, renderer: model.renderer) }
        }
    }
}
