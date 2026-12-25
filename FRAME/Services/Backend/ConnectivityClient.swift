import ComposableArchitecture
import Foundation
import Network

/// Whether the device has a network path, as it changes. The first value is the current state.
@DependencyClient
struct ConnectivityClient: Sendable {
    var updates: @Sendable () -> AsyncStream<Bool> = { .finished }
}

extension ConnectivityClient: DependencyKey {
    static let liveValue = ConnectivityClient(
        updates: {
            AsyncStream { continuation in
                let monitor = NWPathMonitor()
                monitor.pathUpdateHandler = { path in continuation.yield(path.status != .unsatisfied) }
                continuation.onTermination = { _ in monitor.cancel() }
                monitor.start(queue: DispatchQueue(label: "app.frame.connectivity"))
            }
        }
    )
    static let testValue = ConnectivityClient(updates: { .finished })
    static let previewValue = testValue
}

extension DependencyValues {
    var connectivity: ConnectivityClient {
        get { self[ConnectivityClient.self] }
        set { self[ConnectivityClient.self] = newValue }
    }
}
