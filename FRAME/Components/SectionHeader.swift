import SwiftUI

/// A row heading: a clear title with an optional one-line note. `index` and `eyebrow` describe the
/// row for VoiceOver but aren't drawn — headings stay clean.
struct SectionHeader: View {
    var index: Int?
    var eyebrow: String?
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .frameFont(.title2)
                .foregroundStyle(FrameColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    SectionHeader(title: "Popular Movies", subtitle: "The most popular films on TMDB right now.")
        .padding()
        .background(FrameColor.canvas)
}
