import Foundation


/// Window titles tell the windows of one app apart, and find them again after a restart.
public enum WindowTitle {
    /// The titles of their windows tell what runs there at the moment, not which one it is.
    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty",
        "org.alacritty", "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby",
    ]

    /// What a title says about which window of its app it is. nil when that is nothing.
    public static func telling(_ title: String, app: String, bundleID: String) -> String? {
        guard !terminals.contains(bundleID) else { return nil }
        let t = short(title, app: app)
        return t.isEmpty || t.lowercased() == app.lowercased() ? nil : t
    }

    /// The parts of a title, without the window's size: "me — -zsh — 101×61" gives "me" and "-zsh".
    private static func parts(_ title: String) -> [String] {
        title.components(separatedBy: " — ").filter { !$0.isEmpty && $0.range(of: "^[0-9]+ ?[×x] ?[0-9]+$", options: .regularExpression) == nil }
    }

    /// The telling part: "main.swift — my-project" gives "my-project" (editors put the project
    /// last), "Inbox - Google Chrome - Work" gives "Inbox".
    public static func short(_ title: String, app: String) -> String {
        func isApp(_ s: String) -> Bool { s.lowercased() == app.lowercased() }
        let long = parts(title).filter { !isApp($0) }
        if long.count > 1 { return long.last! }
        let parts = (long.first ?? title).components(separatedBy: " - ")
        if let i = parts.firstIndex(where: isApp), i > 0 { return parts[..<i].joined(separator: " - ") }
        return long.first ?? title
    }

    /// For each remembered title the index of its window, or nil. Identical titles go first, then those that
    /// differ in the window's size only, then those whose telling part is the same. No window is given out
    /// twice. `allowed`: whether a remembered title may be that of a window at all.
    public static func match(_ remembered: [String?], to titles: [String], app: String,
                             allowed: (_ remembered: Int, _ window: Int) -> Bool = { _, _ in true }) -> [Int?] {
        var result = [Int?](repeating: nil, count: remembered.count)
        var free = Set(titles.indices)
        for key in [{ $0 }, { parts($0).joined(separator: " — ") }, { short($0, app: app) }] as [(String) -> String] {
            for (i, t) in remembered.enumerated() where result[i] == nil {
                guard let wanted = t.map(key), !wanted.isEmpty,
                      let hit = free.sorted().first(where: { allowed(i, $0) && key(titles[$0]) == wanted }) else { continue }
                result[i] = hit
                free.remove(hit)
            }
        }
        return result
    }
}
