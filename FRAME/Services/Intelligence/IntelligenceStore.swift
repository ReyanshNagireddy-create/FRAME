import ComposableArchitecture
import Foundation

/// The viewer's intelligence data, kept only on this iPhone, one folder per profile.
actor IntelligenceStore {
    static let defaultMaxEvents = 5_000
    static let defaultMaxTraits = 600
    /// Derived traits are rebuilt after this long, the same rule saved titles follow.
    static let traitLifetime: TimeInterval = 30 * 24 * 60 * 60

    nonisolated let root: URL
    let maxEvents: Int
    let maxTraits: Int

    init(
        root: URL = URL.applicationSupportDirectory.appending(component: "Intelligence"),
        maxEvents: Int = IntelligenceStore.defaultMaxEvents,
        maxTraits: Int = IntelligenceStore.defaultMaxTraits
    ) {
        self.root = root
        self.maxEvents = maxEvents
        self.maxTraits = maxTraits
    }

    private var eventCache: [IntelligenceProfile: [FeedbackEvent]] = [:]
    private var traitCache: [IntelligenceProfile: [MediaID: MovieTraits]] = [:]

    func events(_ profile: IntelligenceProfile) -> [FeedbackEvent] {
        if let cached = eventCache[profile] { return cached }
        let loaded = (try? read([FeedbackEvent].self, "feedback.json", profile)) ?? []
        eventCache[profile] = loaded
        return loaded
    }

    func record(_ event: FeedbackEvent, _ profile: IntelligenceProfile) throws {
        var all = events(profile)
        all.append(event)
        if all.count > maxEvents { all.removeFirst(all.count - maxEvents) }
        try write(all, "feedback.json", profile)
        eventCache[profile] = all
    }

    /// Cached traits that are still fresh at `now`.
    func traits(_ profile: IntelligenceProfile, now: Date) -> [MediaID: MovieTraits] {
        allTraits(profile).filter { now.timeIntervalSince($0.value.createdAt) <= Self.traitLifetime }
    }

    func storeTraits(_ traits: [MovieTraits], _ profile: IntelligenceProfile) throws {
        guard !traits.isEmpty else { return }
        var all = allTraits(profile)
        for item in traits { all[item.id] = item }
        if all.count > maxTraits {
            let kept = all.values.sorted { $0.createdAt > $1.createdAt }.prefix(maxTraits)
            all = Dictionary(uniqueKeysWithValues: kept.map { ($0.id, $0) })
        }
        try write(Array(all.values), "traits.json", profile)
        traitCache[profile] = all
    }

    /// Deletes everything FRAME learned for this profile.
    func reset(_ profile: IntelligenceProfile) throws {
        eventCache[profile] = nil
        traitCache[profile] = nil
        let folder = folder(for: profile)
        if FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: Records

    static let maxRecords = 2_000

    func predictions(_ profile: IntelligenceProfile) -> [PredictionRecord] {
        (try? read([PredictionRecord].self, "predictions.json", profile)) ?? []
    }

    /// Adds the prediction, or replaces the one for the same title.
    func savePrediction(_ record: PredictionRecord, _ profile: IntelligenceProfile) throws {
        try write(upserting(record, into: predictions(profile)), "predictions.json", profile)
    }

    func aftertaste(_ profile: IntelligenceProfile) -> [AftertasteRecord] {
        (try? read([AftertasteRecord].self, "aftertaste.json", profile)) ?? []
    }

    func saveAftertaste(_ record: AftertasteRecord, _ profile: IntelligenceProfile) throws {
        try write(upserting(record, into: aftertaste(profile)), "aftertaste.json", profile)
    }

    func blindResponses(_ profile: IntelligenceProfile) -> [BlindPremiereResponse] {
        (try? read([BlindPremiereResponse].self, "blind-premiere.json", profile)) ?? []
    }

    func saveBlindResponse(_ response: BlindPremiereResponse, _ profile: IntelligenceProfile) throws {
        try write(upserting(response, into: blindResponses(profile)), "blind-premiere.json", profile)
    }

    func settings(_ profile: IntelligenceProfile) -> IntelligenceSettings {
        (try? read(IntelligenceSettings.self, "settings.json", profile)) ?? IntelligenceSettings()
    }

    func saveSettings(_ settings: IntelligenceSettings, _ profile: IntelligenceProfile) throws {
        try write(settings, "settings.json", profile)
    }

    /// Replaces the item with the same id, or appends it; keeps the newest `maxRecords`.
    private func upserting<Item: Identifiable>(_ item: Item, into items: [Item]) -> [Item] {
        var items = items
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        if items.count > Self.maxRecords { items.removeFirst(items.count - Self.maxRecords) }
        return items
    }

    // MARK: Files

    private func allTraits(_ profile: IntelligenceProfile) -> [MediaID: MovieTraits] {
        if let cached = traitCache[profile] { return cached }
        let loaded = (try? read([MovieTraits].self, "traits.json", profile)) ?? []
        let byID = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { $0.createdAt >= $1.createdAt ? $0 : $1 })
        traitCache[profile] = byID
        return byID
    }

    private func folder(for profile: IntelligenceProfile) -> URL {
        // Profile ids are generated, but keep the folder name safe whatever they contain.
        let safe = String(profile.id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
        return root.appending(component: safe.isEmpty ? "_" : safe, directoryHint: .isDirectory)
    }

    private func read<Value: Decodable>(_ type: Value.Type, _ name: String, _ profile: IntelligenceProfile) throws -> Value? {
        let url = folder(for: profile).appending(component: name)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    private func write<Value: Encodable>(_ value: Value, _ name: String, _ profile: IntelligenceProfile) throws {
        let folder = folder(for: profile)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: folder.appending(component: name), options: .atomic)
    }
}

@DependencyClient
struct IntelligenceClient: Sendable {
    var events: @Sendable (_ profile: IntelligenceProfile) async -> [FeedbackEvent] = { _ in [] }
    var record: @Sendable (_ event: FeedbackEvent, _ profile: IntelligenceProfile) async throws -> Void
    var traits: @Sendable (_ profile: IntelligenceProfile, _ now: Date) async -> [MediaID: MovieTraits] = { _, _ in [:] }
    var storeTraits: @Sendable (_ traits: [MovieTraits], _ profile: IntelligenceProfile) async throws -> Void
    var reset: @Sendable (_ profile: IntelligenceProfile) async throws -> Void
    var predictions: @Sendable (_ profile: IntelligenceProfile) async -> [PredictionRecord] = { _ in [] }
    var savePrediction: @Sendable (_ record: PredictionRecord, _ profile: IntelligenceProfile) async throws -> Void
    var aftertaste: @Sendable (_ profile: IntelligenceProfile) async -> [AftertasteRecord] = { _ in [] }
    var saveAftertaste: @Sendable (_ record: AftertasteRecord, _ profile: IntelligenceProfile) async throws -> Void
    var blindResponses: @Sendable (_ profile: IntelligenceProfile) async -> [BlindPremiereResponse] = { _ in [] }
    var saveBlindResponse: @Sendable (_ response: BlindPremiereResponse, _ profile: IntelligenceProfile) async throws -> Void
    var settings: @Sendable (_ profile: IntelligenceProfile) async -> IntelligenceSettings = { _ in IntelligenceSettings() }
    var saveSettings: @Sendable (_ settings: IntelligenceSettings, _ profile: IntelligenceProfile) async throws -> Void
}

extension IntelligenceClient {
    static func store(_ store: IntelligenceStore) -> IntelligenceClient {
        IntelligenceClient(
            events: { await store.events($0) },
            record: { try await store.record($0, $1) },
            traits: { await store.traits($0, now: $1) },
            storeTraits: { try await store.storeTraits($0, $1) },
            reset: { try await store.reset($0) },
            predictions: { await store.predictions($0) },
            savePrediction: { try await store.savePrediction($0, $1) },
            aftertaste: { await store.aftertaste($0) },
            saveAftertaste: { try await store.saveAftertaste($0, $1) },
            blindResponses: { await store.blindResponses($0) },
            saveBlindResponse: { try await store.saveBlindResponse($0, $1) },
            settings: { await store.settings($0) },
            saveSettings: { try await store.saveSettings($0, $1) }
        )
    }
}

extension IntelligenceClient: DependencyKey {
    static let liveValue = IntelligenceClient.store(IntelligenceStore())
    static let previewValue = IntelligenceClient.store(IntelligenceStore(root: URL.temporaryDirectory.appending(component: "FRAMEPreviewIntelligence-\(UUID().uuidString)")))
    /// A throwaway store, so screens that record feedback work in tests without setup.
    static let testValue = IntelligenceClient.store(IntelligenceStore(root: URL.temporaryDirectory.appending(component: "FRAMETestIntelligence-\(UUID().uuidString)")))
}

extension DependencyValues {
    var intelligenceClient: IntelligenceClient {
        get { self[IntelligenceClient.self] }
        set { self[IntelligenceClient.self] = newValue }
    }
}
