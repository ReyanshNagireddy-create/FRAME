import Foundation

/// What a profile's own choices say, reduced to what picking films needs.
struct ReelTaste: Equatable, Sendable {
    /// TMDB ids the viewer deliberately liked, saved or rated highly, with a weight.
    var liked: [Int: Double] = [:]
    var directors: Set<String> = []
    var actors: Set<String> = []
    var genres: Set<String> = []
    /// ISO 639-1 codes the viewer asked for.
    var languages: Set<String> = []
    /// Films rated poorly: never served.
    var excluded: Set<Int> = []
}

/// Chooses a day's seven films on the device. The same day, profile, library and history always
/// give the same reel.
enum ReelBuilder {
    static let count = 7
    static let window = 30

    /// SplitMix64 seeded from the day and profile. (Swift's own hashing changes every launch.)
    struct Generator: RandomNumberGenerator {
        private var state: UInt64

        init(_ seed: String) {
            state = seed.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x0000_0100_0000_01b3 }
        }

        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return z ^ (z >> 31)
        }

        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    }

    /// - Parameter history: Films served on earlier days, by day.
    static func films(day: String, profileID: String, library: [CluePack], taste: ReelTaste, history: [String: [Int]]) -> [Int] {
        var random = Generator("\(day)|\(profileID)|frillion")
        let today = FrillionCalendar.ordinal(day) ?? 0
        var lastSeen: [Int: Int] = [:]
        for (when, ids) in history where when != day {
            guard let d = FrillionCalendar.ordinal(when), d <= today else { continue }
            for id in ids { lastSeen[id] = max(lastSeen[id] ?? .min, d) }
        }
        let allowed = library.filter { !taste.excluded.contains($0.id) }.sorted { $0.id < $1.id }
        let source = allowed.count >= count ? allowed : library.sorted { $0.id < $1.id }
        func isFresh(_ p: CluePack) -> Bool { lastSeen[p.id].map { today - $0 >= window } ?? true }
        // Fresh films, then the longest-unseen ones only as needed.
        var pool = source.filter(isFresh)
        let resting = source.filter { !isFresh($0) }.sorted { (lastSeen[$0.id] ?? 0, $0.id) < (lastSeen[$1.id] ?? 0, $1.id) }
        func capacity(_ packs: [CluePack]) -> Int { Set(packs.map { $0.series ?? "film-\($0.id)" }).count }
        for p in resting where capacity(pool) < count { pool.append(p) }

        var jitter: [Int: Double] = [:]
        for p in source { jitter[p.id] = random.unit() }
        var chosen: [CluePack] = []
        func fits(_ p: CluePack, strict: Bool) -> Bool {
            guard !chosen.contains(where: { $0.id == p.id }) else { return false }
            if let series = p.series, chosen.contains(where: { $0.series == series }) { return false }
            return !strict || chosen.filter { !Set($0.director).isDisjoint(with: p.director) }.count < 2
        }
        func pick(_ score: (CluePack) -> Double?) {
            let ranked = pool.compactMap { p in fits(p, strict: true) ? score(p).map { (p, $0 + (jitter[p.id] ?? 0)) } : nil }
            if let best = ranked.max(by: { $0.1 < $1.1 }) { chosen.append(best.0) }
        }
        func connected(_ p: CluePack) -> Bool { !taste.directors.isDisjoint(with: p.director) || !taste.actors.isDisjoint(with: p.cast) }
        func affinity(_ p: CluePack) -> Double {
            (taste.liked[p.id] ?? 0) * 3 + Double(taste.genres.intersection(p.genres).count) * 0.35 + (taste.languages.contains(p.language) ? 0.8 : 0) + (connected(p) ? 0.5 : 0)
        }
        // Three familiar favourites or their relatives.
        for _ in 0..<3 { pick { p in affinity(p) > 0 ? affinity(p) + Double(p.reach) * 0.15 : nil } }
        // One through a favourite director or actor.
        pick { p in connected(p) ? 1 + (taste.liked[p.id] == nil ? 1 : 0) : nil }
        // One stretch: known, but outside the usual.
        pick { p in p.reach <= 2 && affinity(p) < 1 ? (p.language == "en" ? 0 : 0.6) : nil }
        // Mainstream picks fill the rest, spread across genres.
        while chosen.count < count {
            let before = chosen.count, genres = Set(chosen.flatMap(\.genres))
            pick { p in Double(p.reach) * 1.4 + (genres.isDisjoint(with: p.genres) ? 0.8 : 0) - (p.language != "en" && !taste.languages.contains(p.language) && chosen.contains { $0.language != "en" } ? 1.2 : 0) }
            if chosen.count == before { break }
        }
        // A tiny pool: allow a shared director before giving up.
        for p in pool where chosen.count < count && fits(p, strict: false) { chosen.append(p) }

        // Open on something widely known, then shuffle.
        var order = chosen.shuffled(using: &random)
        if let i = order.firstIndex(where: { $0.reach == 3 }) { order.swapAt(0, i) }
        return order.map(\.id)
    }
}
