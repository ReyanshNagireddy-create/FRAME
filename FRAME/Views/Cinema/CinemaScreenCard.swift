import SwiftUI

/// What the cinema's 3D screen shows when no trailer is projected: drawn once as a picture and
/// textured onto the screen itself, so it has the screen's perspective from every seat.
///
/// The two buttons are drawn at fixed places (`Target`), so tap targets laid over the projected
/// screen line up with them.
struct CinemaScreenCard: View {
    struct Content: Equatable {
        enum Kind: Equatable {
            case finding
            case unavailable(CinemaTrailerIssue)
        }

        var kind: Kind
        var film: String
        /// Whether "Watch on YouTube" goes to a verified trailer (otherwise it's a search).
        var watchVerified: Bool
    }

    /// The card's buttons, as fractions of the card.
    enum Target: CaseIterable, Identifiable {
        case primary
        case returnToMovie

        var id: Self { self }

        /// Centre and size as fractions of the card's width and height.
        var unitFrame: CGRect {
            let size = CGSize(width: 0.27, height: 0.105)
            let centerX: CGFloat = self == .primary ? 0.355 : 0.645
            return CGRect(x: centerX - size.width / 2, y: 0.775 - size.height / 2, width: size.width, height: size.height)
        }

        /// Where the button appears when the card fills `rect`.
        func frame(in rect: CGRect) -> CGRect {
            let unit = unitFrame
            return CGRect(
                x: rect.minX + unit.minX * rect.width, y: rect.minY + unit.minY * rect.height,
                width: unit.width * rect.width, height: unit.height * rect.height
            )
        }

        /// The button's name in sentence case, for controls and VoiceOver.
        func label(for issue: CinemaTrailerIssue, watchVerified: Bool) -> String {
            switch self {
            case .primary: issue.offersRetry ? "Retry" : (watchVerified ? "Watch on YouTube" : "Search on YouTube")
            case .returnToMovie: "Return to Movie"
            }
        }

        func title(for issue: CinemaTrailerIssue, watchVerified: Bool) -> String {
            switch self {
            case .primary: issue.offersRetry ? "RETRY" : (watchVerified ? "WATCH ON YOUTUBE" : "SEARCH ON YOUTUBE")
            case .returnToMovie: "RETURN TO MOVIE"
            }
        }
    }

    static let size = CGSize(width: 1600, height: 900)

    let content: Content
    var backdrop: UIImage?

    var body: some View {
        ZStack {
            background
            switch content.kind {
            case .finding:
                VStack(spacing: 26) {
                    eyebrow
                    Text("Finding trailer for \(content.film)")
                        .font(.system(size: 60, weight: .bold))
                        .tracking(-1)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(FrameColor.ivory)
                }
                .padding(.horizontal, 140)
            case let .unavailable(issue):
                unavailable(issue)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
    }

    private func unavailable(_ issue: CinemaTrailerIssue) -> some View {
        ZStack {
            VStack(spacing: 0) {
                eyebrow
                    .padding(.bottom, 40)
                Text(issue.headline)
                    .font(.system(size: 76, weight: .heavy))
                    .tracking(3)
                    .foregroundStyle(FrameColor.ivory)
                    .padding(.bottom, 26)
                Text(issue.message)
                    .font(.system(size: 34, weight: .regular))
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(FrameColor.ivory.opacity(0.72))
                    .frame(maxWidth: 1040)
                    .padding(.bottom, 18)
                Text(content.film)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(FrameColor.ivory.opacity(0.4))
                    .lineLimit(1)
            }
            .frame(width: Self.size.width)
            .position(x: Self.size.width / 2, y: Self.size.height * 0.4)

            ForEach(Target.allCases) { target in
                let frame = target.frame(in: CGRect(origin: .zero, size: Self.size))
                button(target.title(for: issue, watchVerified: content.watchVerified), primary: target == .primary)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
    }

    /// "FRAME CINEMA", framed by the brand's rose corner marks.
    private var eyebrow: some View {
        Text("FRAME CINEMA")
            .font(.system(size: 24, weight: .semibold))
            .tracking(9)
            .foregroundStyle(FrameColor.ivory.opacity(0.85))
            .padding(.horizontal, 30)
            .padding(.vertical, 16)
            .overlay(CornerMarks().stroke(FrameColor.rose, lineWidth: 3))
    }

    private func button(_ title: String, primary: Bool) -> some View {
        Text(title)
            .font(.system(size: 26, weight: .bold))
            .tracking(2.5)
            .foregroundStyle(primary ? FrameColor.ink : FrameColor.ivory)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Capsule().fill(primary ? AnyShapeStyle(FrameColor.ivory) : AnyShapeStyle(Color.white.opacity(0.08)))
            )
            .overlay(Capsule().stroke(Color.white.opacity(primary ? 0 : 0.28), lineWidth: 2))
    }

    /// A dark, projector-lit field, over the film's backdrop when there is one.
    private var background: some View {
        ZStack {
            Color(red: 0.035, green: 0.037, blue: 0.045)
            if let backdrop {
                Image(uiImage: backdrop)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipped()
                    .saturation(0.6)
                    .opacity(0.22)
            }
            // The projector's soft hot spot, falling off toward the edges.
            RadialGradient(
                colors: [Color.white.opacity(0.10), Color.white.opacity(0.03), .clear],
                center: UnitPoint(x: 0.5, y: 0.42), startRadius: 40, endRadius: 820
            )
            LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            Rectangle().strokeBorder(Color.white.opacity(0.06), lineWidth: 4)
        }
    }

    /// Renders the card as a picture for the screen.
    @MainActor
    static func render(_ content: Content, backdrop: UIImage?) -> CGImage? {
        let renderer = ImageRenderer(content: CinemaScreenCard(content: content, backdrop: backdrop))
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = 1
        return renderer.cgImage
    }
}

/// The four corner brackets of FRAME's wordmark.
private struct CornerMarks: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.32
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        return path
    }
}
