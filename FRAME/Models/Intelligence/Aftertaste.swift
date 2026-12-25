import Foundation

/// Yes / maybe / no answers.
enum Answer3: String, Codable, Hashable, Sendable, CaseIterable {
    case yes
    case maybe
    case no

    var title: String {
        switch self {
        case .yes: "Yes"
        case .maybe: "Maybe"
        case .no: "No"
        }
    }

    var score: Double {
        switch self {
        case .yes: 1
        case .maybe: 0.5
        case .no: 0
        }
    }
}

enum ThoughtFrequency: String, Codable, Hashable, Sendable, CaseIterable {
    case often
    case sometimes
    case rarely
    case never

    var title: String {
        switch self {
        case .often: "Often"
        case .sometimes: "Sometimes"
        case .rarely: "Rarely"
        case .never: "Not at all"
        }
    }

    var score: Double {
        switch self {
        case .often: 1
        case .sometimes: 2.0 / 3
        case .rarely: 1.0 / 3
        case .never: 0
        }
    }
}

enum OpinionChange: String, Codable, Hashable, Sendable, CaseIterable {
    case improved
    case same
    case declined

    var title: String {
        switch self {
        case .improved: "It's grown on me"
        case .same: "About the same"
        case .declined: "It's faded"
        }
    }

    var score: Double {
        switch self {
        case .improved: 1
        case .same: 0.5
        case .declined: 0
        }
    }
}

/// Right after watching. Every answer is optional; an unanswered question stays empty.
struct AftertasteInitial: Equatable, Codable, Sendable {
    /// 1–5.
    var entertaining: Int?
    /// 1–5.
    var invested: Int?
    /// 1–5.
    var satisfying: Int?
    var watchAgain: Answer3?
    var recommend: Answer3?
    var answeredAt: Date

    var isEmpty: Bool {
        entertaining == nil && invested == nil && satisfying == nil && watchAgain == nil && recommend == nil
    }
}

/// A week later. Every answer is optional.
struct AftertasteFollowUp: Equatable, Codable, Sendable {
    var thoughtAbout: ThoughtFrequency?
    var opinion: OpinionChange?
    var recommendNow: Answer3?
    var watchAgainNow: Answer3?
    /// 1–5.
    var memorable: Int?
    var answeredAt: Date

    var isEmpty: Bool {
        thoughtAbout == nil && opinion == nil && recommendNow == nil && watchAgainNow == nil && memorable == nil
    }
}

/// One film's aftertaste: what the viewer said right after, and a week later.
struct AftertasteRecord: Identifiable, Equatable, Codable, Sendable {
    var id: MediaID { title.id }
    var title: TitleSnapshot
    var watchedAt: Date
    var initial: AftertasteInitial
    var followUp: AftertasteFollowUp?
    /// When the follow-up opens (and its reminder fires, if the viewer wants one).
    var followUpDue: Date
    var reminderScheduled: Bool
    /// The viewer chose to skip the follow-up.
    var followUpDismissed: Bool
}

/// The five things Aftertaste measures, each 0–1, or nil when the viewer didn't answer.
struct AftertasteMeasures: Equatable, Sendable {
    var initialEnjoyment: Double?
    var emotionalImpact: Double?
    var lastingImpact: Double?
    var memorability: Double?
    var rewatchInterest: Double?
}

/// A personal collection built from the viewer's own answers.
struct AftertasteCollection: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case stayedWithYou
        case appreciatedMore
        case mostMemorable
        case mostRewatchable
        case unexpectedFavorites
    }

    var id: Kind { kind }
    var kind: Kind
    var records: [AftertasteRecord]

    var title: String {
        switch kind {
        case .stayedWithYou: "Movies That Stayed With You"
        case .appreciatedMore: "Movies You Appreciated More Over Time"
        case .mostMemorable: "Most Memorable Experiences"
        case .mostRewatchable: "Most Rewatchable Movies"
        case .unexpectedFavorites: "Unexpected Favorites"
        }
    }

    var subtitle: String {
        switch kind {
        case .stayedWithYou: "You kept thinking about these a week later."
        case .appreciatedMore: "They grew on you after the credits."
        case .mostMemorable: "The ones you rated most memorable."
        case .mostRewatchable: "You said you'd watch these again."
        case .unexpectedFavorites: "Loved right after watching, from outside your favorite genres."
        }
    }
}
