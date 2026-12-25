import ComposableArchitecture
import SwiftUI

struct SearchView: View {
    @Bindable var store: StoreOf<SearchFeature>

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            SearchRootView(store: store)
                .toolbar(.hidden, for: .navigationBar)
        } destination: { pathStore in
            CatalogDestination(store: pathStore)
        }
    }
}

private struct SearchRootView: View {
    @Bindable var store: StoreOf<SearchFeature>
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        ZStack {
            CinematicBackground(intensity: .subtle)
            ScrollView {
                VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                    ScreenHeader(title: "Search")
                    VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                        searchField
                        FilterPills(options: SearchScope.allCases, selection: $store.searchScope) { $0.label }
                    }

                    if store.hasQuery {
                        results
                    } else {
                        suggestions
                    }
                }
                .padding(.horizontal, FrameSpacing.screenMargin)
                .padding(.top, FrameSpacing.md)
                .padding(.bottom, FrameLayout.tabBarClearance)
                .animation(FrameMotion.fade, value: store.hasQuery)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .frameTopEdgeFade()
        .task { store.send(.task) }
    }

    // MARK: Field

    private var searchField: some View {
        HStack(spacing: FrameSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isFieldFocused ? FrameColor.textPrimary : FrameColor.textTertiary)
            TextField(
                "",
                text: $store.query,
                prompt: Text("Movies, TV shows, actors, directors").foregroundStyle(FrameColor.textTertiary)
            )
            .frameFont(.body)
            .foregroundStyle(FrameColor.textPrimary)
            .tint(FrameColor.rose)
            .focused($isFieldFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit { store.send(.submitted) }

            if store.isSearching {
                ProgressView()
                    .controlSize(.small)
                    .tint(FrameColor.textSecondary)
                    .accessibilityLabel("Searching")
            } else if store.hasQuery {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(FrameColor.textTertiary)
                        .tapMargin(12)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, FrameSpacing.md)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous).fill(FrameColor.surfaceRaised))
        .overlay {
            RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                .strokeBorder(FrameColor.ivory.opacity(isFieldFocused ? 0.35 : 0.06), lineWidth: 1)
        }
        // The whole box starts typing, not only the line of text in it.
        .contentShape(Rectangle())
        .onTapGesture { isFieldFocused = true }
        .animation(FrameMotion.snappy, value: isFieldFocused)
    }

    // MARK: Empty query

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xl) {
            if !store.recentSearches.isEmpty {
                VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                    HStack {
                        SectionHeader(title: "Recent Searches")
                        Spacer()
                        Button { store.send(.clearRecentsButtonTapped) } label: { Text("Clear").tapMargin(14) }
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .accessibilityLabel("Clear recent searches")
                    }
                    ForEach(store.recentSearches, id: \.self) { query in
                        Button {
                            store.send(.suggestionTapped(query))
                        } label: {
                            HStack(spacing: FrameSpacing.sm) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .foregroundStyle(FrameColor.textTertiary)
                                Text(query)
                                    .foregroundStyle(FrameColor.textPrimary)
                                Spacer()
                                Image(systemName: "arrow.up.left")
                                    .foregroundStyle(FrameColor.textTertiary)
                            }
                            .frameFont(.body)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !store.trending.isEmpty {
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    SectionHeader(title: "Trending Today")
                    ForEach(Array(store.trending.enumerated()), id: \.element.id) { offset, title in
                        Button {
                            store.send(.trendingTapped(title))
                        } label: {
                            TrendingSearchRow(rank: offset + 1, title: title)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }

            if !store.popularMovies.isEmpty {
                posterRow("Popular Movies", store.popularMovies)
            }
            if !store.popularSeries.isEmpty {
                posterRow("Popular TV Shows", store.popularSeries)
            }

            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                SectionHeader(title: "Browse Categories")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(GenreTile.featured, id: \.genre) { tile in
                        Button {
                            store.send(.genreTapped(tile.genre))
                        } label: {
                            GenreTileView(tile: tile)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }

            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                SectionHeader(title: "Try Searching For")
                FlowLayout(spacing: FrameSpacing.xs - 2) {
                    ForEach(GenreTile.exampleQueries, id: \.self) { query in
                        Button {
                            store.send(.suggestionTapped(query))
                        } label: {
                            TagChip(text: query)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
        }
        .transition(.opacity)
    }

    private func posterRow(_ heading: String, _ titles: [Title]) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            SectionHeader(title: heading)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(titles) { title in
                        Button {
                            store.send(.trendingTapped(title))
                        } label: {
                            MoviePosterCard(title: title, width: 108)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.bottom, FrameSpacing.xxs)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
            .padding(.horizontal, -FrameSpacing.screenMargin)
        }
    }

    // MARK: Results

    @ViewBuilder
    private var results: some View {
        if store.hits.isEmpty, let message = store.errorMessage {
            EmptyStateView(symbol: store.isOffline ? "wifi.exclamationmark" : "exclamationmark.magnifyingglass", title: "Search is unavailable", message: message) {
                Button("Try Again") { store.send(.retryButtonTapped) }
                    .buttonStyle(.frameGlass)
            }
            .padding(.top, FrameSpacing.xl)
        } else if store.hits.isEmpty, !store.isSearching, store.resultsQuery != nil {
            EmptyStateView(
                symbol: "film",
                title: "No results",
                message: "No \(scopeNoun) match \u{201C}\(store.query.trimmingCharacters(in: .whitespaces))\u{201D}. Check the spelling, or try a director, an actor or the original title."
            )
            .padding(.top, FrameSpacing.xl)
            .transition(.opacity)
        } else if store.hits.isEmpty {
            // First search for this query is in flight.
            VStack(spacing: FrameSpacing.sm) {
                ForEach(0..<5, id: \.self) { _ in
                    SearchRowPlaceholder()
                }
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let label = countLabel {
                    Text(label)
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                        .padding(.bottom, FrameSpacing.sm)
                }
                if store.searchScope == .all, !peopleHits.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: FrameSpacing.md) {
                            ForEach(peopleHits) { hit in
                                if case let .person(person) = hit {
                                    Button {
                                        store.send(.hitTapped(hit))
                                    } label: {
                                        PersonResultBubble(person: person)
                                    }
                                    .buttonStyle(.pressable)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .contentMargins(.horizontal, FrameSpacing.screenMargin, for: .scrollContent)
                    .padding(.horizontal, -FrameSpacing.screenMargin)
                    .padding(.bottom, FrameSpacing.md)
                }
                ForEach(listedHits) { hit in
                    Button {
                        store.send(.hitTapped(hit))
                    } label: {
                        SearchHitRow(hit: hit)
                    }
                    .buttonStyle(.pressable)
                    .onAppear { store.send(.hitAppeared(hit.id)) }
                }
                if store.isLoadingMore {
                    ProgressView()
                        .tint(FrameColor.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, FrameSpacing.md)
                }
                if store.page >= store.totalPages {
                    CatalogAttribution()
                        .padding(.top, FrameSpacing.lg)
                }
            }
            .opacity(store.isSearching ? 0.55 : 1)
            .animation(FrameMotion.fade, value: store.isSearching)
            .transition(.opacity)
        }
    }

    /// Actors and directors matching an "All" search, shown as faces above the titles.
    private var peopleHits: [SearchHit] {
        store.hits.filter { if case .person = $0 { true } else { false } }
    }

    private var listedHits: [SearchHit] {
        store.searchScope == .all ? store.hits.filter { if case .title = $0 { true } else { false } } : Array(store.hits)
    }

    private var scopeNoun: String {
        switch store.searchScope {
        case .all: "films, series or people"
        case .movies: "films"
        case .series: "series"
        case .people: "people"
        }
    }

    private var countLabel: String? {
        guard store.totalResults > 0 else { return nil }
        let count = store.totalResults.formatted(.number)
        return "\(count) \(store.totalResults == 1 ? "result" : "results")"
    }
}

private struct SearchHitRow: View {
    let hit: SearchHit

    var body: some View {
        HStack(spacing: FrameSpacing.md) {
            switch hit {
            case let .title(title):
                PosterArtwork(title: title, showsTypography: false)
                    .frame(width: 52, height: 78)
                    .clipShape(.frameRounded(FrameRadius.xs))
                    .overlay {
                        RoundedRectangle(cornerRadius: FrameRadius.xs, style: .continuous)
                            .strokeBorder(FrameColor.hairline, lineWidth: 0.5)
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.name)
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                        .lineLimit(2)
                    if let original = title.distinctOriginalName {
                        Text(original)
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        TagChip(text: title.isSeries ? "TV Show" : "Movie")
                        Text(titleMeta(title))
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .lineLimit(1)
                    }
                }
            case let .person(person):
                PersonAvatar(person: person, diameter: 52)
                    .frame(width: 52, height: 78)
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.name)
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    HStack(spacing: 6) {
                        TagChip(text: person.roleLabel ?? "Person")
                        if !person.knownFor.isEmpty {
                            Text(person.knownFor.prefix(2).joined(separator: ", "))
                                .frameFont(.caption)
                                .foregroundStyle(FrameColor.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.textTertiary)
        }
        .padding(.vertical, FrameSpacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "2024 · Science Fiction", omitting what's unknown.
    private func titleMeta(_ title: Title) -> String {
        [title.yearText, title.primaryGenre?.displayName].compactMap { $0 }.joined(separator: " · ")
    }
}

private struct SearchRowPlaceholder: View {
    var body: some View {
        HStack(spacing: FrameSpacing.md) {
            RoundedRectangle(cornerRadius: FrameRadius.xs).fill(Color.white.opacity(0.05)).frame(width: 52, height: 78)
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(Color.white.opacity(0.06)).frame(width: 160, height: 12)
                Capsule().fill(Color.white.opacity(0.04)).frame(width: 100, height: 10)
            }
            Spacer()
        }
        .padding(.vertical, FrameSpacing.xs)
        .accessibilityHidden(true)
    }
}

// MARK: - Rows and tiles

/// A ranked trending title: rank, small poster, title and what it is.
private struct TrendingSearchRow: View {
    let rank: Int
    let title: Title

    var body: some View {
        HStack(spacing: FrameSpacing.sm) {
            Text("\(rank)")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(FrameColor.textTertiary)
                .monospacedDigit()
                .frame(width: 26)
            PosterArtwork(title: title, showsTypography: false)
                .frame(width: 42, height: 63)
                .clipShape(.frameRounded(FrameRadius.xs))
            VStack(alignment: .leading, spacing: 3) {
                Text(title.name)
                    .scaledFont(size: 15, weight: .semibold)
                    .foregroundStyle(FrameColor.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading)
                TitleMetaLine(title: title)
            }
            Spacer(minLength: FrameSpacing.xs)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.textTertiary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trending number \(rank): \(title.accessibilitySummary)")
        .accessibilityAddTraits(.isButton)
    }
}

/// An actor or director in search results: face and name.
private struct PersonResultBubble: View {
    let person: PersonSummary

    var body: some View {
        VStack(spacing: 6) {
            PersonAvatar(person: person, diameter: 68)
            Text(person.name)
                .scaledFont(size: 12, weight: .semibold, relativeTo: .caption)
                .foregroundStyle(FrameColor.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let department = person.department {
                Text(department == "Directing" ? "Director" : department == "Acting" ? "Actor" : department)
                    .scaledFont(size: 11, weight: .medium, relativeTo: .caption2)
                    .foregroundStyle(FrameColor.textSecondary)
            }
        }
        .frame(width: 82)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([person.name, person.department].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
    }
}

struct GenreTile {
    let genre: Genre
    let symbol: String
    let colors: (UInt32, UInt32)

    static let featured: [GenreTile] = [
        GenreTile(genre: .action, symbol: "flame.fill", colors: (0xE8603C, 0x9E2338)),
        GenreTile(genre: .comedy, symbol: "face.smiling.inverse", colors: (0xF2B544, 0xD9672B)),
        GenreTile(genre: .scienceFiction, symbol: "sparkles", colors: (0x3F86F5, 0x1F3B78)),
        GenreTile(genre: .animation, symbol: "paintpalette.fill", colors: (0xF06BB0, 0x7B3FC4)),
        GenreTile(genre: .adventure, symbol: "map.fill", colors: (0x2FAE8F, 0x1E5F7A)),
        GenreTile(genre: .horror, symbol: "moon.haze.fill", colors: (0x7E1D2E, 0x221016)),
        GenreTile(genre: .romance, symbol: "heart.fill", colors: (0xF08AA2, 0xB2394F)),
        GenreTile(genre: .thriller, symbol: "bolt.fill", colors: (0x5E6A80, 0x262B36)),
        GenreTile(genre: .drama, symbol: "theatermasks.fill", colors: (0x8A6CF5, 0x3C2C78)),
        GenreTile(genre: .fantasy, symbol: "wand.and.stars", colors: (0x6A5ACD, 0x2B2466)),
        GenreTile(genre: .mystery, symbol: "magnifyingglass", colors: (0x4F6D8F, 0x1E2A3B)),
        GenreTile(genre: .documentary, symbol: "film.stack", colors: (0x3BA99C, 0x1D4A45)),
        GenreTile(genre: .family, symbol: "house.fill", colors: (0x5DBB63, 0x1F5A33)),
        GenreTile(genre: .crime, symbol: "shield.lefthalf.filled", colors: (0x6C6F7D, 0x2A2C33)),
    ]

    /// Searches that show off the breadth of the catalog: franchises, studios, people, shows.
    static let exampleQueries = [
        "Marvel", "Spider-Man", "Pixar", "Star Wars", "Tom Holland", "Christopher Nolan",
        "Anime", "Breaking Bad", "Zendaya", "Studio Ghibli",
    ]
}

private struct GenreTileView: View {
    let tile: GenreTile

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [Color(hex: tile.colors.0), Color(hex: tile.colors.1)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: tile.symbol)
                .font(.system(size: 46, weight: .semibold))
                .foregroundStyle(.white.opacity(0.22))
                .rotationEffect(.degrees(-12))
                .offset(x: 8, y: 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            Text(tile.genre.displayName)
                .scaledFont(size: 17, weight: .bold, relativeTo: .headline)
                .foregroundStyle(.white)
                .padding(FrameSpacing.sm)
        }
        .frame(height: 84)
        .clipShape(.frameRounded(FrameRadius.md))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.genre.displayName)
        .accessibilityAddTraits(.isButton)
    }
}

#if DEBUG
#Preview {
    SearchView(store: Store(initialState: SearchFeature.State()) { SearchFeature() } withDependencies: { $0.catalogClient = .sample })
}
#endif
