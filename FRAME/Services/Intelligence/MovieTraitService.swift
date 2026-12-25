import Foundation
import NaturalLanguage

/// Builds `MovieTraits` from catalog data. Pure and deterministic: the same inputs always give the
/// same traits, so they can be cached, compared and tested.
enum MovieTraitService {
    static let algorithm = "traits-1"

    static func traits(
        for title: Title,
        details: TitleDetails? = nil,
        keywords: [String] = [],
        corrections: [ExperienceDimension: Double] = [:],
        now: Date
    ) -> MovieTraits {
        let crew = details?.crew ?? []
        func crewNames(_ jobs: Set<String>) -> [String] {
            unique(crew.filter { jobs.contains($0.job) }.map(\.person.name))
        }

        var directors = title.directors
        if directors.isEmpty { directors = crewNames(["Director"]) }
        if directors.isEmpty, let creators = details?.creators { directors = creators.map(\.name) }
        let billed = details?.cast.map(\.person.name) ?? []

        var dimensions = dimensionEstimates(genres: title.genres, now: now)
        for (dimension, value) in corrections {
            dimensions[dimension] = Estimate(
                value: min(max(value, 0), 1), source: .userFeedback, confidence: 0.95, createdAt: now,
                algorithm: algorithm, evidence: ["You set this"]
            )
        }

        return MovieTraits(
            id: title.id,
            name: title.name,
            genres: title.genres,
            directors: directors,
            cast: Array((billed.isEmpty ? title.cast : billed).prefix(5)),
            writers: crewNames(["Screenplay", "Writer", "Story", "Teleplay", "Novel"]),
            composer: title.composer ?? crewNames(["Original Music Composer", "Music", "Composer"]).first,
            cinematographer: title.cinematographer ?? crewNames(["Director of Photography", "Cinematography"]).first,
            runtimeMinutes: title.runtimeMinutes,
            year: title.year,
            languageCode: title.originalLanguageCode,
            certification: details?.certification,
            keywords: keywords,
            dimensions: dimensions,
            themes: themes(synopsis: title.synopsis, keywords: keywords, now: now),
            createdAt: now,
            algorithm: algorithm,
            hasDetails: details != nil
        )
    }

    // MARK: Experience dimensions

    /// FRAME's genre table: what a genre usually implies about the experience. Editorial and
    /// coarse, so estimates built from it carry low confidence and name the genres they came from.
    /// A genre that implies nothing about a dimension leaves it out.
    static let genreTable: [Genre: [ExperienceDimension: Double]] = [
        .action: [.action: 0.85, .pacing: 0.75, .spectacle: 0.7, .suspense: 0.55],
        .adventure: [.spectacle: 0.7, .action: 0.6, .pacing: 0.6],
        .animation: [.spectacle: 0.6, .humor: 0.5],
        .comedy: [.humor: 0.85, .darkness: 0.2, .pacing: 0.6],
        .crime: [.suspense: 0.65, .darkness: 0.7, .complexity: 0.55, .dialogue: 0.6],
        .documentary: [.dialogue: 0.6, .complexity: 0.5, .action: 0.15],
        .drama: [.emotion: 0.75, .dialogue: 0.7, .pacing: 0.4],
        .family: [.humor: 0.55, .darkness: 0.15, .emotion: 0.5],
        .fantasy: [.spectacle: 0.75, .mystery: 0.45],
        .history: [.dialogue: 0.6, .emotion: 0.6, .pacing: 0.4, .complexity: 0.55],
        .horror: [.suspense: 0.85, .darkness: 0.85],
        .music: [.emotion: 0.6, .humor: 0.4],
        .mystery: [.mystery: 0.9, .suspense: 0.7, .complexity: 0.65],
        .romance: [.emotion: 0.75, .humor: 0.4],
        .scienceFiction: [.spectacle: 0.7, .complexity: 0.65, .mystery: 0.5],
        .thriller: [.suspense: 0.85, .pacing: 0.7, .darkness: 0.6],
        .war: [.action: 0.7, .emotion: 0.75, .darkness: 0.75, .spectacle: 0.6],
        .western: [.action: 0.55, .pacing: 0.45, .darkness: 0.5],
        .kids: [.humor: 0.6, .darkness: 0.1],
    ]

    static func dimensionEstimates(genres: [Genre], now: Date) -> [ExperienceDimension: Estimate] {
        var estimates: [ExperienceDimension: Estimate] = [:]
        for dimension in ExperienceDimension.allCases {
            let sources = genres.compactMap { genre in genreTable[genre]?[dimension].map { (genre, $0) } }
            guard !sources.isEmpty else { continue }
            let value = sources.map(\.1).reduce(0, +) / Double(sources.count)
            estimates[dimension] = Estimate(
                value: value,
                source: .algorithmicEstimate,
                // A genre is weak evidence; agreeing genres are a little stronger.
                confidence: min(0.45, 0.3 + 0.05 * Double(sources.count - 1)),
                createdAt: now,
                algorithm: algorithm,
                evidence: sources.map { "Genre: \($0.0.displayName) (TMDB)" } + ["Rule: FRAME's genre table"]
            )
        }
        return estimates
    }

    // MARK: Themes

    static func themes(
        synopsis: String,
        keywords: [String],
        dictionary: ThemeDictionary = .standard,
        now: Date
    ) -> [StoryTheme: Estimate] {
        let tokens = Self.tokens(in: synopsis)
        let surfaceText = " " + tokens.map(\.surface).joined(separator: " ") + " "
        let lemmaText = " " + tokens.map(\.lemma).joined(separator: " ") + " "
        let loweredKeywords = keywords.map { $0.lowercased() }

        var result: [StoryTheme: Estimate] = [:]
        for theme in StoryTheme.allCases {
            guard let terms = dictionary.terms[theme] else { continue }
            var words: [String] = []
            var matchedKeywords: [String] = []
            for term in terms {
                if term.contains(" ") {
                    let phrase = " \(term) "
                    let lemmaPhrase = " " + Self.tokens(in: term).map(\.lemma).joined(separator: " ") + " "
                    if surfaceText.contains(phrase) || lemmaText.contains(lemmaPhrase) { words.append(term) }
                } else {
                    words += tokens.filter { $0.surface == term || $0.lemma == term }.map(\.surface)
                }
                matchedKeywords += loweredKeywords.filter { $0 == term || $0.split(separator: " ").contains(Substring(term)) }
            }
            words = unique(words)
            matchedKeywords = unique(matchedKeywords)
            guard !words.isEmpty || !matchedKeywords.isEmpty else { continue }

            var evidence: [String] = []
            if !matchedKeywords.isEmpty {
                evidence.append("TMDB keyword " + matchedKeywords.map { "“\($0)”" }.joined(separator: ", "))
            }
            if !words.isEmpty {
                evidence.append("Synopsis mentions " + words.prefix(4).map { "“\($0)”" }.joined(separator: ", "))
            }
            let confidence = matchedKeywords.isEmpty ? (words.count > 1 ? 0.5 : 0.35) : 0.7
            result[theme] = Estimate(
                value: 1, source: .algorithmicEstimate, confidence: confidence, createdAt: now,
                algorithm: algorithm, evidence: evidence
            )
        }
        return result
    }

    /// Lowercased words with their lemmas ("survives" → "survive"), on device.
    private static func tokens(in text: String) -> [(surface: String, lemma: String)] {
        guard !text.isEmpty else { return [] }
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        tagger.setLanguage(.english, range: text.startIndex..<text.endIndex)
        var tokens: [(surface: String, lemma: String)] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma, options: [.omitPunctuation, .omitWhitespace]) { tag, range in
            let surface = text[range].lowercased()
            tokens.append((surface, tag?.rawValue.lowercased() ?? surface))
            return true
        }
        return tokens
    }
}

private func unique(_ values: [String]) -> [String] {
    var seen = Set<String>()
    return values.filter { seen.insert($0).inserted }
}

/// The words that signal each story theme. Configurable so it can grow without code changes.
/// Single words match a synopsis word or its lemma; phrases match whole.
struct ThemeDictionary: Sendable {
    var terms: [StoryTheme: [String]]

    static let standard = ThemeDictionary(terms: [
        .survival: ["survive", "survival", "survivor", "stranded", "wilderness", "shipwreck", "castaway", "stay alive"],
        .competition: ["compete", "competition", "competitor", "rival", "rivalry", "championship", "tournament", "contest", "league"],
        .sacrifice: ["sacrifice", "selfless", "martyr", "give up everything"],
        .isolation: ["alone", "isolated", "isolation", "solitary", "lonely", "loneliness", "stranded", "remote", "cut off"],
        .determination: ["determined", "relentless", "obsessed", "obsession", "ambition", "ambitious", "perseverance", "driven"],
        .triumph: ["underdog", "triumph", "overcome", "victory", "comeback", "against all odds"],
        .problemSolving: ["solve", "solution", "puzzle", "riddle", "genius", "decode", "decipher", "mathematician", "engineer", "impossible", "find a way"],
        .exploration: ["explore", "exploration", "explorer", "expedition", "voyage", "journey", "frontier", "planet", "wormhole", "galaxy", "uncharted"],
        .family: ["family", "father", "mother", "daughter", "son", "sibling", "brother", "sister", "parent", "grandmother", "grandfather"],
        .revenge: ["revenge", "avenge", "vengeance", "retribution", "vendetta"],
        .heist: ["heist", "robbery", "rob", "thief", "steal", "pull off"],
        .love: ["love", "romance", "romantic", "lover", "fall in love"],
        .comingOfAge: ["teenager", "teen", "adolescence", "coming of age", "high school", "grow up", "graduation"],
        .urgency: ["deadline", "countdown", "race against time", "against the clock", "before it's too late", "time is running out", "ticking"],
    ])
}
