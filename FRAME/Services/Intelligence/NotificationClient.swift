import ComposableArchitecture
import Foundation
import UserNotifications

/// Local notifications, asked for only when the viewer turns a reminder on.
@DependencyClient
struct NotificationClient: Sendable {
    /// Shows the system permission prompt the first time; afterwards returns the saved answer.
    var requestAuthorization: @Sendable () async -> Bool = { false }
    var schedule: @Sendable (_ id: String, _ title: String, _ body: String, _ date: Date) async throws -> Void
    var cancel: @Sendable (_ ids: [String]) async -> Void
}

extension NotificationClient: DependencyKey {
    static let liveValue = NotificationClient(
        requestAuthorization: {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: return true
            case .denied: return false
            case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            @unknown default: return false
            }
        },
        schedule: { id, title, body, date in
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        },
        cancel: { ids in
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        }
    )

    /// Tests and previews never schedule real notifications.
    static let testValue = NotificationClient(requestAuthorization: { false }, schedule: { _, _, _, _ in }, cancel: { _ in })
    static let previewValue = testValue
}

extension DependencyValues {
    var notificationClient: NotificationClient {
        get { self[NotificationClient.self] }
        set { self[NotificationClient.self] = newValue }
    }
}
