import ComposableArchitecture
import SwiftUI

/// An actor, director or other filmmaker: who they are, and everything they've made.
struct PersonDetailView: View {
    let store: StoreOf<PersonDetailFeature>

    private var person: PersonSummary { store.person }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                header
                    .padding(.horizontal, FrameSpacing.screenMargin)

                if let details = store.details {
                    if !details.biography.isEmpty {
                        biography(details.biography)
                            .padding(.horizontal, FrameSpacing.screenMargin)
                    }
                    TitleRow(title: "Known for", titles: Array(details.knownFor.prefix(16)))
                    filmography(details)
                    CatalogAttribution()
                } else if let message = store.errorMessage {
                    EmptyStateView(symbol: "person.crop.circle.badge.exclamationmark", title: "Couldn't load this page", message: message) {
                        Button("Try Again") { store.send(.retryButtonTapped) }
                            .buttonStyle(.frameGlass)
                    }
                    .padding(.horizontal, FrameSpacing.screenMargin)
                } else {
                    SectionLoadingPlaceholder(height: 220)
                        .padding(.horizontal, FrameSpacing.screenMargin)
                }
            }
            .padding(.top, FrameSpacing.md)
            .padding(.bottom, FrameSpacing.xxl)
        }
        .scrollIndicators(.hidden)
        .background { CinematicBackground(intensity: .subtle) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { store.send(.task) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: FrameSpacing.md) {
            PersonAvatar(person: person, diameter: 112, prefersLarge: true)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                if let role = person.roleLabel {
                    Text(role)
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.rose)
                }
                Text(person.name)
                    .frameFont(.title1)
                    .foregroundStyle(FrameColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let lifeLine {
                    Text(lifeLine)
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    store.send(.followButtonTapped, animation: FrameMotion.snappy)
                } label: {
                    Label(store.isFollowing ? "Following" : "Follow", systemImage: store.isFollowing ? "checkmark" : "plus")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.frameGlass)
                .padding(.top, FrameSpacing.xxs)
                .accessibilityHint("Follow to hear about their upcoming work")
            }
        }
    }

    private var lifeLine: String? {
        guard let details = store.details else { return nil }
        var parts: [String] = []
        if let birthday = details.birthday {
            parts.append("Born \(birthday.formatted(.dateTime.month(.wide).day().year()))")
        }
        if let deathday = details.deathday {
            parts.append("Died \(deathday.formatted(.dateTime.month(.wide).day().year()))")
        }
        if let place = details.placeOfBirth {
            parts.append(place)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func biography(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            SectionHeader(title: "Biography")
            Text(text)
                .frameFont(.body)
                .foregroundStyle(FrameColor.textSecondary)
                .lineLimit(store.isBiographyExpanded ? nil : 5)
                .fixedSize(horizontal: false, vertical: true)
            if text.count > 320 {
                Button(store.isBiographyExpanded ? "Show less" : "Read more") {
                    store.send(.biographyToggleTapped, animation: FrameMotion.smooth)
                }
                .frameFont(.caption)
                .foregroundStyle(FrameColor.rose)
            }
        }
    }

    @ViewBuilder
    private func filmography(_ details: PersonDetails) -> some View {
        let directing = details.credits(in: .directing)
        let creating = details.credits(in: .creating)
        let writing = details.credits(in: .writing)
        let acting = details.credits(in: .acting)
        // Lead with what the person is known for.
        if details.summary.department == "Directing" {
            creditList("Directed", directing)
            creditList("Created", creating)
            creditList("Acting", acting)
        } else {
            creditList("Acting", acting)
            creditList("Directed", directing)
            creditList("Created", creating)
        }
        creditList("Writing", writing)
    }

    @ViewBuilder
    private func creditList(_ heading: String, _ credits: [PersonCredit]) -> some View {
        if !credits.isEmpty {
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                SectionHeader(title: heading, subtitle: "\(credits.count) \(credits.count == 1 ? "credit" : "credits"), newest first")
                LazyVStack(spacing: 0) {
                    ForEach(credits.prefix(60)) { credit in
                        NavigationLink(state: CatalogPath.State.title(credit.title)) {
                            CreditTitleRow(credit: credit)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .padding(.horizontal, FrameSpacing.screenMargin)
        }
    }
}

private struct CreditTitleRow: View {
    let credit: PersonCredit

    var body: some View {
        HStack(spacing: FrameSpacing.md) {
            Text(credit.title.yearText ?? "—")
                .frameFont(.caption)
                .monospacedDigit()
                .foregroundStyle(FrameColor.textTertiary)
                .frame(width: 38, alignment: .leading)
            PosterArtwork(title: credit.title, showsTypography: false)
                .frame(width: 36, height: 54)
                .clipShape(.frameRounded(FrameRadius.xs))
            VStack(alignment: .leading, spacing: 2) {
                Text(credit.title.name)
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(2)
                Text(credit.title.isSeries ? "Series · \(credit.role)" : credit.role)
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, FrameSpacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
