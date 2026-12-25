import ComposableArchitecture
import Kingfisher
import SwiftUI

@main
struct FRAMEApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Self.configureImageCache()
    }

    /// Official artwork stays cached in memory and on disk, so rows scroll and pages reopen without
    /// downloading the same posters again. TMDB image URLs never change for a given file.
    private static func configureImageCache() {
        let cache = ImageCache.default
        cache.memoryStorage.config.totalCostLimit = 150 * 1024 * 1024
        cache.memoryStorage.config.countLimit = 400
        cache.diskStorage.config.sizeLimit = 500 * 1024 * 1024
        cache.diskStorage.config.expiration = .days(30)
    }

    @MainActor static let store = Store(initialState: AppFeature.State()) {
        AppFeature()
    }

    var body: some Scene {
        WindowGroup {
            if isRunningTests {
                // Unit and snapshot tests host the app; keep the scene inert.
                Color.clear
            } else {
                AppView(store: Self.store)
            }
        }
    }

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}
