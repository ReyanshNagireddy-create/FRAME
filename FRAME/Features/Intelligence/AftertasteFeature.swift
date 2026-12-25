import ComposableArchitecture
import Foundation

/// Aftertaste's questions: right after watching, or the follow-up a week later. Every question is
/// optional; nothing is saved unless the viewer answers something.
@Reducer
struct AftertasteFeature {
    @ObservableState
    struct State: Equatable {
        enum Mode: Equatable {
            case initial(Title, watchedAt: Date)
            case followUp(AftertasteRecord)
        }

        var mode: Mode
        // Right after watching.
        var entertaining: Int?
        var invested: Int?
        var satisfying: Int?
        var watchAgain: Answer3?
        var recommend: Answer3?
        // A week later.
        var thoughtAbout: ThoughtFrequency?
        var opinion: OpinionChange?
        var recommendNow: Answer3?
        var watchAgainNow: Answer3?
        var memorable: Int?

        var remindMe = true
        var isSaving = false
        @SharedReader(.currentAccount) var account: Account?

        init(mode: Mode) {
            self.mode = mode
        }

        var isFollowUp: Bool {
            if case .followUp = mode { true } else { false }
        }

        var titleName: String {
            switch mode {
            case let .initial(title, _): title.name
            case let .followUp(record): record.title.name
            }
        }

        var hasAnswers: Bool {
            isFollowUp
                ? !(thoughtAbout == nil && opinion == nil && recommendNow == nil && watchAgainNow == nil && memorable == nil)
                : !(entertaining == nil && invested == nil && satisfying == nil && watchAgain == nil && recommend == nil)
        }
    }

    enum Action: BindableAction, Equatable {
        case binding(BindingAction<State>)
        case task
        case settingsLoaded(IntelligenceSettings)
        case saveTapped
        case notNowTapped
        case saved
    }

    @Dependency(\.intelligenceClient) var intelligenceClient
    @Dependency(\.notificationClient) var notificationClient
    @Dependency(\.date.now) var now
    @Dependency(\.calendar) var calendar
    @Dependency(\.dismiss) var dismiss

    var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                guard !state.isFollowUp else { return .none }
                let profile = IntelligenceProfile(account: state.account)
                return .run { [intelligenceClient] send in
                    await send(.settingsLoaded(await intelligenceClient.settings(profile)))
                }

            case let .settingsLoaded(settings):
                state.remindMe = settings.aftertasteReminders
                return .none

            case .saveTapped:
                guard state.hasAnswers, !state.isSaving else { return .none }
                state.isSaving = true
                let profile = IntelligenceProfile(account: state.account)
                switch state.mode {
                case let .initial(title, watchedAt):
                    let initial = AftertasteInitial(
                        entertaining: state.entertaining, invested: state.invested, satisfying: state.satisfying,
                        watchAgain: state.watchAgain, recommend: state.recommend, answeredAt: now
                    )
                    let record = AftertasteService.record(for: title, watchedAt: watchedAt, initial: initial, calendar: calendar)
                    let remind = state.remindMe
                    return .run { [intelligenceClient, notificationClient] send in
                        var record = record
                        // The permission prompt appears only because the viewer asked for a reminder.
                        if remind, await notificationClient.requestAuthorization() {
                            do {
                                try await notificationClient.schedule(
                                    AftertasteService.reminderID(for: record.id),
                                    "A week since \(record.title.name)",
                                    "Has it stayed with you? A few quick questions in Aftertaste.",
                                    record.followUpDue
                                )
                                record.reminderScheduled = true
                            } catch {}
                        }
                        try? await intelligenceClient.saveAftertaste(record, profile)
                        await send(.saved)
                    }

                case let .followUp(record):
                    var record = record
                    record.followUp = AftertasteFollowUp(
                        thoughtAbout: state.thoughtAbout, opinion: state.opinion, recommendNow: state.recommendNow,
                        watchAgainNow: state.watchAgainNow, memorable: state.memorable, answeredAt: now
                    )
                    record.reminderScheduled = false
                    let answered = record
                    return .run { [intelligenceClient, notificationClient] send in
                        await notificationClient.cancel([AftertasteService.reminderID(for: answered.id)])
                        try? await intelligenceClient.saveAftertaste(answered, profile)
                        await send(.saved)
                    }
                }

            case .saved:
                state.isSaving = false
                return .run { [dismiss] _ in await dismiss() }

            case .notNowTapped:
                return .run { [dismiss] _ in await dismiss() }
            }
        }
    }
}
