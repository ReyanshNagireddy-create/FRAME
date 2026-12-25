import ComposableArchitecture
import Foundation

/// FRAME Intelligence → Aftertaste: follow-ups that are ready, the five measures over time, the
/// collections, and the reminder setting.
@Reducer
struct AftertasteHistoryFeature {
    @ObservableState
    struct State: Equatable {
        var records: [AftertasteRecord] = []
        var settings = IntelligenceSettings()
        var isLoaded = false
        /// When the records were loaded, to decide which follow-ups are open.
        var loadedAt: Date?
        @Presents var followUp: AftertasteFeature.State?
        @SharedReader(.currentAccount) var account: Account?
        @SharedReader(.tasteProfile) var tasteProfile: TasteProfile

        init() {}

        var profile: IntelligenceProfile { IntelligenceProfile(account: account) }

        /// Follow-ups open now, oldest first.
        var ready: [AftertasteRecord] {
            guard let loadedAt else { return [] }
            return records.filter { AftertasteService.isFollowUpReady($0, now: loadedAt) }.sorted { $0.followUpDue < $1.followUpDue }
        }

        /// Follow-ups still to come.
        var upcoming: [AftertasteRecord] {
            guard let loadedAt else { return [] }
            return records.filter { $0.followUp == nil && !$0.followUpDismissed && $0.followUpDue > loadedAt }.sorted { $0.followUpDue < $1.followUpDue }
        }

        var collections: [AftertasteCollection] {
            AftertasteService.collections(records, favoriteGenres: tasteProfile.favoriteGenres)
        }
    }

    enum Action: Equatable {
        case task
        case loaded([AftertasteRecord], IntelligenceSettings, now: Date)
        case followUpTapped(MediaID)
        case skipFollowUpTapped(MediaID)
        case remindersToggled(Bool)
        case followUp(PresentationAction<AftertasteFeature.Action>)
    }

    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.notificationClient) var notificationClient
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                return load(state)

            case let .loaded(records, settings, now):
                state.records = records
                state.settings = settings
                state.loadedAt = now
                state.isLoaded = true
                return .none

            case let .followUpTapped(id):
                guard let record = state.records.first(where: { $0.id == id }) else { return .none }
                state.followUp = AftertasteFeature.State(mode: .followUp(record))
                return .none

            case let .skipFollowUpTapped(id):
                guard let index = state.records.firstIndex(where: { $0.id == id }) else { return .none }
                state.records[index].followUpDismissed = true
                state.records[index].reminderScheduled = false
                let record = state.records[index]
                let profile = state.profile
                return .run { [intelligenceClient, notificationClient] _ in
                    await notificationClient.cancel([AftertasteService.reminderID(for: record.id)])
                    try? await intelligenceClient.saveAftertaste(record, profile)
                }

            case let .remindersToggled(isOn):
                state.settings.aftertasteReminders = isOn
                let settings = state.settings
                let profile = state.profile
                var changed: [AftertasteRecord] = []
                if !isOn {
                    for index in state.records.indices where state.records[index].reminderScheduled {
                        state.records[index].reminderScheduled = false
                        changed.append(state.records[index])
                    }
                }
                let cancelled = changed
                return .run { [intelligenceClient, notificationClient] _ in
                    if !cancelled.isEmpty {
                        await notificationClient.cancel(cancelled.map { AftertasteService.reminderID(for: $0.id) })
                    }
                    for record in cancelled { try? await intelligenceClient.saveAftertaste(record, profile) }
                    try? await intelligenceClient.saveSettings(settings, profile)
                }

            case .followUp(.dismiss):
                return load(state)

            case .followUp:
                return .none
            }
        }
        .ifLet(\.$followUp, action: \.followUp) { AftertasteFeature() }
    }

    private func load(_ state: State) -> Effect<Action> {
        let profile = state.profile
        let now = now
        return .run { [intelligenceClient] send in
            let records = await intelligenceClient.aftertaste(profile)
            let settings = await intelligenceClient.settings(profile)
            await send(.loaded(records, settings, now: now))
        }
    }
}
