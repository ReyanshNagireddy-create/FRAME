import CryptoKit
import Foundation

/// Catalog responses, kept in memory and on disk, with in-flight request coalescing.
///
/// Identical requests made at the same moment (Discover rows, a detail page opened twice) share
/// one network call. A response is reused without asking again until its time-to-live passes,
/// including after a relaunch. When it's out of date and the catalog can't be reached, the saved
/// copy is used instead (and noted, see `SavedCopies`), so everything seen recently still opens
/// offline. Saved copies are kept for two weeks at most, far inside the provider's six-month limit.
actor ResponseCache {
    private struct Entry {
        let data: Data
        let stored: Date
    }

    /// How long a saved response may stand in for one that can't be fetched.
    static let keepFor: TimeInterval = 14 * 86_400

    private var entries: [String: Entry] = [:]
    private var recency: [String] = []
    private var inFlight: [String: Task<Data, Error>] = [:]
    private let capacity: Int
    private let directory: URL?
    private let diskLimit: Int
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - capacity: Responses kept in memory.
    ///   - directory: Where responses are kept between launches; `nil` keeps them in memory only.
    ///   - diskLimit: Bytes kept on disk after `prune()`.
    init(
        capacity: Int = 400,
        directory: URL? = nil,
        diskLimit: Int = 40 * 1024 * 1024,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.capacity = capacity
        self.directory = directory
        self.diskLimit = diskLimit
        self.now = now
    }

    /// - Parameters:
    ///   - key: What identifies the request.
    ///   - fallbackKey: A second name to save the response under, shared with requests that are as
    ///     good as this one when nothing can be fetched.
    ///   - persists: Whether the response may be kept on disk.
    func data(
        for key: String,
        fallbackKey: String? = nil,
        ttl: TimeInterval,
        persists: Bool = true,
        load: @escaping @Sendable () async throws -> Data
    ) async throws -> Data {
        let saved = entry(for: key)
        if let saved, now().timeIntervalSince(saved.stored) < ttl {
            touch(key)
            return saved.data
        }
        do {
            if let task = inFlight[key] {
                return try await task.value
            }
            let task = Task { try await load() }
            inFlight[key] = task
            defer { inFlight[key] = nil }
            let data = try await task.value
            store(data, for: key, persists: persists)
            if let fallbackKey { store(data, for: fallbackKey, persists: persists) }
            return data
        } catch let error as BackendError where error.allowsSavedCopy {
            let copies = [saved, fallbackKey.flatMap(entry(for:))].compactMap { $0 }
            guard let copy = copies.first(where: { now().timeIntervalSince($0.stored) < Self.keepFor }) else { throw error }
            SavedCopies.noteUse()
            return copy.data
        }
    }

    /// Deletes responses that are too old, then the oldest ones past `diskLimit`.
    func prune() {
        guard let directory else { return }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        var kept: [(url: URL, stored: Date, size: Int)] = []
        for url in files {
            guard let values = try? url.resourceValues(forKeys: keys), let stored = values.contentModificationDate else { continue }
            if now().timeIntervalSince(stored) >= Self.keepFor {
                try? FileManager.default.removeItem(at: url)
            } else {
                kept.append((url, stored, values.fileSize ?? 0))
            }
        }
        var total = kept.reduce(0) { $0 + $1.size }
        for file in kept.sorted(by: { $0.stored < $1.stored }) {
            guard total > diskLimit else { break }
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    var count: Int { entries.count }

    private func entry(for key: String) -> Entry? {
        if let entry = entries[key] { return entry }
        guard let url = fileURL(for: key),
              let stored = (try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)))?[.modificationDate] as? Date,
              let data = try? Data(contentsOf: url)
        else { return nil }
        let entry = Entry(data: data, stored: stored)
        entries[key] = entry
        touch(key)
        evict()
        return entry
    }

    private func store(_ data: Data, for key: String, persists: Bool) {
        let entry = Entry(data: data, stored: now())
        entries[key] = entry
        touch(key)
        evict()
        guard persists, let directory, let url = fileURL(for: key) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: entry.stored], ofItemAtPath: url.path(percentEncoded: false))
    }

    private func fileURL(for key: String) -> URL? {
        directory?.appending(component: SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    private func evict() {
        while recency.count > capacity, let oldest = recency.first {
            recency.removeFirst()
            entries[oldest] = nil
        }
    }

    private func touch(_ key: String) {
        if let index = recency.firstIndex(of: key) {
            recency.remove(at: index)
        }
        recency.append(key)
    }
}

private extension BackendError {
    /// The catalog couldn't be reached or isn't answering; a refusal or "not found" is an answer.
    var allowsSavedCopy: Bool {
        switch self {
        case .offline, .rateLimited, .server, .invalidResponse: true
        case .notConfigured, .catalogNotConnected, .anonymousSignInDisabled, .signedOut, .unauthorized, .notFound: false
        }
    }
}
