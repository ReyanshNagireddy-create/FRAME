import ComposableArchitecture
import SwiftUI

enum WatchlistSummary {
    /// "4 saved · 3 movies, 1 TV show". Kinds with nothing saved are left out.
    static func text(movies: Int, series: Int) -> String {
        var kinds: [String] = []
        if movies > 0 { kinds.append(movies == 1 ? "1 movie" : "\(movies) movies") }
        if series > 0 { kinds.append(series == 1 ? "1 TV show" : "\(series) TV shows") }
        return "\(movies + series) saved · \(kinds.joined(separator: ", "))"
    }
}

struct ProfileView: View {
    @Bindable var store: StoreOf<ProfileFeature>
    @Environment(\.dynamicTypeSize) private var typeSize

    private var accountStore: StoreOf<AccountFeature> { store.scope(state: \.account, action: \.account) }
    private var profile: TasteProfile { store.tasteProfile }

    var body: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            ZStack {
                CinematicBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: FrameSpacing.xl) {
                        if let account = store.account.account {
                            signedIn(account)
                        } else {
                            signedOut
                        }
                    }
                    .padding(.horizontal, FrameSpacing.screenMargin)
                    .padding(.top, FrameSpacing.md)
                    .padding(.bottom, FrameLayout.tabBarClearance)
                }
                .scrollIndicators(.hidden)
            }
            .frameTopEdgeFade()
            .toolbar(.hidden, for: .navigationBar)
        } destination: { pathStore in
            CatalogDestination(store: pathStore)
        }
        .task { store.send(.task) }
        .fullScreenCover(item: $store.scope(state: \.account.onboarding, action: \.account.onboarding)) { onboarding in
            OnboardingView(store: onboarding)
        }
        .sheet(item: $store.scope(state: \.account.editor, action: \.account.editor)) { editor in
            OnboardingView(store: editor)
        }
        .sheet(item: $store.scope(state: \.account.auth, action: \.account.auth)) { auth in
            AuthView(store: auth)
        }
        .sheet(item: $store.scope(state: \.account.settings, action: \.account.settings)) { settings in
            AccountSettingsView(store: settings)
        }
        .alert($store.scope(state: \.account.alert, action: \.account.alert))
    }

    // MARK: Signed out

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xl) {
            ScreenHeader(
                eyebrow: "Profile",
                title: "Make FRAME yours",
                subtitle: "Tell FRAME what you love and get recommendations built around your taste."
            )

            VStack(alignment: .leading, spacing: FrameSpacing.md) {
                HStack(spacing: FrameSpacing.md) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(FrameColor.rose)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.account.provider == .local ? "Create your profile" : "Your FRAME account")
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.textPrimary)
                        Text(store.account.provider == .local
                             ? "Pick your genres, movies, shows and people. Takes about a minute."
                             : "Keep your watchlist and favorites on every device.")
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if store.account.provider == .local {
                    Button { store.send(.account(.createProfileTapped)) } label: {
                        Label("Create Profile", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.framePrimary)
                } else {
                    Button { store.send(.account(.createAccountTapped)) } label: {
                        Text("Create Account").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.framePrimary)
                    Button { store.send(.account(.signInTapped)) } label: {
                        Text("Sign In").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.frameGlass)
                }
            }
            .padding(FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)

            if let message = store.account.errorMessage {
                AccountMessageBanner(message: message) { store.send(.account(.errorDismissed)) }
            }

            if store.account.provider == .local, !store.account.savedProfiles.isEmpty {
                VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                    Text("Profiles on this iPhone")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    VStack(spacing: 0) {
                        ForEach(store.account.savedProfiles) { saved in
                            Button { store.send(.account(.continueAsTapped(saved))) } label: {
                                HStack(spacing: FrameSpacing.sm) {
                                    AccountAvatarView(data: store.account.savedAvatars[saved.id], initials: saved.profile.initials, diameter: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(saved.profile.displayName)
                                            .frameFont(.headline)
                                            .foregroundStyle(FrameColor.textPrimary)
                                        Text("@\(saved.profile.username)")
                                            .frameFont(.caption)
                                            .foregroundStyle(FrameColor.textSecondary)
                                    }
                                    Spacer()
                                    if store.account.isBusy {
                                        ProgressView().tint(FrameColor.textSecondary)
                                    } else {
                                        Text("Continue")
                                            .frameFont(.caption)
                                            .foregroundStyle(FrameColor.rose)
                                    }
                                }
                                .padding(.vertical, FrameSpacing.sm)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            .disabled(store.account.isBusy)
                            .accessibilityLabel("Continue as \(saved.profile.displayName)")
                            if saved.id != store.account.savedProfiles.last?.id {
                                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
                            }
                        }
                    }
                    .padding(.horizontal, FrameSpacing.md)
                    .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
                }
            }

            if store.account.provider == .local {
                HStack(alignment: .top, spacing: FrameSpacing.sm) {
                    Image(systemName: "iphone")
                        .foregroundStyle(FrameColor.textTertiary)
                        .accessibilityHidden(true)
                    Text("Profiles are saved only on this iPhone, with no email or password.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !store.watchlist.isEmpty || !store.favorites.isEmpty {
                let count = Set(store.watchlist.map(\.id) + store.favorites.map(\.id)).count
                VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                    myLibrary
                    Text(count == 1
                         ? "You've saved 1 title on this iPhone. It'll be added to the profile you create or choose."
                         : "You've saved \(count) titles on this iPhone. They'll be added to the profile you create or choose.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            about
        }
    }

    // MARK: Signed in

    @ViewBuilder
    private func signedIn(_ account: Account) -> some View {
        accountHeader(account)
        if !account.onboardingCompleted {
            finishSetupCard
        }
        stats
        myLibrary
        recommendations
        intelligenceEntry
        genres
        titleShelf("Favorite movies", titles: store.favoriteMovies, empty: "Add movies you love", step: .movies)
        titleShelf("Favorite TV shows", titles: store.favoriteShows, empty: "Add shows you love", step: .shows)
        peopleShelf("Favorite actors", people: store.favoriteActors, empty: "Add actors", step: .actors)
        peopleShelf("Favorite directors", people: store.favoriteDirectors, empty: "Add directors", step: .directors)
        following
        library
        about
        Button { store.send(.account(.signOutTapped)) } label: {
            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity)
        }
        .buttonStyle(.frameGlass)
    }

    private func accountHeader(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            HStack(alignment: .center, spacing: FrameSpacing.md) {
                Button { store.send(.account(.editProfileTapped)) } label: {
                    AccountAvatarView(data: store.account.avatar, initials: account.profile.initials, diameter: 76)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(FrameColor.ink)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(FrameColor.ivory))
                                .overlay(Circle().strokeBorder(FrameColor.canvas, lineWidth: 2))
                        }
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Change profile picture")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Profile")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.rose)
                    Text(account.profile.displayName)
                        .frameFont(.title1)
                        .foregroundStyle(FrameColor.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                    Text("@\(account.profile.username)")
                        .frameFont(.callout)
                        .foregroundStyle(FrameColor.textSecondary)
                }
                Spacer(minLength: 0)
                Button { store.send(.account(.settingsTapped)) } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .glassSurface(in: Circle(), tintOpacity: 0.35)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(FrameColor.textPrimary)
                .accessibilityLabel("Account settings")
            }
            AdaptiveRow(spacing: FrameSpacing.sm) {
                Button { store.send(.account(.editProfileTapped)) } label: {
                    Label("Edit Profile", systemImage: "pencil").frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
                .controlSize(.small)
                Button { store.send(.account(.editTasteTapped)) } label: {
                    Label("Edit Taste", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity)
                }
                .buttonStyle(.frameGlass)
                .controlSize(.small)
            }
        }
    }

    private var finishSetupCard: some View {
        HStack(spacing: FrameSpacing.md) {
            Image(systemName: "sparkles")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Finish setting up")
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textPrimary)
                Text("Add your favorites to personalize Discover.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textSecondary)
            }
            Spacer(minLength: 0)
            Button("Continue") { store.send(.account(.resumeSetupTapped)) }
                .buttonStyle(.framePrimary)
                .controlSize(.small)
        }
        .padding(FrameSpacing.md)
        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
    }

    private var stats: some View {
        // Four across, or two by two at the accessibility text sizes.
        AdaptiveRow(spacing: typeSize.isAccessibilitySize ? FrameSpacing.md : 0) {
            HStack(spacing: 0) {
                StatCell(value: store.watchlist.count, label: "Saved")
                divider
                StatCell(value: store.savedFilms, label: "Movies")
            }
            if !typeSize.isAccessibilitySize { divider }
            HStack(spacing: 0) {
                StatCell(value: store.savedSeries, label: "TV Shows")
                divider
                StatCell(value: store.favoriteTitles.count, label: "Favorites")
            }
        }
        .padding(.vertical, FrameSpacing.md)
        .glassSurface(cornerRadius: FrameRadius.lg)
    }

    private var divider: some View {
        Rectangle().fill(FrameColor.hairline).frame(width: 0.5, height: 36)
    }

    private var recommendations: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            sectionTitle("Recommendations", actionLabel: "Edit") { store.send(.account(.editStepTapped(.preferences))) }
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                HStack(spacing: FrameSpacing.sm) {
                    Image(systemName: profile.discovery.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FrameColor.rose)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.discovery.title)
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.textPrimary)
                        Text(profile.discovery.detail)
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !profile.languages.isEmpty {
                    FlowLayout(spacing: FrameSpacing.xs - 2) {
                        ForEach(profile.languages, id: \.self) { language in
                            TagChip(text: language, systemImage: "globe")
                        }
                    }
                }
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
        }
    }

    private var intelligenceEntry: some View {
        Button { store.send(.intelligenceTapped) } label: {
            HStack(spacing: FrameSpacing.sm) {
                Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FrameColor.rose)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("FRAME Intelligence")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                    Text("What FRAME has learned about your taste, on this iPhone.")
                        .frameFont(.caption)
                        .foregroundStyle(FrameColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: FrameSpacing.xs)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FrameColor.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Opens what FRAME has learned and its privacy controls")
    }

    private var genres: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            sectionTitle("Favorite genres", actionLabel: profile.favoriteGenres.isEmpty ? "Add" : "Edit") {
                store.send(.account(.editStepTapped(.genres)))
            }
            if profile.favoriteGenres.isEmpty {
                emptyRow("Pick the genres you enjoy") { store.send(.account(.editStepTapped(.genres))) }
            } else {
                FlowLayout(spacing: FrameSpacing.xs - 2) {
                    ForEach(profile.favoriteGenres) { genre in
                        TagChip(text: genre.displayName)
                    }
                }
            }
        }
    }

    private func titleShelf(_ title: String, titles: [Title], empty: String, step: OnboardingFeature.Step) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            sectionTitle(title, actionLabel: titles.isEmpty ? "Add" : "Manage") { store.send(.account(.editStepTapped(step))) }
            if titles.isEmpty {
                emptyRow(empty) { store.send(.account(.editStepTapped(step))) }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: FrameSpacing.sm) {
                        ForEach(titles) { title in
                            Button { store.send(.favoriteTapped(title)) } label: {
                                MoviePosterCard(title: title, width: 104, showsCaption: false)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .padding(.bottom, FrameSpacing.sm)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    private func peopleShelf(_ title: String, people: [PersonSummary], empty: String, step: OnboardingFeature.Step) -> some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            sectionTitle(title, actionLabel: people.isEmpty ? "Add" : "Edit") { store.send(.account(.editStepTapped(step))) }
            if people.isEmpty {
                emptyRow(empty) { store.send(.account(.editStepTapped(step))) }
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: FrameSpacing.md) {
                        ForEach(people) { person in
                            Button { store.send(.personTapped(person)) } label: {
                                VStack(spacing: FrameSpacing.xs) {
                                    PersonAvatar(person: person, diameter: 60)
                                    Text(person.name)
                                        .frameFont(.caption)
                                        .foregroundStyle(FrameColor.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(width: 72)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    private func sectionTitle(_ title: String, actionLabel: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            Spacer()
            Button(actionLabel, action: action)
                .frameFont(.caption)
                .foregroundStyle(FrameColor.rose)
                .accessibilityLabel("\(actionLabel) \(title.lowercased())")
        }
    }

    private func emptyRow(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: FrameSpacing.sm) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                Text(text)
                    .frameFont(.callout)
                Spacer()
            }
            .foregroundStyle(FrameColor.textSecondary)
            .padding(FrameSpacing.sm)
            .background(
                RoundedRectangle(cornerRadius: FrameRadius.md, style: .continuous)
                    .strokeBorder(FrameColor.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }

    @ViewBuilder
    private var following: some View {
        if !store.followedPeople.isEmpty {
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                Text("Following")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: FrameSpacing.md) {
                        ForEach(store.followedPeople) { followed in
                            Button {
                                store.send(.personTapped(followed.person))
                            } label: {
                                VStack(spacing: FrameSpacing.xs) {
                                    PersonAvatar(person: followed.person, diameter: 60)
                                    Text(followed.person.name)
                                        .frameFont(.caption)
                                        .foregroundStyle(FrameColor.textPrimary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(width: 72)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    /// My Library: the Watchlist, which used to be its own tab.
    private var myLibrary: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text("My Library")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
                .accessibilityAddTraits(.isHeader)
            Button { store.send(.watchlistTapped) } label: {
                HStack(spacing: FrameSpacing.md) {
                    ZStack {
                        let middle = Double(min(store.watchlist.count, 3) - 1) / 2
                        ForEach(Array(store.watchlist.prefix(3).enumerated()), id: \.element.id) { index, saved in
                            PosterArtwork(title: saved.title, showsTypography: false)
                                .frame(width: 40, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(FrameColor.canvas, lineWidth: 1.5))
                                .rotationEffect(.degrees((Double(index) - middle) * 7))
                                .offset(x: (Double(index) - middle) * 14)
                                .zIndex(Double(3 - index))
                        }
                        if store.watchlist.isEmpty {
                            Image(systemName: "bookmark")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(FrameColor.rose)
                                .frame(width: 48, height: 48)
                                .background(Circle().fill(FrameColor.burgundyDeep.opacity(0.7)))
                        }
                    }
                    .frame(width: 76, height: 64)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Watchlist")
                            .frameFont(.headline)
                            .foregroundStyle(FrameColor.textPrimary)
                        Text(store.watchlist.isEmpty ? "Save films and shows to watch later." : WatchlistSummary.text(movies: store.savedFilms, series: store.savedSeries))
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: FrameSpacing.xs)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FrameColor.textTertiary)
                        .accessibilityHidden(true)
                }
                .padding(FrameSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: 0.55)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Watchlist, \(store.watchlist.count) saved")
            .accessibilityHint("Opens your saved movies and shows")
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text("Activity")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            VStack(spacing: 0) {
                LibraryRow(label: "Rated", value: "\(store.ratings.count)")
                LibraryRow(label: "Watched", value: "\(store.viewingHistory.count)")
                LibraryRow(label: "Following", value: "\(store.followedPeople.count)")
                LibraryRow(label: "Sync", value: store.syncStatus.label, isLast: true)
            }
            .padding(.horizontal, FrameSpacing.md)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.sm) {
            Text("About")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                HStack(spacing: FrameSpacing.sm) {
                    Image(systemName: "film.stack")
                        .foregroundStyle(FrameColor.rose)
                        .accessibilityHidden(true)
                    Text("Film and series data from TMDB")
                        .frameFont(.headline)
                        .foregroundStyle(FrameColor.textPrimary)
                }
                Text("This product uses the TMDB API but is not endorsed or certified by TMDB. Titles, credits, images, ratings and dates come from TMDB and its community.")
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("FRAME's picks and their reasons come from your taste profile by fixed rules on this iPhone. They say why a film might suit you, not how good it is.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(FrameSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: FrameRadius.md, tintOpacity: 0.55)
        }
    }
}

private struct LibraryRow: View {
    let label: String
    let value: String
    var isLast = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
                Spacer()
                Text(value)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textPrimary)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, FrameSpacing.sm)
            if !isLast {
                Rectangle().fill(FrameColor.hairline).frame(height: 0.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StatCell: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value, format: .number)
                .scaledFont(size: 24, weight: .bold, design: .rounded, relativeTo: .title2)
                .foregroundStyle(FrameColor.textPrimary)
                .contentTransition(.numericText(value: Double(value)))
            Text(label)
                .frameFont(.eyebrow)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(FrameColor.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview {
    ProfileView(store: Store(initialState: ProfileFeature.State()) { ProfileFeature() } withDependencies: { $0.catalogClient = .sample })
}
#endif
