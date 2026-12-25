#if DEBUG
// Fixtures for SwiftUI previews and tests. Release builds don't contain them.
import Foundation

/// A curated Discover feed over the sample titles, for previews and snapshot tests only. The
/// running app builds its feed from the live catalog (`DiscoverFeedBuilder`).
///
/// Every reason is grounded in the sample profile (favorite directors, actors, films and valued
/// qualities) and in verifiable credits — no invented ratings or popularity claims.
enum PlaceholderFeed {
    static let discover = DiscoverFeed(
        featured: pick(
            "dune-part-two", 96,
            "Reunites Denis Villeneuve and Hans Zimmer from Blade Runner 2049, one of your favorites — with the large-scale spectacle you rate highly."
        ),
        sections: [directorNolan, similarBladeRunner, frameRecommends, cinematography, performances, complexStories, series, hiddenGems],
        spotlight: [
            pick(
                "dune-part-two", 96,
                "Reunites Denis Villeneuve and Hans Zimmer from Blade Runner 2049, one of your favorites — with the large-scale spectacle you rate highly."
            ),
            pick("arrival", 95, "Denis Villeneuve's most intimate science fiction, scored by Jóhann Jóhannsson."),
            pick("inception", 90, "Layered dream heists and a Hans Zimmer score — the scale you loved in Interstellar."),
        ]
    )

    static let directorNolan = DiscoverSection(
        id: "director-nolan",
        eyebrow: "Director spotlight",
        title: "Because you love Christopher Nolan",
        reason: "Puzzle-box structure, practical spectacle and time that refuses to run in a straight line.",
        style: .poster,
        items: [
            pick("memento", 93, "Nolan's breakthrough: a thriller told in reverse, built like a puzzle you assemble scene by scene."),
            pick("the-prestige", 91, "Nolan's study of obsession and misdirection, with Hugh Jackman and Christian Bale as rival magicians."),
            pick("inception", 90, "Layered dream heists and a Hans Zimmer score — the scale you loved in Interstellar."),
            pick("oppenheimer", 88, "Cillian Murphy, one of your favorite actors, shot by Interstellar cinematographer Hoyte van Hoytema."),
        ]
    )

    static let similarBladeRunner = DiscoverSection(
        id: "similar-blade-runner",
        eyebrow: "Similar to your favorites",
        title: "Because you loved Blade Runner 2049",
        reason: "Shares its director, its cinematographer or its lonely, atmospheric mood.",
        style: .poster,
        items: [
            pick("arrival", 95, "Denis Villeneuve's most intimate science fiction, scored by Jóhann Jóhannsson."),
            pick("sicario", 93, "Villeneuve and Roger Deakins — the same director–cinematographer pairing as Blade Runner 2049."),
            pick("drive", 88, "Ryan Gosling, one of your favorite actors, in a neon noir with Cliff Martinez's synth score."),
            pick("her", 87, "Another near-future Los Angeles, shot in warm haze by Hoyte van Hoytema."),
        ]
    )

    static let frameRecommends = DiscoverSection(
        id: "frame-recommends",
        eyebrow: "FRAME Recommends",
        title: "Tonight's shortlist",
        reason: "Drawn from every part of your profile — directors, valued qualities and favorite films.",
        style: .landscape,
        items: [
            pick("no-country-for-old-men", 90, "Roger Deakins' West Texas, and a thriller that builds dread through silence instead of score."),
            pick("decision-to-leave", 89, "A romantic mystery for viewers who loved In the Mood for Love's restraint."),
            pick("zodiac", 87, "David Fincher's obsessive procedural, with Jake Gyllenhaal, one of your favorite actors."),
            pick("the-social-network", 86, "Aaron Sorkin's screenplay meets a Trent Reznor & Atticus Ross score — writing and music you value."),
        ]
    )

    static let cinematography = DiscoverSection(
        id: "cinematography",
        eyebrow: "Visual craft",
        title: "Exceptional cinematography",
        reason: "You rank cinematography above every other quality. Each of these is a lesson in light and framing.",
        style: .poster,
        items: [
            pick("1917", 92, "Roger Deakins, who shot Blade Runner 2049, stages it to unfold as one continuous shot."),
            pick("the-revenant", 90, "Emmanuel Lubezki shot it almost entirely in natural light."),
            pick("roma", 89, "Alfonso Cuarón photographed it himself, in luminous black and white."),
            pick("children-of-men", 88, "Lubezki's long, unbroken takes place you inside the chaos."),
            pick("portrait-of-a-lady-on-fire", 87, "Claire Mathon lights it with candles and firelight; every frame composed like a painting."),
            pick("the-lighthouse", 85, "Jarin Blaschke's stark black and white, framed in a near-square ratio."),
        ]
    )

    static let performances = DiscoverSection(
        id: "performances",
        eyebrow: "Performances",
        title: "Outstanding performances",
        reason: "Actor-driven films, weighted toward the performers you follow.",
        style: .poster,
        items: [
            pick("nightcrawler", 94, "Jake Gyllenhaal, one of your favorite actors, at his most unnerving."),
            pick("there-will-be-blood", 91, "Daniel Day-Lewis's Oscar-winning turn as a ruthless oilman."),
            pick("tar", 89, "Cate Blanchett carries nearly every scene of its two and a half hours."),
            pick("moonlight", 88, "Three actors share one role across three chapters; Mahershala Ali won an Oscar for his."),
            pick("phantom-thread", 86, "Daniel Day-Lewis and Vicky Krieps in a tense, exquisite duet."),
        ]
    )

    static let complexStories = DiscoverSection(
        id: "complex-stories",
        eyebrow: "Story",
        title: "Complex stories & plot twists",
        reason: "You favor films that reward close attention and a second viewing.",
        style: .poster,
        items: [
            pick("prisoners", 91, "Denis Villeneuve, your favorite director, with Jake Gyllenhaal — a mystery that tightens like a vise."),
            pick("the-handmaiden", 93, "A con story told from shifting points of view, in the same wave of Korean cinema as Parasite."),
            pick("oldboy", 90, "Park Chan-wook's operatic revenge mystery. If Parasite's turns hooked you, start here."),
            pick("mulholland-drive", 87, "David Lynch's dreamlike mystery — the kind of film people debate for years."),
            pick("gone-girl", 86, "Fincher's marriage thriller, built around two competing accounts."),
        ]
    )

    static let series = DiscoverSection(
        id: "series",
        eyebrow: "Series",
        title: "Series for the way you watch",
        reason: "Long-form stories with the craft and complexity you look for in film.",
        style: .landscape,
        items: [
            pick("severance", 92, "A puzzle-box mystery with meticulous, symmetrical production design."),
            pick("dark", 90, "An intricate, multi-generational time puzzle for viewers who love complex stories."),
            pick("mindhunter", 89, "David Fincher directs several episodes of this patient, unsettling character study."),
            pick("shogun", 87, "A meticulously crafted historical epic, filmed with real scale."),
        ]
    )

    static let hiddenGems = DiscoverSection(
        id: "hidden-gems",
        eyebrow: "Hidden gems",
        title: "Worth seeking out",
        reason: "Smaller films that match your taste closely.",
        style: .poster,
        items: [
            pick("coherence", 89, "Shot over five nights with a largely improvised script — a mind-bender on a tiny budget."),
            pick("primer", 84, "Time as a puzzle, the way Nolan treats it — made for about $7,000."),
            pick("burning", 88, "Lee Chang-dong's slow-burn mystery, shot by Parasite cinematographer Hong Kyung-pyo."),
            pick("columbus", 86, "Kogonada frames modernist architecture like still life — a quiet, visual film."),
        ]
    )

    private static func pick(_ id: String, _ score: Int, _ reason: String) -> Recommendation {
        Recommendation(title: PlaceholderCatalog.title(id), affinity: score, reason: reason)
    }
}
#endif
