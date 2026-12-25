#if DEBUG
// Fixtures for SwiftUI previews and tests. Release builds don't contain them.
import Foundation

/// Hand-verified sample titles for SwiftUI previews, snapshot tests and unit tests only.
///
/// The running app never shows these: its catalog is the live provider (`TMDBCatalog`). Every
/// fact here (year, runtime, credits, honors) reflects the real film or series. Synopses are
/// original and spoiler-free. Artwork is generated from a palette, never a copyrighted poster.
enum PlaceholderCatalog {
    static let all: [Title] = films + series

    /// A sample title by its slug, e.g. "dune-part-two".
    static func title(_ slug: String) -> Title {
        guard let title = bySlug[slug] else {
            preconditionFailure("Unknown placeholder title id: \(slug)")
        }
        return title
    }

    static func title(id: MediaID) -> Title? {
        id.provider == .sample ? bySlug[id.value] : nil
    }

    private static let bySlug: [String: Title] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id.value, $0) }
    )

    // MARK: - Films

    static let films: [Title] = [
        Title(
            id: "dune-part-two", name: "Dune: Part Two", year: 2024, runtimeMinutes: 166,
            genres: [.scienceFiction, .adventure], directors: ["Denis Villeneuve"],
            cast: ["Timothée Chalamet", "Zendaya", "Rebecca Ferguson", "Austin Butler"],
            cinematographer: "Greig Fraser", composer: "Hans Zimmer",
            synopsis: "Paul Atreides unites with the Fremen of Arrakis as war gathers between the great houses — and a prophecy begins to take hold of him.",
            artwork: Artwork(.horizon, ArtworkPalette(0x1A0D05, 0x7A451A, 0xE9A257, 0xF8DDB0))
        ),
        Title(
            id: "blade-runner-2049", name: "Blade Runner 2049", year: 2017, runtimeMinutes: 164,
            genres: [.scienceFiction, .drama, .mystery], directors: ["Denis Villeneuve"],
            cast: ["Ryan Gosling", "Harrison Ford", "Ana de Armas", "Sylvia Hoeks"],
            cinematographer: "Roger Deakins", composer: "Hans Zimmer & Benjamin Wallfisch",
            synopsis: "A replicant blade runner uncovers a long-buried secret that sends him searching for a blade runner who vanished thirty years ago.",
            accolades: ["Academy Award · Best Cinematography", "Academy Award · Best Visual Effects"],
            artwork: Artwork(.haze, ArtworkPalette(0x140705, 0x6B2A10, 0xF08A3C, 0xFFC27A))
        ),
        Title(
            id: "arrival", name: "Arrival", year: 2016, runtimeMinutes: 116,
            genres: [.scienceFiction, .drama], directors: ["Denis Villeneuve"],
            cast: ["Amy Adams", "Jeremy Renner", "Forest Whitaker"],
            cinematographer: "Bradford Young", composer: "Jóhann Jóhannsson",
            synopsis: "When twelve mysterious vessels touch down across the globe, a linguist is recruited to find a way to talk to whatever is inside.",
            accolades: ["Academy Award · Best Sound Editing"],
            artwork: Artwork(.monolith, ArtworkPalette(0x0B0E10, 0x3B4448, 0xB9C4C6, 0xE6ECEC))
        ),
        Title(
            id: "sicario", name: "Sicario", year: 2015, runtimeMinutes: 121,
            genres: [.crime, .thriller], directors: ["Denis Villeneuve"],
            cast: ["Emily Blunt", "Benicio del Toro", "Josh Brolin"],
            cinematographer: "Roger Deakins", composer: "Jóhann Jóhannsson",
            synopsis: "An idealistic FBI agent is drafted into a shadowy task force fighting the cartels along the US–Mexico border, where every rule bends.",
            artwork: Artwork(.horizon, ArtworkPalette(0x0D0909, 0x4A2A1C, 0xD07A3E, 0x8FA9BE))
        ),
        Title(
            id: "prisoners", name: "Prisoners", year: 2013, runtimeMinutes: 153,
            genres: [.crime, .thriller, .mystery], directors: ["Denis Villeneuve"],
            cast: ["Hugh Jackman", "Jake Gyllenhaal", "Viola Davis", "Paul Dano"],
            cinematographer: "Roger Deakins", composer: "Jóhann Jóhannsson",
            synopsis: "When his young daughter and her friend go missing on Thanksgiving, a desperate father takes matters into his own hands.",
            artwork: Artwork(.haze, ArtworkPalette(0x090B0B, 0x2C3433, 0x9AA59E, 0xD9DED6))
        ),
        Title(
            id: "oppenheimer", name: "Oppenheimer", year: 2023, runtimeMinutes: 180,
            genres: [.drama, .history], directors: ["Christopher Nolan"],
            cast: ["Cillian Murphy", "Emily Blunt", "Matt Damon", "Robert Downey Jr."],
            cinematographer: "Hoyte van Hoytema", composer: "Ludwig Göransson",
            synopsis: "J. Robert Oppenheimer leads the race to build a weapon that will reshape the world — and faces the reckoning that follows.",
            accolades: ["Academy Award · Best Picture", "Academy Award · Best Cinematography", "Academy Award · Best Original Score"],
            artwork: Artwork(.bloom, ArtworkPalette(0x120604, 0x5A1A08, 0xFF7A1A, 0xFFE2A8))
        ),
        Title(
            id: "interstellar", name: "Interstellar", year: 2014, runtimeMinutes: 169,
            genres: [.scienceFiction, .drama, .adventure], directors: ["Christopher Nolan"],
            cast: ["Matthew McConaughey", "Anne Hathaway", "Jessica Chastain"],
            cinematographer: "Hoyte van Hoytema", composer: "Hans Zimmer",
            synopsis: "With Earth's harvests failing, a former pilot joins a mission through a wormhole to find humanity a new home.",
            accolades: ["Academy Award · Best Visual Effects"],
            artwork: Artwork(.eclipse, ArtworkPalette(0x05060A, 0x1E1C20, 0xF2C98A, 0xFFF1D6))
        ),
        Title(
            id: "memento", name: "Memento", year: 2000, runtimeMinutes: 113,
            genres: [.mystery, .thriller], directors: ["Christopher Nolan"],
            cast: ["Guy Pearce", "Carrie-Anne Moss", "Joe Pantoliano"],
            cinematographer: "Wally Pfister", composer: "David Julyan",
            synopsis: "A man who can no longer form new memories hunts for his wife's killer using notes, photographs and tattoos.",
            artwork: Artwork(.split, ArtworkPalette(0x0D0C0B, 0x3E3A33, 0xC9BCA4, 0x8FA3AE))
        ),
        Title(
            id: "the-prestige", name: "The Prestige", year: 2006, runtimeMinutes: 130,
            genres: [.mystery, .drama, .thriller], directors: ["Christopher Nolan"],
            cast: ["Hugh Jackman", "Christian Bale", "Scarlett Johansson", "Michael Caine"],
            cinematographer: "Wally Pfister", composer: "David Julyan",
            synopsis: "Two rival magicians in Victorian London are locked in an escalating battle to create the ultimate illusion.",
            artwork: Artwork(.beam, ArtworkPalette(0x0A0806, 0x3A2A18, 0xE3B56E, 0xBFD4FF))
        ),
        Title(
            id: "inception", name: "Inception", year: 2010, runtimeMinutes: 148,
            genres: [.scienceFiction, .action], directors: ["Christopher Nolan"],
            cast: ["Leonardo DiCaprio", "Joseph Gordon-Levitt", "Elliot Page", "Tom Hardy"],
            cinematographer: "Wally Pfister", composer: "Hans Zimmer",
            synopsis: "A thief who steals secrets from inside dreams is offered a way back to his old life: plant an idea instead.",
            accolades: ["Academy Award · Best Cinematography"],
            artwork: Artwork(.split, ArtworkPalette(0x07090C, 0x26313B, 0x9DB4C4, 0xD9C29A))
        ),
        Title(
            id: "in-the-mood-for-love", name: "In the Mood for Love", year: 2000, runtimeMinutes: 98,
            genres: [.romance, .drama], directors: ["Wong Kar-wai"],
            cast: ["Tony Leung Chiu-wai", "Maggie Cheung"],
            cinematographer: "Christopher Doyle & Mark Lee Ping-bing",
            composer: "Michael Galasso & Shigeru Umebayashi",
            synopsis: "Hong Kong, 1962. Two neighbors realize their spouses are having an affair, and form a quiet, restrained bond of their own.",
            originalLanguage: "Cantonese",
            artwork: Artwork(.curtain, ArtworkPalette(0x12040A, 0x6E0F1C, 0xD9443F, 0x2F6B4F))
        ),
        Title(
            id: "parasite", name: "Parasite", year: 2019, runtimeMinutes: 132,
            genres: [.thriller, .drama, .comedy], directors: ["Bong Joon Ho"],
            cast: ["Song Kang-ho", "Lee Sun-kyun", "Cho Yeo-jeong", "Choi Woo-shik"],
            cinematographer: "Hong Kyung-pyo", composer: "Jung Jae-il",
            synopsis: "A struggling family schemes its way into the employ of a wealthy household — until an unexpected discovery changes everything.",
            originalLanguage: "Korean",
            accolades: ["Academy Award · Best Picture", "Palme d'Or"],
            artwork: Artwork(.blinds, ArtworkPalette(0x0A0B09, 0x30362A, 0xC7C9A8, 0x8BA36A))
        ),
        Title(
            id: "whiplash", name: "Whiplash", year: 2014, runtimeMinutes: 107,
            genres: [.drama, .music], directors: ["Damien Chazelle"],
            cast: ["Miles Teller", "J.K. Simmons"],
            cinematographer: "Sharone Meir", composer: "Justin Hurwitz",
            synopsis: "An ambitious young jazz drummer enrolls at an elite conservatory and falls under the sway of a ferocious, uncompromising instructor.",
            accolades: ["Academy Award · Best Supporting Actor (J.K. Simmons)"],
            artwork: Artwork(.beam, ArtworkPalette(0x0A0603, 0x3A2208, 0xF0A23A, 0xFFE0A0))
        ),
        Title(
            id: "there-will-be-blood", name: "There Will Be Blood", year: 2007, runtimeMinutes: 158,
            genres: [.drama], directors: ["Paul Thomas Anderson"],
            cast: ["Daniel Day-Lewis", "Paul Dano"],
            cinematographer: "Robert Elswit", composer: "Jonny Greenwood",
            synopsis: "At the turn of the twentieth century, a ruthless prospector builds an oil empire in the California desert, whatever the cost.",
            accolades: ["Academy Award · Best Actor (Daniel Day-Lewis)", "Academy Award · Best Cinematography"],
            artwork: Artwork(.bloom, ArtworkPalette(0x0B0705, 0x3C2416, 0xC4703A, 0xF2C08A))
        ),
        Title(
            id: "no-country-for-old-men", name: "No Country for Old Men", year: 2007, runtimeMinutes: 122,
            genres: [.crime, .thriller], directors: ["Joel Coen", "Ethan Coen"],
            cast: ["Javier Bardem", "Josh Brolin", "Tommy Lee Jones"],
            cinematographer: "Roger Deakins", composer: "Carter Burwell",
            synopsis: "A hunter stumbles onto a drug deal gone wrong and a case full of cash, setting a relentless killer on his trail across West Texas.",
            accolades: ["Academy Award · Best Picture"],
            artwork: Artwork(.horizon, ArtworkPalette(0x0D0B08, 0x5A4630, 0xD8B47A, 0xF2E2C0))
        ),
        Title(
            id: "drive", name: "Drive", year: 2011, runtimeMinutes: 100,
            genres: [.crime, .drama], directors: ["Nicolas Winding Refn"],
            cast: ["Ryan Gosling", "Carey Mulligan", "Bryan Cranston", "Albert Brooks"],
            cinematographer: "Newton Thomas Sigel", composer: "Cliff Martinez",
            synopsis: "A quiet Hollywood stunt driver who moonlights as a getaway wheelman is drawn into danger when he tries to help his neighbor.",
            artwork: Artwork(.blinds, ArtworkPalette(0x07040C, 0x2A1240, 0xF04E9A, 0x6FD0FF))
        ),
        Title(
            id: "moonlight", name: "Moonlight", year: 2016, runtimeMinutes: 111,
            genres: [.drama], directors: ["Barry Jenkins"],
            cast: ["Trevante Rhodes", "André Holland", "Janelle Monáe", "Mahershala Ali"],
            cinematographer: "James Laxton", composer: "Nicholas Britell",
            synopsis: "Three chapters in the life of a young man growing up in Miami, as he searches for who he is and who he is allowed to love.",
            accolades: ["Academy Award · Best Picture", "Academy Award · Best Supporting Actor (Mahershala Ali)"],
            artwork: Artwork(.horizon, ArtworkPalette(0x040814, 0x0E2A52, 0x3FA9C9, 0xB45AD6))
        ),
        Title(
            id: "her", name: "Her", year: 2013, runtimeMinutes: 126,
            genres: [.romance, .scienceFiction, .drama], directors: ["Spike Jonze"],
            cast: ["Joaquin Phoenix", "Scarlett Johansson", "Amy Adams", "Rooney Mara"],
            cinematographer: "Hoyte van Hoytema", composer: "Arcade Fire",
            synopsis: "In a near-future Los Angeles, a lonely writer develops an unlikely relationship with an intelligent operating system.",
            accolades: ["Academy Award · Best Original Screenplay"],
            artwork: Artwork(.haze, ArtworkPalette(0x1A0806, 0xA8402E, 0xF08A6A, 0xFFD3B8))
        ),
        Title(
            id: "portrait-of-a-lady-on-fire", name: "Portrait of a Lady on Fire", year: 2019, runtimeMinutes: 122,
            genres: [.romance, .drama, .history], directors: ["Céline Sciamma"],
            cast: ["Noémie Merlant", "Adèle Haenel"],
            cinematographer: "Claire Mathon",
            synopsis: "On an isolated island in 18th-century Brittany, a painter is commissioned to secretly paint a reluctant bride-to-be.",
            originalLanguage: "French",
            accolades: ["Cannes · Best Screenplay"],
            artwork: Artwork(.bloom, ArtworkPalette(0x05080A, 0x1E3340, 0xE8743A, 0x6A9A8A))
        ),
        Title(
            id: "the-handmaiden", name: "The Handmaiden", year: 2016, runtimeMinutes: 145,
            genres: [.thriller, .romance, .drama], directors: ["Park Chan-wook"],
            cast: ["Kim Min-hee", "Kim Tae-ri", "Ha Jung-woo", "Cho Jin-woong"],
            cinematographer: "Chung Chung-hoon", composer: "Jo Yeong-wook",
            synopsis: "In 1930s Korea under Japanese rule, a con man and a pickpocket plot to defraud a secluded heiress of her fortune.",
            originalLanguage: "Korean",
            artwork: Artwork(.curtain, ArtworkPalette(0x0A0A08, 0x2E3A2C, 0xC9A86A, 0x8C2A3A))
        ),
        Title(
            id: "oldboy", name: "Oldboy", year: 2003, runtimeMinutes: 120,
            genres: [.thriller, .mystery, .drama], directors: ["Park Chan-wook"],
            cast: ["Choi Min-sik", "Yoo Ji-tae", "Kang Hye-jung"],
            cinematographer: "Chung Chung-hoon", composer: "Jo Yeong-wook",
            synopsis: "Imprisoned without explanation for fifteen years, a man is suddenly released and given five days to find out why.",
            originalLanguage: "Korean",
            accolades: ["Cannes · Grand Prix"],
            artwork: Artwork(.split, ArtworkPalette(0x06090A, 0x1B3A36, 0x7FC4A8, 0xD94A3A))
        ),
        Title(
            id: "mulholland-drive", name: "Mulholland Drive", year: 2001, runtimeMinutes: 147,
            genres: [.mystery, .thriller, .drama], directors: ["David Lynch"],
            cast: ["Naomi Watts", "Laura Harring", "Justin Theroux"],
            cinematographer: "Peter Deming", composer: "Angelo Badalamenti",
            synopsis: "After a crash on a winding Los Angeles road, an amnesiac woman and a hopeful actress search for the truth about who she is.",
            accolades: ["Cannes · Best Director"],
            artwork: Artwork(.curtain, ArtworkPalette(0x06030A, 0x6A0C18, 0x4A6BFF, 0xE8C8A0))
        ),
        Title(
            id: "gone-girl", name: "Gone Girl", year: 2014, runtimeMinutes: 149,
            genres: [.thriller, .mystery, .drama], directors: ["David Fincher"],
            cast: ["Ben Affleck", "Rosamund Pike", "Neil Patrick Harris", "Tyler Perry"],
            cinematographer: "Jeff Cronenweth", composer: "Trent Reznor & Atticus Ross",
            synopsis: "On his fifth wedding anniversary, a man's wife disappears — and the media spotlight turns firmly on him.",
            artwork: Artwork(.blinds, ArtworkPalette(0x07090A, 0x23302E, 0x9FB5A4, 0xE7EFE6))
        ),
        Title(
            id: "zodiac", name: "Zodiac", year: 2007, runtimeMinutes: 157,
            genres: [.crime, .mystery, .thriller], directors: ["David Fincher"],
            cast: ["Jake Gyllenhaal", "Mark Ruffalo", "Robert Downey Jr."],
            cinematographer: "Harris Savides", composer: "David Shire",
            synopsis: "A cartoonist, a reporter and a detective become consumed by the hunt for a serial killer terrorizing the San Francisco Bay Area.",
            artwork: Artwork(.haze, ArtworkPalette(0x090A08, 0x2E3324, 0xC8B86E, 0xE6DFC0))
        ),
        Title(
            id: "the-social-network", name: "The Social Network", year: 2010, runtimeMinutes: 120,
            genres: [.drama], directors: ["David Fincher"],
            cast: ["Jesse Eisenberg", "Andrew Garfield", "Justin Timberlake", "Rooney Mara"],
            cinematographer: "Jeff Cronenweth", composer: "Trent Reznor & Atticus Ross",
            synopsis: "A Harvard undergrad's late-night coding project grows into a social empire — and a tangle of lawsuits from the people who were there at the start.",
            accolades: ["Academy Award · Best Adapted Screenplay", "Academy Award · Best Original Score"],
            artwork: Artwork(.blinds, ArtworkPalette(0x06070A, 0x1E2A3A, 0xD8A85A, 0x7FA8D8))
        ),
        Title(
            id: "children-of-men", name: "Children of Men", year: 2006, runtimeMinutes: 109,
            genres: [.scienceFiction, .thriller, .drama], directors: ["Alfonso Cuarón"],
            cast: ["Clive Owen", "Julianne Moore", "Michael Caine", "Clare-Hope Ashitey"],
            cinematographer: "Emmanuel Lubezki", composer: "John Tavener",
            synopsis: "In a near future where no child has been born in eighteen years, a disillusioned bureaucrat agrees to protect a young woman across a collapsing Britain.",
            artwork: Artwork(.haze, ArtworkPalette(0x0A0B0B, 0x3A3E3C, 0xA8AEA6, 0xD9C08A))
        ),
        Title(
            id: "roma", name: "Roma", year: 2018, runtimeMinutes: 135,
            genres: [.drama], directors: ["Alfonso Cuarón"],
            cast: ["Yalitza Aparicio", "Marina de Tavira"],
            cinematographer: "Alfonso Cuarón",
            synopsis: "A year in the life of a live-in housekeeper for a middle-class family in early-1970s Mexico City.",
            originalLanguage: "Spanish",
            accolades: ["Academy Award · Best Director", "Academy Award · Best Cinematography", "Venice · Golden Lion"],
            artwork: Artwork(.horizon, ArtworkPalette(0x060606, 0x2A2A2A, 0xD8D8D8, 0xF4F4F4))
        ),
        Title(
            id: "the-revenant", name: "The Revenant", year: 2015, runtimeMinutes: 156,
            genres: [.western, .drama, .adventure], directors: ["Alejandro G. Iñárritu"],
            cast: ["Leonardo DiCaprio", "Tom Hardy", "Will Poulter"],
            cinematographer: "Emmanuel Lubezki", composer: "Ryuichi Sakamoto & Alva Noto",
            synopsis: "Left for dead after a brutal bear attack, a frontiersman fights his way across the frozen wilderness of 1820s America.",
            accolades: ["Academy Award · Best Actor (Leonardo DiCaprio)", "Academy Award · Best Director", "Academy Award · Best Cinematography"],
            artwork: Artwork(.horizon, ArtworkPalette(0x05080C, 0x203242, 0x9CB8CC, 0xF0F4F6))
        ),
        Title(
            id: "1917", name: "1917", year: 2019, runtimeMinutes: 119,
            genres: [.war, .drama], directors: ["Sam Mendes"],
            cast: ["George MacKay", "Dean-Charles Chapman", "Mark Strong", "Benedict Cumberbatch"],
            cinematographer: "Roger Deakins", composer: "Thomas Newman",
            synopsis: "Two young British soldiers must cross enemy territory to deliver a message that could save sixteen hundred men.",
            accolades: ["Academy Award · Best Cinematography"],
            artwork: Artwork(.bloom, ArtworkPalette(0x0A0503, 0x3A1A0C, 0xF28A2E, 0xFFD08A))
        ),
        Title(
            id: "the-lighthouse", name: "The Lighthouse", year: 2019, runtimeMinutes: 109,
            genres: [.horror, .drama, .fantasy], directors: ["Robert Eggers"],
            cast: ["Robert Pattinson", "Willem Dafoe"],
            cinematographer: "Jarin Blaschke", composer: "Mark Korven",
            synopsis: "Two lighthouse keepers stranded on a remote New England island in the 1890s slowly lose their grip on sanity.",
            artwork: Artwork(.beam, ArtworkPalette(0x050505, 0x262626, 0xE6E6E6, 0xFFFFFF))
        ),
        Title(
            id: "nightcrawler", name: "Nightcrawler", year: 2014, runtimeMinutes: 117,
            genres: [.crime, .thriller, .drama], directors: ["Dan Gilroy"],
            cast: ["Jake Gyllenhaal", "Rene Russo", "Riz Ahmed", "Bill Paxton"],
            cinematographer: "Robert Elswit", composer: "James Newton Howard",
            synopsis: "A driven, unsettling loner muscles into the world of Los Angeles crime news, filming the city's night-time catastrophes for profit.",
            artwork: Artwork(.blinds, ArtworkPalette(0x05060A, 0x1C2238, 0xE8A040, 0x5AA0FF))
        ),
        Title(
            id: "tar", name: "Tár", year: 2022, runtimeMinutes: 158,
            genres: [.drama, .music], directors: ["Todd Field"],
            cast: ["Cate Blanchett", "Nina Hoss", "Noémie Merlant"],
            cinematographer: "Florian Hoffmeister", composer: "Hildur Guðnadóttir",
            synopsis: "Lydia Tár, one of the most celebrated conductors of her generation, feels her carefully built world begin to fracture.",
            artwork: Artwork(.monolith, ArtworkPalette(0x06070A, 0x1E2228, 0x8C9AAA, 0xD4DBE4))
        ),
        Title(
            id: "phantom-thread", name: "Phantom Thread", year: 2017, runtimeMinutes: 130,
            genres: [.drama, .romance], directors: ["Paul Thomas Anderson"],
            cast: ["Daniel Day-Lewis", "Vicky Krieps", "Lesley Manville"],
            composer: "Jonny Greenwood",
            synopsis: "In 1950s London, a renowned dressmaker's meticulously ordered life is unsettled by the young woman who becomes his muse.",
            accolades: ["Academy Award · Best Costume Design"],
            artwork: Artwork(.curtain, ArtworkPalette(0x0A0606, 0x4A2A2E, 0xE6C8B8, 0x8C1A2E))
        ),
        Title(
            id: "decision-to-leave", name: "Decision to Leave", year: 2022, runtimeMinutes: 138,
            genres: [.mystery, .romance, .crime], directors: ["Park Chan-wook"],
            cast: ["Tang Wei", "Park Hae-il"],
            cinematographer: "Kim Ji-yong", composer: "Jo Yeong-wook",
            synopsis: "A meticulous detective investigating a man's fall from a mountain finds himself drawn to the dead man's enigmatic widow.",
            originalLanguage: "Korean",
            accolades: ["Cannes · Best Director"],
            artwork: Artwork(.horizon, ArtworkPalette(0x05090A, 0x1E3A40, 0x7FB8B0, 0xC8E6E0))
        ),
        Title(
            id: "burning", name: "Burning", year: 2018, runtimeMinutes: 148,
            genres: [.mystery, .drama, .thriller], directors: ["Lee Chang-dong"],
            cast: ["Yoo Ah-in", "Steven Yeun", "Jun Jong-seo"],
            cinematographer: "Hong Kyung-pyo", composer: "Mowg",
            synopsis: "A young man reconnects with a girl from his hometown, then grows fixated on the enigmatic stranger she brings back from a trip abroad.",
            originalLanguage: "Korean",
            artwork: Artwork(.haze, ArtworkPalette(0x080608, 0x3A2438, 0xE09A6A, 0xF2C9A0))
        ),
        Title(
            id: "coherence", name: "Coherence", year: 2013, runtimeMinutes: 89,
            genres: [.scienceFiction, .thriller, .mystery], directors: ["James Ward Byrkit"],
            cast: ["Emily Baldoni", "Maury Sterling", "Nicholas Brendon"],
            synopsis: "On the night a comet passes overhead, a dinner party among old friends begins to unravel in very strange ways.",
            artwork: Artwork(.eclipse, ArtworkPalette(0x05070A, 0x14243A, 0x6AA8FF, 0xE8F2FF))
        ),
        Title(
            id: "primer", name: "Primer", year: 2004, runtimeMinutes: 77,
            genres: [.scienceFiction, .thriller], directors: ["Shane Carruth"],
            cast: ["Shane Carruth", "David Sullivan"],
            composer: "Shane Carruth",
            synopsis: "Two engineers tinkering in a garage accidentally build a machine capable of far more than they ever intended.",
            artwork: Artwork(.blinds, ArtworkPalette(0x080A08, 0x2A332A, 0xB8D0A0, 0xF0F5E6))
        ),
        Title(
            id: "columbus", name: "Columbus", year: 2017, runtimeMinutes: 104,
            genres: [.drama, .romance], directors: ["Kogonada"],
            cast: ["John Cho", "Haley Lu Richardson", "Parker Posey"],
            cinematographer: "Elisha Christian", composer: "Hammock",
            synopsis: "In a small Indiana city known for its modernist architecture, a visitor and a young local form an unexpected friendship.",
            artwork: Artwork(.monolith, ArtworkPalette(0x0C0D0C, 0x5A6A5E, 0xE6E2D0, 0xC0442E))
        ),
    ]

    // MARK: - Series

    static let series: [Title] = [
        Title(
            id: "severance", kind: .series, name: "Severance", year: 2022,
            genres: [.scienceFiction, .mystery, .thriller], directors: ["Dan Erickson"],
            cast: ["Adam Scott", "Britt Lower", "Zach Cherry", "John Turturro", "Patricia Arquette"],
            composer: "Theodore Shapiro",
            synopsis: "Employees of a mysterious corporation undergo a procedure that surgically divides their memories between work and home.",
            artwork: Artwork(.blinds, ArtworkPalette(0x05080A, 0x1A2E3A, 0x9EC8D8, 0xE8F4F8))
        ),
        Title(
            id: "dark", kind: .series, name: "Dark", year: 2017,
            genres: [.scienceFiction, .mystery, .thriller], directors: ["Baran bo Odar", "Jantje Friese"],
            cast: ["Louis Hofmann", "Lisa Vicari", "Maja Schöne"],
            composer: "Ben Frost",
            synopsis: "A child's disappearance in a small German town exposes the secrets of four families — across more than one generation.",
            originalLanguage: "German",
            artwork: Artwork(.eclipse, ArtworkPalette(0x040606, 0x1A2420, 0x8AA89A, 0xE6C86A))
        ),
        Title(
            id: "mindhunter", kind: .series, name: "Mindhunter", year: 2017,
            genres: [.crime, .drama, .thriller], directors: ["Joe Penhall"],
            cast: ["Jonathan Groff", "Holt McCallany", "Anna Torv"],
            synopsis: "In the late 1970s, two FBI agents begin interviewing imprisoned killers to understand how they think.",
            artwork: Artwork(.blinds, ArtworkPalette(0x07080A, 0x2A3028, 0xC8B47A, 0xE6D8B0))
        ),
        Title(
            id: "shogun", kind: .series, name: "Shōgun", year: 2024,
            genres: [.drama, .history, .adventure], directors: ["Rachel Kondo", "Justin Marks"],
            cast: ["Hiroyuki Sanada", "Cosmo Jarvis", "Anna Sawai"],
            synopsis: "In 1600 Japan, a shipwrecked English navigator is drawn into the power struggle of a lord fighting for his life against his rivals.",
            accolades: ["Emmy · Outstanding Drama Series"],
            artwork: Artwork(.horizon, ArtworkPalette(0x080605, 0x3A2418, 0xD86A3A, 0xF2D8B0))
        ),
    ]
}
#endif
