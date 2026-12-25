import SwiftUI
import UIKit

/// FRAME stays portrait, except on screens that ask for landscape (trailers, the virtual cinema).
@MainActor
enum OrientationLock {
    static var mask: UIInterfaceOrientationMask = .portrait

    static func allow(_ newMask: UIInterfaceOrientationMask) {
        guard newMask != mask else { return }
        mask = newMask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if newMask == .portrait {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

extension View {
    /// Lets the screen rotate to landscape while it's shown; portrait returns when it closes.
    func allowsLandscape() -> some View {
        onAppear { OrientationLock.allow(.allButUpsideDown) }
            .onDisappear { OrientationLock.allow(.portrait) }
    }
}
