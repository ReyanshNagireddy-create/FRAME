import Foundation

/// Judges a typed title. Forgives case, spacing, punctuation, accents, a leading article, "&",
/// number styles and one slip in a longer title; never forgives the wrong sequel.
enum AnswerMatcher {
    enum Verdict: Equatable {
        case correct, wrong
        /// Nothing to judge.
        case empty
        /// Names a series rather than one film of it ("Dune" when there's more than one): costs nothing.
        case unclear
    }

    static func judge(_ guess: String, pack: CluePack, known: [CluePack]) -> Verdict {
        let typed = key(guess)
        guard !typed.isEmpty else { return .empty }
        let accepted = Set(([pack.title] + pack.aliases).map(key))
        if accepted.contains(typed) { return .correct }
        // A right title with its year, "Dune 2021".
        if typed.hasSuffix(String(pack.year)), accepted.contains(String(typed.dropLast(4))) { return .correct }
        if typed.count < 2 { return .empty }
        // Another film in the library is that film, however close the spelling.
        let others = Set(known.filter { $0.id != pack.id }.flatMap { [$0.title] + $0.aliases }.map(key))
        if let series = pack.series, key(series) == typed { return .unclear }
        if others.contains(typed) { return .wrong }
        let digits = typed.filter(\.isNumber)
        for answer in accepted where answer.count >= 8 && typed.count >= 7 && answer.filter(\.isNumber) == digits {
            if withinOneEdit(typed, answer) { return .correct }
        }
        // The front half of a longer name: ask for the rest rather than charge for it.
        if accepted.contains(where: { typed.count >= 6 && $0.hasPrefix(typed) && isWordPrefix(guess, of: pack) }) { return .unclear }
        return .wrong
    }

    /// A comparable form: "The Spider–Man: Part II" → "spidermanpart2".
    static func key(_ title: String) -> String {
        var words = tokens(title)
        if words.count > 1, let first = words.first, ["the", "a", "an"].contains(first) { words.removeFirst() }
        return words.joined()
    }

    private static let roman = ["ii": "2", "iii": "3", "iv": "4", "vi": "6", "vii": "7", "viii": "8", "ix": "9"]
    private static let single = ["i": "1", "v": "5", "x": "10"]
    private static let spelled = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
    private static let markers: Set<String> = ["part", "chapter", "episode", "volume", "vol"]

    static func tokens(_ title: String) -> [String] {
        let folded = title.folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "ø", with: "o")
        // Apostrophes vanish; everything else that isn't a letter or number separates words.
        let words = folded.filter { !"'’‘ʼ`".contains($0) }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.enumerated().map { i, word in
            guard i > 0 else { return word }
            if let n = roman[word] { return n }
            // Spelled and single-letter numbers only count right after "part", "chapter"…
            if markers.contains(words[i - 1]) { return spelled[word] ?? single[word] ?? word }
            return word
        }
    }

    private static func isWordPrefix(_ guess: String, of pack: CluePack) -> Bool {
        var a = tokens(guess)
        if a.count > 1, ["the", "a", "an"].contains(a[0]) { a.removeFirst() }
        return ([pack.title] + pack.aliases).contains { name in
            var b = tokens(name)
            if b.count > 1, ["the", "a", "an"].contains(b[0]) { b.removeFirst() }
            return a.count < b.count && Array(b.prefix(a.count)) == a
        }
    }

    private static func withinOneEdit(_ a: String, _ b: String) -> Bool {
        let s = Array(a), t = Array(b)
        guard abs(s.count - t.count) <= 1 else { return false }
        var i = 0, j = 0, edits = 0
        while i < s.count, j < t.count {
            if s[i] == t[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if s.count == t.count, i + 1 < s.count, s[i + 1] == t[j], s[i] == t[j + 1] { i += 2; j += 2 }   // swapped letters
            else if s.count > t.count { i += 1 } else if s.count < t.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (s.count - i) + (t.count - j) <= 1
    }
}
