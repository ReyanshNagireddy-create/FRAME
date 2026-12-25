import Foundation

/// Aftertaste's rules: when the follow-up opens, what the answers measure, and the collections
/// built from them. Pure, with the calendar and time passed in.
enum AftertasteService {
    static let followUpDelayDays = 7
    /// Follow-ups open (and remind) in the evening, not at the minute the film ended.
    static let reminderHour = 19

    /// Seven days after watching, at 7 p.m.
    static func followUpDue(after watchedAt: Date, calendar: Calendar) -> Date {
        let later = calendar.date(byAdding: .day, value: followUpDelayDays, to: watchedAt) ?? watchedAt.addingTimeInterval(Double(followUpDelayDays) * 86_400)
        return calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: later) ?? later
    }

    static func record(for title: Title, watchedAt: Date, initial: AftertasteInitial, calendar: Calendar) -> AftertasteRecord {
        AftertasteRecord(
            title: TitleSnapshot(title),
            watchedAt: watchedAt,
            initial: initial,
            followUp: nil,
            followUpDue: followUpDue(after: watchedAt, calendar: calendar),
            reminderScheduled: false,
            followUpDismissed: false
        )
    }

    static func isFollowUpReady(_ record: AftertasteRecord, now: Date) -> Bool {
        record.followUp == nil && !record.followUpDismissed && now >= record.followUpDue
    }

    static func measures(_ record: AftertasteRecord) -> AftertasteMeasures {
        let initial = record.initial
        let followUp = record.followUp
        return AftertasteMeasures(
            initialEnjoyment: mean([initial.entertaining.map(scale), initial.satisfying.map(scale)]),
            emotionalImpact: initial.invested.map(scale),
            lastingImpact: followUp.flatMap { mean([$0.thoughtAbout?.score, $0.opinion?.score, $0.recommendNow?.score]) },
            memorability: followUp?.memorable.map(scale),
            // The latest answer about rewatching wins.
            rewatchInterest: followUp?.watchAgainNow?.score ?? initial.watchAgain?.score
        )
    }

    static func collections(_ records: [AftertasteRecord], favoriteGenres: [Genre]) -> [AftertasteCollection] {
        let measured = records.map { ($0, measures($0)) }
        let favorites = Set(favoriteGenres)
        func collection(_ kind: AftertasteCollection.Kind, where include: (AftertasteRecord, AftertasteMeasures) -> Bool, by key: (AftertasteMeasures) -> Double?) -> AftertasteCollection {
            let records = measured
                .filter { include($0.0, $0.1) }
                .sorted { (key($0.1) ?? 0, $0.0.watchedAt) > (key($1.1) ?? 0, $1.0.watchedAt) }
                .map(\.0)
            return AftertasteCollection(kind: kind, records: records)
        }

        return [
            // Kept thinking about it a week later, and the overall lasting impact is high.
            collection(.stayedWithYou, where: { record, measures in
                (record.followUp?.thoughtAbout?.score ?? 0) >= 2.0 / 3 && (measures.lastingImpact ?? 0) >= 0.7
            }, by: \.lastingImpact),
            collection(.appreciatedMore, where: { record, _ in
                guard let followUp = record.followUp else { return false }
                if followUp.opinion == .improved { return true }
                if let now = followUp.recommendNow, let then = record.initial.recommend { return now.score > then.score }
                return false
            }, by: \.lastingImpact),
            collection(.mostMemorable, where: { ($1.memorability ?? 0) >= 0.75 }, by: \.memorability),
            collection(.mostRewatchable, where: { $1.rewatchInterest == 1 }, by: \.initialEnjoyment),
            collection(.unexpectedFavorites, where: { record, measures in
                (measures.initialEnjoyment ?? 0) >= 0.75
                    && !record.title.genres.isEmpty
                    && favorites.isDisjoint(with: record.title.genres)
            }, by: \.initialEnjoyment),
        ]
        .filter { !$0.records.isEmpty }
    }

    static func reminderID(for id: MediaID) -> String { "aftertaste.\(id.description)" }

    /// A 1–5 answer as 0–1.
    private static func scale(_ value: Int) -> Double { Double(min(max(value, 1), 5) - 1) / 4 }

    private static func mean(_ values: [Double?]) -> Double? {
        let present = values.compactMap { $0 }
        return present.isEmpty ? nil : present.reduce(0, +) / Double(present.count)
    }
}
