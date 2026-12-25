import ComposableArchitecture
import PhotosUI
import SwiftUI

/// First-run onboarding, and the same screens opened from the Profile tab to edit one part.
struct OnboardingView: View {
    @Bindable var store: StoreOf<OnboardingFeature>
    @State private var photoItem: PhotosPickerItem?
    @FocusState private var isSearchFocused: Bool

    private let titleColumns = [GridItem(.adaptive(minimum: 100), spacing: FrameSpacing.sm, alignment: .top)]
    private let peopleColumns = [GridItem(.adaptive(minimum: 96), spacing: FrameSpacing.sm, alignment: .top)]

    var body: some View {
        ZStack {
            CinematicBackground()
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    VStack(alignment: .leading, spacing: FrameSpacing.lg) {
                        heading
                        content
                    }
                    .padding(.horizontal, FrameSpacing.screenMargin)
                    .padding(.top, FrameSpacing.sm)
                    .padding(.bottom, FrameSpacing.xl)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .revealsFocusedField()
                bottomBar
            }
        }
        .preferredColorScheme(.dark)
        .task(id: store.step) { store.send(.stepAppeared) }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    store.send(.avatarPicked(data))
                }
                photoItem = nil
            }
        }
        .interactiveDismissDisabled(!store.isEditing)
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: FrameSpacing.sm) {
            if !store.isFirstStep {
                Button { store.send(.backTapped, animation: FrameMotion.smooth) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .glassSurface(in: Circle(), tintOpacity: 0.35)
                        .tapMargin(4)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(FrameColor.textPrimary)
                .accessibilityLabel("Back")
            } else if store.isEditing {
                Button { store.send(.cancelTapped) } label: { Text("Cancel").tapMargin(12) }
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textSecondary)
            }

            if store.steps.count > 1 {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(FrameColor.ivory)
                            .frame(width: proxy.size.width * store.progress)
                    }
                }
                .frame(height: 4)
                .animation(FrameMotion.smooth, value: store.stepIndex)
                .accessibilityElement()
                .accessibilityLabel("Step \(store.stepIndex + 1) of \(store.steps.count)")
            } else {
                Spacer()
            }

            if store.step.isOptional && !store.isEditing {
                Button { store.send(.skipTapped, animation: FrameMotion.smooth) } label: { Text("Skip").tapMargin(12) }
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textSecondary)
                    .disabled(store.isSaving)
            } else if store.isEditing && !store.isFirstStep {
                Button { store.send(.cancelTapped) } label: { Text("Cancel").tapMargin(12) }
                    .frameFont(.headline)
                    .foregroundStyle(FrameColor.textSecondary)
            }
        }
        .padding(.horizontal, FrameSpacing.screenMargin)
        .padding(.top, FrameSpacing.sm)
        .frame(minHeight: 52)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xs) {
            Text(title)
                .frameFont(.title1)
                .foregroundStyle(FrameColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(store.step.subtitle)
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var title: String {
        guard store.isEditing else { return store.step.title }
        switch store.step {
        case .profile: return "Edit profile"
        case .genres: return "Favorite genres"
        case .preferences: return "Recommendation preferences"
        default: return store.step.title
        }
    }

    private var bottomBar: some View {
        VStack(spacing: FrameSpacing.sm) {
            if let message = store.errorMessage {
                AccountMessageBanner(message: message)
            }
            Button { store.send(.continueTapped, animation: FrameMotion.smooth) } label: {
                HStack(spacing: FrameSpacing.xs) {
                    if store.isSaving {
                        ProgressView().tint(FrameColor.ink)
                    }
                    Text(store.continueLabel)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.framePrimary)
            .disabled(store.isSaving)
        }
        .padding(.horizontal, FrameSpacing.screenMargin)
        .padding(.top, FrameSpacing.sm)
        .padding(.bottom, FrameSpacing.sm)
        .background(
            LinearGradient(colors: [FrameColor.canvas.opacity(0), FrameColor.canvas], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }

    // MARK: Steps

    @ViewBuilder
    private var content: some View {
        switch store.step {
        case .profile: profileStep
        case .genres: genresStep
        case .movies, .shows: titlesStep
        case .actors, .directors: peopleStep
        case .preferences: preferencesStep
        }
    }

    private var profileStep: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.lg) {
            HStack(spacing: FrameSpacing.md) {
                AccountAvatarView(data: store.avatar, initials: initials, diameter: 88)
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    let photoLabel = store.avatar == nil ? "Add Photo" : "Change Photo"
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoLabel, systemImage: "photo")
                            .fixedSize()
                    }
                    .buttonStyle(.frameGlass)
                    .controlSize(.small)
                    if store.avatar != nil {
                        Button { store.send(.removeAvatarTapped, animation: FrameMotion.snappy) } label: { Text("Remove Photo").tapMargin(8) }
                            .frameFont(.caption)
                            .foregroundStyle(FrameColor.textSecondary)
                    }
                }
            }
            AccountTextField(
                label: "Name",
                text: $store.displayName,
                prompt: "Your name",
                error: store.displayNameError,
                contentType: .name,
                capitalization: .words
            )
            AccountTextField(
                label: "Username",
                text: $store.username,
                prompt: "username",
                hint: "3–20 letters, numbers or underscores.",
                error: store.usernameError,
                contentType: .username,
                leadingSymbol: "@"
            )
        }
    }

    private var initials: String {
        UserProfile(displayName: store.displayName, username: store.username).initials
    }

    private var genresStep: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            FlowLayout(spacing: FrameSpacing.xs, lineSpacing: FrameSpacing.xs) {
                ForEach(PreferenceGenres.all) { genre in
                    SelectableChip(text: genre.displayName, isSelected: store.genres.contains(genre)) {
                        store.send(.genreToggled(genre))
                    }
                }
            }
            selectionNote(count: store.genres.count, noun: "genre", hint: "Pick at least 3 for the best picks.")
        }
    }

    private var titlesStep: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            searchField
            if !store.selectedTitles.isEmpty {
                selectedTitlesStrip
            }
            if let message = store.searchMessage, !store.query.isEmpty {
                Text(message)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
            }
            let showingResults = !store.query.trimmingCharacters(in: .whitespaces).isEmpty
            let titles = showingResults ? store.titleResults : store.suggestedTitles
            if !showingResults && !titles.isEmpty {
                Text("Popular now")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
            }
            LazyVGrid(columns: titleColumns, spacing: FrameSpacing.md) {
                ForEach(titles) { title in
                    PickableTitleCell(title: title, isSelected: store.state.isSelected(title)) {
                        store.send(.titleToggled(title))
                    }
                }
            }
        }
    }

    private var selectedTitlesStrip: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xs) {
            Text("Your picks · \(store.selectedTitles.count)")
                .frameFont(.eyebrow)
                .foregroundStyle(FrameColor.textTertiary)
            ScrollView(.horizontal) {
                HStack(spacing: FrameSpacing.xs) {
                    ForEach(store.selectedTitles) { title in
                        Button { store.send(.titleToggled(title), animation: FrameMotion.snappy) } label: {
                            PosterArtwork(title: title, showsTypography: false)
                                .frame(width: 56, height: 84)
                                .clipShape(.frameRounded(FrameRadius.xs))
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(FrameColor.ivory, Color.black.opacity(0.6))
                                        .padding(3)
                                }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Remove \(title.name)")
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var peopleStep: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.md) {
            searchField
            if !store.selectedPeople.isEmpty {
                VStack(alignment: .leading, spacing: FrameSpacing.xs) {
                    Text("Your picks · \(store.selectedPeople.count)")
                        .frameFont(.eyebrow)
                        .foregroundStyle(FrameColor.textTertiary)
                    FlowLayout(spacing: FrameSpacing.xs, lineSpacing: FrameSpacing.xs) {
                        ForEach(store.selectedPeople) { person in
                            Button { store.send(.personToggled(person), animation: FrameMotion.snappy) } label: {
                                HStack(spacing: 6) {
                                    PersonAvatar(person: person, diameter: 26)
                                    Text(person.name).frameFont(.caption)
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                                }
                                .foregroundStyle(FrameColor.textPrimary)
                                .padding(.leading, 4)
                                .padding(.trailing, 10)
                                .frame(minHeight: 34)
                                .background(Capsule().fill(FrameColor.surfaceRaised))
                                .tapMargin(4)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel("Remove \(person.name)")
                        }
                    }
                }
            }
            if let message = store.searchMessage, !store.query.isEmpty {
                Text(message)
                    .frameFont(.callout)
                    .foregroundStyle(FrameColor.textSecondary)
            }
            let showingResults = !store.query.trimmingCharacters(in: .whitespaces).isEmpty
            let people = showingResults ? store.personResults : store.suggestedPeople
            if !showingResults {
                Text(people.isEmpty ? "Search by name to add someone." : "From your favorite movies and shows")
                    .frameFont(people.isEmpty ? .callout : .eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
            }
            LazyVGrid(columns: peopleColumns, spacing: FrameSpacing.md) {
                ForEach(people) { person in
                    PickablePersonCell(person: person, isSelected: store.state.isSelected(person)) {
                        store.send(.personToggled(person))
                    }
                }
            }
        }
    }

    private var preferencesStep: some View {
        VStack(alignment: .leading, spacing: FrameSpacing.xl) {
            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                Text("Discovery")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                ForEach(DiscoveryPreference.allCases) { option in
                    let isSelected = store.discovery == option
                    Button { store.discovery = option } label: {
                        HStack(spacing: FrameSpacing.md) {
                            Image(systemName: option.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isSelected ? FrameColor.ink : FrameColor.rose)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(isSelected ? FrameColor.ivory : FrameColor.burgundyDeep.opacity(0.7)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .frameFont(.headline)
                                    .foregroundStyle(FrameColor.textPrimary)
                                Text(option.detail)
                                    .frameFont(.caption)
                                    .foregroundStyle(FrameColor.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(isSelected ? FrameColor.ivory : FrameColor.textTertiary)
                        }
                        .padding(FrameSpacing.md - 2)
                        .glassSurface(cornerRadius: FrameRadius.lg, tintOpacity: isSelected ? 0.7 : 0.45)
                        .overlay {
                            RoundedRectangle(cornerRadius: FrameRadius.lg, style: .continuous)
                                .strokeBorder(isSelected ? FrameColor.ivory.opacity(0.5) : Color.clear, lineWidth: 1)
                        }
                        .contentShape(.rect(cornerRadius: FrameRadius.lg))
                    }
                    .buttonStyle(.pressable)
                    .animation(FrameMotion.snappy, value: isSelected)
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                }
            }

            VStack(alignment: .leading, spacing: FrameSpacing.sm) {
                Text("Languages you watch in")
                    .frameFont(.eyebrow)
                    .foregroundStyle(FrameColor.textTertiary)
                FlowLayout(spacing: FrameSpacing.xs, lineSpacing: FrameSpacing.xs) {
                    ForEach(PreferenceLanguages.all, id: \.self) { language in
                        SelectableChip(text: language, isSelected: store.languages.contains(language)) {
                            store.send(.languageToggled(language))
                        }
                    }
                }
                Text("Titles in these languages get a boost, and FRAME adds a row of popular picks in one of them.")
                    .frameFont(.caption)
                    .foregroundStyle(FrameColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Parts

    private var searchField: some View {
        HStack(spacing: FrameSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isSearchFocused ? FrameColor.textPrimary : FrameColor.textTertiary)
            TextField("", text: $store.query, prompt: Text(store.step.searchPrompt).foregroundStyle(FrameColor.textTertiary))
                .frameFont(.body)
                .foregroundStyle(FrameColor.textPrimary)
                .tint(FrameColor.rose)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($isSearchFocused)
            if store.isSearching {
                ProgressView()
                    .controlSize(.small)
                    .tint(FrameColor.textSecondary)
            } else if !store.query.isEmpty {
                Button { store.query = "" } label: {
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
                .strokeBorder(FrameColor.ivory.opacity(isSearchFocused ? 0.35 : 0.06), lineWidth: 1)
        }
        // The whole box starts typing, not only the line of text in it.
        .contentShape(Rectangle())
        .onTapGesture { isSearchFocused = true }
        .animation(FrameMotion.snappy, value: isSearchFocused)
    }

    private func selectionNote(count: Int, noun: String, hint: String) -> some View {
        Text(count == 0 ? hint : "\(count) \(noun)\(count == 1 ? "" : "s") selected")
            .frameFont(.caption)
            .foregroundStyle(FrameColor.textTertiary)
            .contentTransition(.numericText())
            .animation(FrameMotion.snappy, value: count)
    }
}
