import ConcurrencyExtras
import Foundation

/// Tells a screen whether what it just loaded includes copies kept from before, because the
/// catalog couldn't be reached.
///
/// Screens load through several layers (feed builder, adapter, transport, cache). Rather than pass
/// this through each one, the cache notes it on the task doing the loading.
enum SavedCopies {
    @TaskLocal private static var isUsed: LockIsolated<Bool>?

    /// Does the work and says whether any of it was answered with a saved copy.
    static func tracking<Value: Sendable>(
        _ work: @Sendable () async throws -> Value
    ) async rethrows -> (value: Value, usedSavedCopy: Bool) {
        let used = LockIsolated(false)
        let value = try await $isUsed.withValue(used) { try await work() }
        return (value, used.value)
    }

    /// Notes that a saved copy stood in for an answer that couldn't be fetched.
    static func noteUse() {
        isUsed?.setValue(true)
    }
}
