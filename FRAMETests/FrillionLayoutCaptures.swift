import ComposableArchitecture
import SwiftUI
import XCTest

@testable import FRAME

/// Pictures of the real fourth tab at sizes this Mac has no running device for. Each run plays the
/// shipped game inside a window of that size, on in-memory storage, and writes PNGs for a person to
/// look at. Skipped unless asked for:
///
///     TEST_RUNNER_FRILLION_CAPTURES=/tmp/captures xcodebuild test ... -only-testing:FRAMETests/FrillionLayoutCaptures
@MainActor
final class FrillionLayoutCaptures: XCTestCase {
    func testNarrowPhone() async throws { try await capture("375x667", CGSize(width: 375, height: 667), top: 20, bottom: 0) }
    func testNarrowPhoneLargestType() async throws { try await capture("375x667-ax5", CGSize(width: 375, height: 667), top: 20, bottom: 0, type: .accessibilityExtraExtraExtraLarge) }
    func testLargePhone() async throws { try await capture("428x926", CGSize(width: 428, height: 926), top: 47, bottom: 34) }
    func testLargePhoneLargestType() async throws { try await capture("428x926-ax5", CGSize(width: 428, height: 926), top: 47, bottom: 34, type: .accessibilityExtraExtraExtraLarge) }

    /// Sampled in the middle of each transition, where travel would show.
    func testReducedMotion() async throws { try await capture("402x874-reduced", CGSize(width: 402, height: 874), top: 62, bottom: 34, reduced: true) }

    private func capture(_ name: String, _ size: CGSize, top: CGFloat, bottom: CGFloat, type: UIContentSizeCategory = .large, reduced: Bool = false) async throws {
        guard let folder = ProcessInfo.processInfo.environment["FRILLION_CAPTURES"] else { throw XCTSkip("Set FRILLION_CAPTURES to a folder to take pictures") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let seconds = LockIsolated(1_000.0), clock = TestClock()
        let defaults = UserDefaults.inMemory
        let files = FileStorage.inMemory
        let store = withDependencies {
            $0.defaultFileStorage = files
            $0.defaultAppStorage = defaults
        } operation: {
            Store(initialState: AppFeature.State(selectedTab: .frillion)) { AppFeature() } withDependencies: {
                $0.defaultFileStorage = files
                $0.defaultAppStorage = defaults
                $0.catalogClient = .sample
                $0.recommendationClient = .liveValue
                $0.calendar = .current
                $0.continuousClock = clock
                $0.monotonicTime = MonotonicTime { seconds.value }
                $0.date = DateGenerator { Date(timeIntervalSince1970: 1_797_868_800) }
                $0.cluePacks = CluePackClient { .bundled }
            }
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.traitOverrides.preferredContentSizeCategory = type
        let host = UIHostingController(rootView: AppView(store: store).environment(\.scenePhase, .active).environment(\._accessibilityReduceMotion, reduced))
        window.rootViewController = host
        window.windowLevel = .alert
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        host.additionalSafeAreaInsets = UIEdgeInsets(top: top - host.view.safeAreaInsets.top, left: 0, bottom: bottom - host.view.safeAreaInsets.bottom, right: 0)
        defer { window.isHidden = true }

        func game(_ action: FrillionFeature.Action) { store.send(.frillion(action)) }
        func shoot(_ step: String, after wait: Double) async throws {
            try await Task.sleep(for: .seconds(wait))
            let picture = UIGraphicsImageRenderer(size: size).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try XCTUnwrap(picture.pngData()).write(to: URL(fileURLWithPath: "\(folder)/\(name)-\(step).png"))
        }
        func title() -> String { store.frillion.reel?.current.flatMap { CluePackLibrary.bundled.pack($0.movieID)?.title } ?? "" }

        func checkOpening() { XCTAssertEqual(store.frillion.phase, .opening, "The day's first visit opens the curtains") }
        if reduced {
            // This opening lasts 0.9 s, so it can be over by the last picture.
            for i in 1...6 {
                try await shoot("0-opening-\(i)", after: 0.12)
                if i == 1 { checkOpening() }
            }
        } else {
            try await Task.sleep(for: .seconds(1.5))
            checkOpening()
        }
        game(.openingFinished)
        try await shoot("1-landing", after: 3.2)
        game(.playTapped)
        try await shoot("2-clue", after: 2)
        seconds.withValue { $0 += 30 }
        await clock.advance(by: .seconds(30))
        XCTAssertEqual(store.frillion.reel?.isHintShown, true)
        if reduced { for i in 1...3 { try await shoot("2-hint-\(i)", after: 0.1) } }
        game(.draftChanged("Half a title"))
        try await shoot("3-hint", after: 3.6)
        for film in 0..<7 {
            if film == 1 { for _ in 0..<2 { game(.nextClueTapped) } }
            game(.draftChanged(title()))
            game(.submitTapped)
            if reduced, film == 1 { for i in 1...4 { try await shoot("3-award-\(i)", after: 0.08) } }
            if film == 1 { try await shoot("4-award-65", after: 4.2) }
            game(.continueTapped)
        }
        try await shoot("5-report", after: 3)
        XCTAssertEqual(store.frillion.reel?.score, 665)
        game(.reviewChanged(store.frillion.reel?.rounds[1]))
        try await shoot("6-review", after: 1.2)
        game(.reviewChanged(nil))
        try await Task.sleep(for: .seconds(0.9))
        game(.sheetChanged(.archive))
        try await shoot("7-archive", after: 1.2)
        game(.sheetChanged(nil))
        try await Task.sleep(for: .seconds(0.9))
        game(.sheetChanged(.settings))
        try await shoot("8-settings", after: 1.2)
    }
}
