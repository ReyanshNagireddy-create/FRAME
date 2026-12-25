import Foundation

/// One playable film: five clues from oblique to obvious, a small free hint for each, and the
/// titles that count as right.
struct CluePack: Codable, Hashable, Identifiable, Sendable {
    /// TMDB movie id.
    var id: Int
    var title: String
    var year: Int
    /// Other accepted titles: original-language, regional and common short forms.
    var aliases: [String]
    var clues: [String]
    var hints: [String]
    var director: [String]
    var cast: [String]
    var genres: [String]
    /// ISO 639-1.
    var language: String
    /// Films sharing a series never share a reel.
    var series: String?
    /// How widely known, 1...3, from TMDB's vote count. An estimate of familiarity, nothing more.
    var reach: Int
    /// TMDB poster path, shown only after the film is resolved.
    var poster: String?

    var posterURL: URL? { poster.flatMap { URL(string: "https://image.tmdb.org/t/p/w500\($0)") } }
}

struct CluePackLibrary: Codable, Sendable {
    var version: Int
    var packs: [CluePack]

    /// The packs shipped with the app. The game never needs the network to play.
    static let bundled: CluePackLibrary = {
        guard let url = Bundle.main.url(forResource: "FrillionPacks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let library = try? JSONDecoder().decode(CluePackLibrary.self, from: data) else { return CluePackLibrary(version: 0, packs: []) }
        return CluePackLibrary(version: library.version, packs: library.packs.filter { CluePackValidator.problems(in: $0).isEmpty })
    }()

    func pack(_ id: Int) -> CluePack? { packs.first { $0.id == id } }
}

/// Checks a pack is complete and gives nothing away. Runs in tests over every shipped pack, and
/// when the library loads, so a broken pack is dropped rather than shown.
enum CluePackValidator {
    static func problems(in p: CluePack) -> [String] {
        var out: [String] = []
        if p.id <= 0 { out.append("no TMDB id") }
        if p.title.isEmpty || !(1900...2100).contains(p.year) { out.append("title or year missing") }
        if p.clues.count != 5 || p.clues.contains(where: { $0.trimmingCharacters(in: .whitespaces).count < 12 }) { out.append("needs five clues") }
        if p.hints.count != 5 || p.hints.contains(where: { $0.trimmingCharacters(in: .whitespaces).count < 6 }) { out.append("needs five hints") }
        if !(1...3).contains(p.reach) { out.append("reach out of range") }
        if p.director.isEmpty || p.cast.isEmpty || p.genres.isEmpty || p.language.count != 2 { out.append("credits missing") }
        let lines = p.clues + p.hints
        for line in lines where line.count > 230 { out.append("too long: \(line.prefix(30))") }
        // The title, or any distinctive word of it, must not appear.
        for name in [p.title] + p.aliases {
            let whole = AnswerMatcher.key(name)
            let words = name.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
            let telling = words.filter { $0.count >= 5 && !common.contains($0) }
            for line in lines {
                let text = line.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                let tokens = Set(text.split { !$0.isLetter && !$0.isNumber }.map(String.init))
                if whole.count >= 5, AnswerMatcher.key(line).contains(whole) { out.append("title in: \(line.prefix(40))") }
                for word in telling where tokens.contains(word) || tokens.contains(word + "s") { out.append("“\(word)” in: \(line.prefix(40))") }
            }
        }
        // No line repeats another.
        for i in lines.indices {
            for j in lines.indices where j > i {
                let a = tokens(lines[i]), b = tokens(lines[j])
                guard min(a.count, b.count) > 2 else { continue }
                if Double(a.intersection(b).count) / Double(min(a.count, b.count)) > 0.7 { out.append("repeats itself: \(lines[j].prefix(40))") }
            }
        }
        return out
    }

    static func duplicates(in library: CluePackLibrary) -> [Int] {
        Dictionary(grouping: library.packs, by: \.id).filter { $0.value.count > 1 }.map(\.key)
    }

    private static let common: Set<String> = ["about", "after", "before", "three", "seven", "eleven", "great", "first", "their", "there", "where", "which", "world", "night", "american", "black", "white", "green", "dream", "house", "story", "train", "silence"]

    private static func tokens(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 3 })
    }
}
