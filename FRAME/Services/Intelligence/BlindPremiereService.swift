import Foundation

/// Blind Premiere's rules: keeping the title secret, choosing candidates, and the patterns in
/// the viewer's answers.
enum BlindPremiereService {
    static let minimumForInsights = 5
    static let minimumSynopsisLength = 40

    /// The synopsis with the film's own title (and each half of a two-part or numbered title)
    /// replaced by "this story", so the story can be read without giving the film away.
    static func conceal(_ names: [String], in synopsis: String) -> String {
        var hidden: [String] = []
        for name in names {
            let parts = [name] + name.components(separatedBy: CharacterSet(charactersIn: ":–—")).flatMap { part -> [String] in
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                let unnumbered = trimmed.replacingOccurrences(of: #"\s+(\d+|[IVX]+)$"#, with: "", options: .regularExpression)
                // "The Hunger Games" is given away by "the 50th Hunger Games".
                let bare = unnumbered.replacingOccurrences(of: #"^(The|A|An)\s+(?=\S+\s)"#, with: "", options: .regularExpression)
                return [trimmed, unnumbered, bare]
            }
            for part in parts where part.count > 1 && !hidden.contains(part) { hidden.append(part) }
        }
        var text = synopsis
        for name in hidden.sorted(by: { $0.count > $1.count }) {
            // A short one-word title ("Her", "Up") is also an ordinary word: only its written form
            // counts, and a very short one isn't taken from the start of a sentence. A longer one
            // ("Interstellar") gives the film away however it's written.
            let isDistinctive = name.contains(" ") || name.count >= 6
            let sentenceStart = name.count <= 3 ? #"(?<!^)(?<![.!?]\s)"# : ""
            let pattern = sentenceStart + #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: name) + #"(?![\p{L}\p{N}])"#
            text = text.replacingOccurrences(of: pattern, with: "this story", options: isDistinctive ? [.regularExpression, .caseInsensitive] : .regularExpression)
        }
        return text == synopsis ? text : capitalizingSentences(text)
    }

    /// Whether a film's own story says its title. Hiding the words reads awkwardly, so other films
    /// go first.
    static func givesItselfAway(_ title: Title) -> Bool {
        conceal([title.name, title.originalName].compactMap { $0 }, in: title.synopsis) != title.synopsis
    }

    static func card(for title: Title, details: TitleDetails?, now: Date) -> BlindCard {
        let full = details?.title ?? title
        let traits = MovieTraitService.traits(for: full, details: details, now: now)
        let rating = details?.certification.flatMap { $0.isEmpty ? nil : $0 }
        return BlindCard(
            title: full,
            details: details,
            story: conceal([full.name, full.originalName].compactMap { $0 }, in: full.synopsis),
            runtimeText: full.runtimeText,
            contentRating: rating.map { "Rated \($0) (US)" } ?? "No US content rating listed. Check before watching.",
            hasContentRating: rating != nil,
            experience: traits.dimensions
                .filter { $0.value.value >= 0.6 }
                .sorted { ($0.value.value, $1.key.title) > ($1.value.value, $0.key.title) }
                .prefix(3)
                .map(\.key.title),
            themes: traits.themes
                .sorted { ($0.value.confidence, $1.key.title) > ($1.value.confidence, $0.key.title) }
                .prefix(3)
                .map(\.key.title)
        )
    }

    /// Up to `count` films from the pools, skipping excluded ones, alternating pools so the
    /// session mixes familiar and unfamiliar territory.
    static func pick(from pools: [[Title]], excluding: Set<MediaID>, count: Int, using generator: inout some RandomNumberGenerator) -> [Title] {
        var seen = excluding
        var queues = pools.map { pool -> [Title] in
            let films = pool.filter { title in
                title.kind == .movie
                    && title.synopsis.count >= minimumSynopsisLength
                    && !title.genres.isEmpty
                    && title.artwork.poster != nil
                    && !excluding.contains(title.id)
            }
            .shuffled(using: &generator)
            return films.filter { !givesItselfAway($0) } + films.filter(givesItselfAway)
        }
        var picks: [Title] = []
        while picks.count < count, queues.contains(where: { !$0.isEmpty }) {
            for index in queues.indices where picks.count < count {
                while let next = queues[index].first {
                    queues[index].removeFirst()
                    if seen.insert(next.id).inserted {
                        picks.append(next)
                        break
                    }
                }
            }
        }
        return picks
    }

    static func insights(_ responses: [BlindPremiereResponse], favoriteGenres: [Genre]) -> BlindInsights? {
        guard responses.count >= minimumForInsights else { return nil }
        let favorites = Set(favoriteGenres)
        let wanted = responses.filter { $0.before == .wouldWatch }
        var counts: [Genre: Int] = [:]
        for response in wanted {
            for genre in response.title.genres where !favorites.contains(genre) { counts[genre, default: 0] += 1 }
        }
        let chosenGenres = Set(wanted.flatMap(\.title.genres))
        return BlindInsights(
            total: responses.count,
            changedMind: responses.filter(\.changedMind).count,
            warmedUp: responses.filter { $0.after.rank > $0.before.rank }.count,
            cooledOff: responses.filter { $0.after.rank < $0.before.rank }.count,
            unexpectedGenres: counts
                .map { BlindInsights.GenreCount(genre: $0.key, count: $0.value) }
                .sorted { ($0.count, $1.genre.displayName) > ($1.count, $0.genre.displayName) },
            favoriteGenresNotChosen: wanted.isEmpty ? [] : favoriteGenres.filter { !chosenGenres.contains($0) }
        )
    }

    /// Capitalizes the first letter of each sentence (after a replacement put a lowercase word there).
    private static func capitalizingSentences(_ text: String) -> String {
        var result = ""
        var startOfSentence = true
        for character in text {
            if startOfSentence, character.isLetter {
                result += character.uppercased()
                startOfSentence = false
            } else {
                result.append(character)
                if character.isLetter || character.isNumber { startOfSentence = false }
            }
            if ".!?".contains(character) { startOfSentence = true }
        }
        return result
    }
}
