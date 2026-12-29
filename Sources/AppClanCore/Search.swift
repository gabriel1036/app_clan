import Foundation

/// Finds apps and windows by what the user types, whatever the case and the accents.
public enum Search {
    /// Without case, accents and character width. The system does not count the stroke of the Vietnamese "đ" as an accent.
    public static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
    }

    /// How well something matches, lower is better; nil when a word of the query is nowhere in it.
    /// `names` is what it is called, `more` what else it can be found by.
    public static func score(_ query: String, names: [String], more: [String] = []) -> Int? {
        let names = names.map(fold), more = more.map(fold)
        var total = 0
        for word in fold(query).split(whereSeparator: \.isWhitespace) {
            func begins(_ s: String) -> Bool { s.split { !$0.isLetter && !$0.isNumber }.contains { $0.hasPrefix(word) } }
            if names.contains(where: { $0.hasPrefix(word) }) { continue }
            if names.contains(where: begins) { total += 1 }
            else if more.contains(where: begins) { total += 2 }
            else if names.contains(where: { $0.contains(word) }) { total += 3 }
            else if more.contains(where: { $0.contains(word) }) { total += 4 }
            else { return nil }
        }
        return total
    }

    /// The matching items, best first; equally good ones keep their order.
    public static func rank<T>(_ items: [T], _ score: (T) -> Int?) -> [T] {
        items.enumerated().compactMap { i, item in score(item).map { (score: $0, place: i, item: item) } }
            .sorted { ($0.score, $0.place) < ($1.score, $1.place) }.map(\.item)
    }
}
