import Foundation

/// A film's theatrical opening, from the catalog's regional release listing. It says when the film
/// opened or opens; it never claims a film is still showing somewhere.
enum TheatricalStatus: Equatable, Sendable {
    /// Opened recently, on the date.
    case opened(Date)
    /// Opens on the date.
    case opening(Date)
    /// No theatrical release listed for the region, or it was a while ago.
    case unlisted

    /// A release counts as recent for this many days.
    static let recentDays = 75

    static func status(for release: Date?, now: Date, calendar: Calendar = .current) -> TheatricalStatus {
        guard let release else { return .unlisted }
        let today = calendar.startOfDay(for: now)
        let releaseDay = calendar.startOfDay(for: release)
        if releaseDay > today { return .opening(releaseDay) }
        let age = calendar.dateComponents([.day], from: releaseDay, to: today).day ?? .max
        return age <= recentDays ? .opened(releaseDay) : .unlisted
    }
}
