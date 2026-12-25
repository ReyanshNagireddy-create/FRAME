import ComposableArchitecture
import SwiftUI

/// The app shell: five tab screens kept alive in a ZStack (so each keeps its scroll position and
/// navigation stack) cross-fading under a floating tab bar.
///
/// Only Discover is built at launch. The other tabs are built once Discover has its feed, one at a
/// time, or as soon as they're opened, so nothing competes with the first screen.
struct AppView: View {
    let store: StoreOf<AppFeature>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// "Saved to Watchlist · View", briefly, after a title is saved.
    @State private var saveConfirmation = 0
    @State private var builtTabs: Set<AppTab> = [.discover]
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                tab(.discover) { DiscoverView(store: store.scope(state: \.discover, action: \.discover)) }
                tab(.upcoming) { UpcomingView(store: store.scope(state: \.upcoming, action: \.upcoming)) }
                tab(.search) { SearchView(store: store.scope(state: \.search, action: \.search)) }
                tab(.frillion) { FrillionView(store: store.scope(state: \.frillion, action: \.frillion), isActive: store.selectedTab == .frillion) }
                tab(.profile) { ProfileView(store: store.scope(state: \.profile, action: \.profile)) }
            }

            AnimatedTabBar(selection: store.selectedTab, indicators: reelIndicator) { tab in
                store.send(.tabSelected(tab), animation: FrameMotion.adaptive(FrameMotion.fade, reduceMotion: reduceMotion))
            }
            .padding(.bottom, FrameSpacing.xxs)
            .offset(y: store.isTabBarHidden ? 140 : 0)
            .opacity(store.isTabBarHidden ? 0 : 1)
            .animation(FrameMotion.smooth, value: store.isTabBarHidden)
            // The full height is what lets the bar stay put behind the keyboard; on its own it
            // would ride up on it and cover what's being typed for.
            .frame(maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(.keyboard)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: FrameSpacing.xs) {
                if saveConfirmation > 0 {
                    SaveConfirmationToast {
                        saveConfirmation = 0
                        store.send(.viewWatchlistTapped, animation: FrameMotion.smooth)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(saveConfirmation)
                }
                if let notice = store.catalogNotice {
                    CatalogNoticePill(notice: notice)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, store.isTabBarHidden ? FrameSpacing.lg : 84)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(.keyboard)
        }
        .animation(FrameMotion.smooth, value: saveConfirmation)
        .animation(FrameMotion.smooth, value: store.catalogNotice)
        .environment(\.artworkReloads, store.reconnections)
        .onChange(of: store.savedTitles.count) { previous, current in
            guard SaveConfirmation.shouldConfirm(previous: previous, current: current) else { return }
            saveConfirmation += 1
        }
        .task(id: saveConfirmation) {
            guard saveConfirmation > 0 else { return }
            try? await Task.sleep(for: .seconds(3.2))
            if !Task.isCancelled { saveConfirmation = 0 }
        }
        .background(FrameColor.canvas)
        .preferredColorScheme(.dark)
        .task { store.send(.appLaunched) }
        .task { store.send(.connectionTask) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { store.send(.becameActive) }
        }
        .onChange(of: store.selectedTab) { _, tab in builtTabs.insert(tab) }
        // Profile presents unfinished setup. Built later, it would interrupt whatever was opened first.
        .onChange(of: store.profile.account.onboarding != nil, initial: true) { _, isSettingUp in
            if isSettingUp { builtTabs.insert(.profile) }
        }
        .task(id: isDiscoverSettled) {
            guard isDiscoverSettled else { return }
            for tab in [AppTab.upcoming, .search, .profile] {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                builtTabs.insert(tab)
            }
        }
        .onOpenURL { url in store.send(.openURL(url)) }
    }

    /// Discover shows its feed, or why it can't.
    private var isDiscoverSettled: Bool {
        store.discover.feed != nil || store.discover.errorMessage != nil
    }

    /// FRILLION's amber dot, while today's reel is waiting.
    private var reelIndicator: Set<AppTab> {
        FrillionCalendar.isReelAvailable(completedOn: store.frillion.completedOn, now: Date(), calendar: .current) ? [.frillion] : []
    }

    private func tab<Content: View>(_ tab: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let isSelected = store.selectedTab == tab
        return Group {
            if isSelected || builtTabs.contains(tab) { content() }
        }
        .opacity(isSelected ? 1 : 0)
        .scaleEffect(isSelected || reduceMotion ? 1 : 0.985)
        .allowsHitTesting(isSelected)
        .accessibilityHidden(!isSelected)
        .zIndex(isSelected ? 1 : 0)
    }
}

/// A subtle confirmation after saving, with a way to the Watchlist.
private struct SaveConfirmationToast: View {
    let onView: () -> Void

    var body: some View {
        HStack(spacing: FrameSpacing.sm) {
            Image(systemName: "bookmark.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .accessibilityHidden(true)
            Text("Saved to Watchlist")
                .frameFont(.callout)
                .foregroundStyle(FrameColor.textPrimary)
            Button("View", action: onView)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(FrameColor.ivory)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .accessibilityHint("Opens your Watchlist in Profile")
        }
        .padding(.leading, FrameSpacing.md)
        .padding(.trailing, FrameSpacing.xs)
        .padding(.vertical, FrameSpacing.xs)
        .glassSurface(in: Capsule(), tintOpacity: 0.7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Says, quietly, that the catalog on screen is the saved copy.
private struct CatalogNoticePill: View {
    let notice: CatalogNotice

    var body: some View {
        HStack(spacing: FrameSpacing.xs) {
            Image(systemName: notice.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FrameColor.rose)
                .accessibilityHidden(true)
            Text(notice.text)
                .frameFont(.caption)
                .foregroundStyle(FrameColor.textPrimary)
        }
        .padding(.horizontal, FrameSpacing.md)
        .padding(.vertical, FrameSpacing.xs)
        .glassSurface(in: Capsule(), tintOpacity: 0.7)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    AppView(store: Store(initialState: AppFeature.State()) { AppFeature() })
}
