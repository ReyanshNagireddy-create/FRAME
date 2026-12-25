import Foundation

/// Official trailers published on Wikimedia Commons under free licences, found through the film's
/// Wikidata entry.
///
/// Matching is exact: the Wikidata entry must carry the film's TMDB id (or be the one TMDB itself
/// links to), its trailer files are those it marks with the role "trailer", and further trailers
/// come only from the film's own Commons category. Each file's licence is read from Commons and
/// must allow projection; only files AVPlayer can play are offered. Only plain API reads are used
/// (no search, no scraping).
struct WikimediaTrailers: DirectTrailerProvider {
    let get: @Sendable (URL) async throws -> Data

    static let provider = "Wikimedia Commons"
    var name: String { Self.provider }

    func trailers(for lookup: TrailerLookup) async throws -> [DirectTrailer] {
        try await trailers(tmdbID: lookup.tmdbID, wikidataID: lookup.wikidataID, title: lookup.title, year: lookup.year)
    }
    /// Wikidata's item for "trailer", used as the role of a film's trailer video.
    static let trailerRole = "Q622550"
    /// Longer than this is a film or a reel, not a trailer.
    static let longestTrailer: Double = 600
    /// At most this many files are checked per film.
    static let maxFiles = 12

    func trailers(tmdbID: String, wikidataID: String?, title: String, year: Int?) async throws -> [DirectTrailer] {
        guard let entry = try await entry(tmdbID: tmdbID, wikidataID: wikidataID, title: title, year: year) else { return [] }
        var files: [(name: String, fromEntry: Bool)] = entry.trailerFiles.map { ($0, true) }
        if let category = entry.category {
            let members = try await categoryTrailers(category, year: year)
            for name in members where !files.contains(where: { $0.name == name }) { files.append((name, false)) }
        }
        guard !files.isEmpty else { return [] }
        let checked = Array(files.prefix(Self.maxFiles))
        let infos = try await videoInfo(checked.map(\.name))
        var trailers: [DirectTrailer] = []
        for file in checked {
            guard let info = infos[file.name], let trailer = Self.trailer(from: info, name: file.name, fromEntry: file.fromEntry, isFirst: trailers.isEmpty) else { continue }
            trailers.append(trailer)
        }
        // Theatrical first, then other trailers, then teasers; entry order within each.
        return trailers.enumerated().sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }.map(\.element)
    }

    // MARK: Wikidata

    struct Entry: Equatable {
        let trailerFiles: [String]
        let category: String?
    }

    private func entry(tmdbID: String, wikidataID: String?, title: String, year: Int?) async throws -> Entry? {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "action", value: "wbgetentities"),
            URLQueryItem(name: "props", value: "claims"),
        ]
        if let wikidataID, wikidataID.first == "Q", wikidataID.dropFirst().allSatisfy(\.isNumber) {
            items.append(URLQueryItem(name: "ids", value: wikidataID))
        } else {
            // No id from TMDB: try the English Wikipedia article names a film usually has, and keep
            // only an entry that carries this TMDB id.
            let names = [year.map { "\(title) (\($0) film)" }, "\(title) (film)", title].compactMap { $0 }
            items.append(URLQueryItem(name: "sites", value: "enwiki"))
            items.append(URLQueryItem(name: "titles", value: names.joined(separator: "|")))
            items.append(URLQueryItem(name: "normalize", value: "1"))
        }
        let data = try await get(Self.url(host: "www.wikidata.org", items))
        return try Self.entry(from: data, tmdbID: tmdbID, requireTMDBMatch: wikidataID == nil)
    }

    /// The film's entry from a `wbgetentities` answer. With `requireTMDBMatch`, the entry must list
    /// the TMDB id; otherwise (TMDB linked it) it must not list a different one.
    static func entry(from data: Data, tmdbID: String, requireTMDBMatch: Bool) throws -> Entry? {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TrailerSourceError.malformed }
        if root["error"] != nil { throw TrailerSourceError.busy }
        let entities = (root["entities"] as? [String: Any])?.values.compactMap { $0 as? [String: Any] } ?? []
        for entity in entities where entity["missing"] == nil {
            let claims = entity["claims"] as? [String: Any] ?? [:]
            let tmdbIDs = strings(claims["P4947"])
            if requireTMDBMatch ? !tmdbIDs.contains(tmdbID) : (!tmdbIDs.isEmpty && !tmdbIDs.contains(tmdbID)) { continue }
            var trailerFiles: [String] = []
            for statement in claims["P10"] as? [[String: Any]] ?? [] {
                guard let file = value(of: statement["mainsnak"]) as? String else { continue }
                let roles = (statement["qualifiers"] as? [String: Any])?["P3831"] as? [[String: Any]] ?? []
                let roleIDs = roles.compactMap { (value(of: $0) as? [String: Any])?["id"] as? String }
                if roleIDs.contains(trailerRole) { trailerFiles.append(file) }
            }
            return Entry(trailerFiles: trailerFiles, category: strings(claims["P373"]).first)
        }
        return nil
    }

    private static func strings(_ claim: Any?) -> [String] {
        (claim as? [[String: Any]] ?? []).compactMap { value(of: $0["mainsnak"]) as? String }
    }

    private static func value(of snak: Any?) -> Any? {
        ((snak as? [String: Any])?["datavalue"] as? [String: Any])?["value"]
    }

    // MARK: Commons

    private func categoryTrailers(_ category: String, year: Int?) async throws -> [String] {
        let data = try await get(Self.url(host: "commons.wikimedia.org", [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "categorymembers"),
            URLQueryItem(name: "cmtitle", value: "Category:\(category)"),
            URLQueryItem(name: "cmtype", value: "file"),
            URLQueryItem(name: "cmlimit", value: "100"),
        ]))
        return try Self.categoryTrailers(from: data, year: year)
    }

    /// Video files in the film's category named as a trailer or teaser. A file naming another year
    /// (a re-release, a remake) is left out.
    static func categoryTrailers(from data: Data, year: Int?) throws -> [String] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TrailerSourceError.malformed }
        if root["error"] != nil { throw TrailerSourceError.busy }
        let members = ((root["query"] as? [String: Any])?["categorymembers"] as? [[String: Any]]) ?? []
        let videoExtensions: Set<String> = ["webm", "ogv", "ogg", "mp4", "m4v", "mov", "mpg", "mpeg"]
        return members.compactMap { member -> String? in
            guard let title = member["title"] as? String, title.hasPrefix("File:") else { return nil }
            let name = String(title.dropFirst(5))
            let lower = name.lowercased()
            guard lower.contains("trailer") || lower.contains("teaser"),
                  videoExtensions.contains((name as NSString).pathExtension.lowercased()) else { return nil }
            if let year {
                let years = yearsMentioned(in: name)
                if !years.isEmpty, !years.contains(where: { abs($0 - year) <= 1 }) { return nil }
            }
            return name
        }
    }

    private static func yearsMentioned(in text: String) -> [Int] {
        var years: [Int] = []
        var digits = ""
        for character in text + " " {
            if character.isNumber { digits.append(character); continue }
            if digits.count == 4, let year = Int(digits), (1880...2100).contains(year) { years.append(year) }
            digits = ""
        }
        return years
    }

    struct VideoInfo {
        let mime: String
        let originalURL: URL?
        let pageURL: URL?
        let duration: Double?
        let derivatives: [(type: String, url: URL, width: Int)]
        let licence: String
        let artist: String?
    }

    private func videoInfo(_ names: [String]) async throws -> [String: VideoInfo] {
        let data = try await get(Self.url(host: "commons.wikimedia.org", [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "titles", value: names.map { "File:\($0)" }.joined(separator: "|")),
            URLQueryItem(name: "prop", value: "videoinfo"),
            URLQueryItem(name: "viprop", value: "url|mime|size|derivatives|extmetadata"),
            URLQueryItem(name: "viextmetadatafilter", value: "LicenseShortName|Artist"),
        ]))
        return try Self.videoInfo(from: data)
    }

    static func videoInfo(from data: Data) throws -> [String: VideoInfo] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TrailerSourceError.malformed }
        if root["error"] != nil { throw TrailerSourceError.busy }
        let pages = ((root["query"] as? [String: Any])?["pages"] as? [[String: Any]]) ?? []
        var result: [String: VideoInfo] = [:]
        for page in pages where page["missing"] == nil {
            guard let title = page["title"] as? String, title.hasPrefix("File:"),
                  let info = (page["videoinfo"] as? [[String: Any]])?.first else { continue }
            let metadata = info["extmetadata"] as? [String: Any] ?? [:]
            func meta(_ key: String) -> String? { (metadata[key] as? [String: Any])?["value"] as? String }
            let derivatives = (info["derivatives"] as? [[String: Any]] ?? []).compactMap { entry -> (String, URL, Int)? in
                guard let src = entry["src"] as? String, let url = URL(string: src), let type = entry["type"] as? String else { return nil }
                return (type, url, entry["width"] as? Int ?? 0)
            }
            result[String(title.dropFirst(5))] = VideoInfo(
                mime: info["mime"] as? String ?? "",
                originalURL: (info["url"] as? String).flatMap(URL.init(string:)),
                pageURL: (info["descriptionurl"] as? String).flatMap(URL.init(string:)),
                duration: (info["duration"] as? NSNumber)?.doubleValue,
                derivatives: derivatives.map { (type: $0.0, url: $0.1, width: $0.2) },
                licence: meta("LicenseShortName") ?? "",
                artist: meta("Artist").map(plainText).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
        return result
    }

    /// A projectable trailer from a file's details, or nil when its licence, length or format
    /// doesn't allow it.
    static func trailer(from info: VideoInfo, name: String, fromEntry: Bool, isFirst: Bool) -> DirectTrailer? {
        guard TrailerLicence.allowsProjection(info.licence) else { return nil }
        if let duration = info.duration, duration > longestTrailer { return nil }
        guard let url = playableURL(info) else { return nil }
        let lower = name.lowercased()
        let kind: DirectTrailer.Kind = lower.contains("teaser") ? .teaser : (fromEntry && isFirst ? .theatrical : .alternate)
        let title = (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        return DirectTrailer(
            url: url, title: title, kind: kind, provider: provider,
            license: info.licence, credit: info.artist.map { String($0.prefix(80)) }, pageURL: info.pageURL
        )
    }

    /// The best version AVPlayer can play: an MP4 transcode (largest up to 1280 wide), else a
    /// QuickTime one, else the original when it's already MP4/QuickTime. WebM and Ogg aren't
    /// playable on iOS.
    static func playableURL(_ info: VideoInfo) -> URL? {
        func best(_ prefix: String) -> URL? {
            info.derivatives.filter { $0.type.hasPrefix(prefix) && $0.width <= 1280 }.max { $0.width < $1.width }?.url
        }
        if let mp4 = best("video/mp4") { return mp4 }
        if let mov = best("video/quicktime") { return mov }
        if ["video/mp4", "video/quicktime"].contains(info.mime) { return info.originalURL }
        return nil
    }

    private static func plainText(_ html: String) -> String {
        var text = ""
        var inTag = false
        for character in html {
            if character == "<" { inTag = true } else if character == ">" { inTag = false } else if !inTag { text.append(character) }
        }
        return text.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func url(host: String, _ items: [URLQueryItem]) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/w/api.php"
        // maxlag: Wikimedia asks automated clients to back off while its servers are lagging.
        components.queryItems = items + [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "maxlag", value: "5"),
        ]
        return components.url!
    }
}
