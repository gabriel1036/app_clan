import Foundation


/// Window titles tell the windows of one app apart, and find them again after a restart.
public enum WindowTitle {
    /// The telling part: "main.swift — my-project" gives "my-project" (editors put the project
    /// last), "Inbox - Google Chrome - Work" gives "Inbox".
    public static func short(_ title: String, app: String) -> String {
        func isApp(_ s: String) -> Bool { s.lowercased() == app.lowercased() }
        let long = title.components(separatedBy: " — ").filter { !$0.isEmpty && !isApp($0) }
        if long.count > 1 { return long.last! }
        let parts = (long.first ?? title).components(separatedBy: " - ")
        if let i = parts.firstIndex(where: isApp), i > 0 { return parts[..<i].joined(separator: " - ") }
        return long.first ?? title
    }

    /// For each remembered title the index of its window, or nil. Identical titles go first, then
    /// those whose telling part is the same. No window is given out twice.
    public static func match(_ remembered: [String?], to titles: [String], app: String) -> [Int?] {
        var result = [Int?](repeating: nil, count: remembered.count)
        var free = Set(titles.indices)
        for key in [{ $0 }, { short($0, app: app) }] as [(String) -> String] {
            for (i, t) in remembered.enumerated() where result[i] == nil {
                guard let t, !t.isEmpty, let hit = free.sorted().first(where: { key(titles[$0]) == key(t) }) else { continue }
                result[i] = hit
                free.remove(hit)
            }
        }
        return result
    }
}
