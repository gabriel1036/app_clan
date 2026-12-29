import CoreGraphics
import Foundation

/// One icon in the list: one window of an app.
public struct Member: Codable, Equatable, Identifiable {
    public let bundleID: String
    /// Set for further windows of an app that is in the group already.
    public let key: String?
    /// Last known title of the window; only kept while the app has several icons.
    public var title: String?
    /// Name given by the user, shown instead of the app's or window's own.
    public fileprivate(set) var customName: String?
    /// Which of its app's icons it is, from the second one on. It stays the same, so that no icon changes its
    /// name because another one comes, goes or moves.
    public fileprivate(set) var number: Int?
    /// As text: a colour from a later version must not make the file unreadable.
    private var color: String?
    /// Given by the user, to tell icons apart.
    public fileprivate(set) var tint: IconColor? {
        get { color.flatMap(IconColor.init) }
        set { color = newValue?.rawValue }
    }
    private var automatic: Bool?
    /// App Clan has added it by itself, for a new window.
    public fileprivate(set) var isAutomatic: Bool {
        get { automatic ?? false }
        set { automatic = newValue ? true : nil }
    }
    public var name: String
    public var path: String
    public var id: String { key ?? bundleID }
    public init(bundleID: String, name: String, path: String, key: String? = nil, title: String? = nil, automatic: Bool = false) {
        (self.bundleID, self.name, self.path, self.key, self.title) = (bundleID, name, path, key, title)
        isAutomatic = automatic
    }

    /// "Terminal", "Terminal 2", "Terminal 3"…
    public var numberedName: String { number.map { "\(name) \($0)" } ?? name }

    /// What to call it: the user's own name for it, or what tells it apart from the app's other icons.
    public func label(title: String?) -> String {
        customName ?? WindowTitle.telling(title ?? "", app: name, bundleID: bundleID) ?? numberedName
    }
}

/// The colours an icon can be given.
public enum IconColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, pink, gray
    public var id: Self { self }
}

/// What App Clan remembers: which apps are in the group, their order, and where the group sits.
/// Whatever was added since the first version is optional, so that older files still open.
public struct ClanState: Codable, Equatable {
    public private(set) var members: [Member] = []
    public var frame: CGRect?
    /// Given by the user.
    public private(set) var name: String?
    /// Up to 0.5.1 the whole group had one colour; `update` hands it on to the icons.
    private var color: String?
    /// Which side the app list is on; as text for the same reason as an icon's colour, and absent for the left one.
    private var position: String?
    public var side: Layout.Side {
        get { position.flatMap(Layout.Side.init) ?? .left }
        set { position = newValue == .left ? nil : newValue.rawValue }
    }
    /// Apps whose new windows get an icon by themselves.
    private var growing: [String]?
    public func addsWindows(of bundleID: String) -> Bool { growing?.contains(bundleID) ?? false }
    public mutating func setAddsWindows(_ on: Bool, of bundleID: String) {
        let rest = (growing ?? []).filter { $0 != bundleID }, all = on ? rest + [bundleID] : rest
        growing = all.isEmpty ? nil : all
    }
    /// Members that share the group's place, two by two. They follow each other in the list, the left or
    /// upper one first.
    private var pairs: [Pair]?
    /// At first there could be only one, with its members anywhere in the list.
    private var pair: Pair?
    public func pair(of id: String) -> Pair? { pairs?.first { $0.other(than: id) != nil } }

    /// From now on `id` goes to the right of `other`, or below it. Pairs the two were in end.
    public mutating func show(_ id: String, beside other: String) {
        guard id != other, [id, other].allSatisfy({ id in members.contains { $0.id == id } }), pair(of: id)?.other(than: id) != other else { return }
        endPair(of: id)
        endPair(of: other)
        pairs = (pairs ?? []) + [Pair(other, id)]
        changePair(of: id) { _ in }
    }

    public mutating func endPair(of id: String) {
        pairs?.removeAll { $0.other(than: id) != nil }
        if pairs?.isEmpty ?? false { pairs = nil }
    }

    public mutating func changePair(of id: String, _ change: (inout Pair) -> Void) {
        guard let i = pairs?.firstIndex(where: { $0.other(than: id) != nil }) else { return }
        change(&pairs![i])
        let pair = pairs![i]
        guard let second = members.first(where: { $0.id == pair.second }) else { return }
        members.removeAll { $0.id == second.id }
        members.insert(second, at: (members.firstIndex { $0.id == pair.first } ?? members.count - 1) + 1)
    }

    /// Brings what an earlier version has saved up to date.
    mutating func update() {
        for app in Set(members.map(\.bundleID)) {
            // Only one icon of an app goes without a number: its first one.
            let all = members(of: app).filter { $0.number == nil }, first = all.first { $0.key == nil } ?? all.first
            for m in all where m.id != first?.id {
                guard let i = members.firstIndex(where: { $0.id == m.id }) else { continue }
                members[i].number = nextNumber(of: app)
                members[i].isAutomatic = m.customName == nil && addsWindows(of: app)
            }
        }
        if let tint = color.flatMap(IconColor.init) {
            for i in members.indices where members[i].tint == nil { members[i].tint = tint }
        }
        color = nil
        guard let old = pair else { return }
        pair = nil
        show(old.second, beside: old.first)
        changePair(of: old.first) { $0 = old }
    }

    /// Absent in files written before there could be several groups.
    private var closed: Bool?
    /// The group is kept, but its window is not open.
    public var isClosed: Bool {
        get { closed ?? false }
        set { closed = newValue ? true : nil }
    }
    public init(side: Layout.Side = .left) { self.side = side }

    /// Without a name of its own, the members tell a group apart.
    public var title: String {
        if let name { return name }
        guard !members.isEmpty else { return String(localized: "Empty group") }
        var all: [String] = []
        for m in members {
            let name = m.customName ?? m.name
            if !all.contains(name) { all.append(name) }
        }
        let names = all.prefix(3).joined(separator: ", ")
        return all.count > 3 ? "\(names) +\(all.count - 3)" : names
    }

    @discardableResult
    public mutating func add(_ m: Member) -> Bool {
        guard !members.contains(where: { $0.id == m.id }) else { return false }
        var m = m
        m.number = members(of: m.bundleID).isEmpty ? nil : nextNumber(of: m.bundleID)
        members.append(m)
        return true
    }

    private func nextNumber(of app: String) -> Int {
        let taken = members(of: app).compactMap(\.number)
        return (2...).first { !taken.contains($0) }!
    }

    /// Whether an icon goes when its window is closed. What the user has added and named stays, to find that window
    /// again once it is back; so does what was added by hand to an app that does not get its icons by itself.
    public func goesWithWindow(_ id: String) -> Bool {
        guard let m = members.first(where: { $0.id == id }) else { return false }
        return m.isAutomatic || m.customName == nil && addsWindows(of: m.bundleID)
    }

    /// Which icon an app's next window is for while none of them has one: the one its title tells of, the one shown
    /// last if the user has added that, or else the first one, which stays whatever is closed.
    public func iconForNextWindow(of bundleID: String, title: String?, lastShown: String?) -> String? {
        let icons = members(of: bundleID).byHandFirst
        guard let first = icons.first else { return nil }
        if let title, WindowTitle.telling(title, app: first.name, bundleID: bundleID) != nil,
           let i = WindowTitle.match(icons.map(\.title), to: [title], app: first.name).firstIndex(where: { $0 != nil }) { return icons[i].id }
        return (icons.first { $0.id == lastShown && !$0.isAutomatic } ?? first).id
    }

    /// The icons belonging to one app.
    public func members(of bundleID: String) -> [Member] { members.filter { $0.bundleID == bundleID } }

    /// An empty name brings back the automatic one.
    public mutating func rename(_ id: String, to name: String) {
        guard let i = members.firstIndex(where: { $0.id == id }) else { return }
        members[i].customName = Self.trimmed(name)
    }

    /// nil takes the colour away.
    public mutating func setTint(_ tint: IconColor?, of id: String) {
        if let i = members.firstIndex(where: { $0.id == id }) { members[i].tint = tint }
    }

    /// Names the group itself; an empty name brings back the automatic one.
    public mutating func rename(to name: String) { self.name = Self.trimmed(name) }

    private static func trimmed(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// The next icon after `id` that is `usable`, or the one before it, going round at the ends.
    /// Without a current icon it starts at the first or the last one.
    public func neighbour(of id: String?, forward: Bool, usable: (Member) -> Bool) -> Member? {
        let order = forward ? members : members.reversed()
        let start = order.firstIndex { $0.id == id }.map { $0 + 1 } ?? 0
        return (order[start...] + order[..<start]).first(where: usable)
    }

    public mutating func setTitle(_ title: String?, of id: String) {
        if let i = members.firstIndex(where: { $0.id == id }) { members[i].title = title }
    }

    public mutating func remove(_ id: String) {
        guard let app = members.first(where: { $0.id == id })?.bundleID else { return }
        members.removeAll { $0.id == id }
        endPair(of: id)
        let rest = members(of: app)
        if rest.isEmpty { setAddsWindows(false, of: app) }
        // On its own again, it is simply the app's icon.
        if rest.count == 1, let i = members.firstIndex(where: { $0.id == rest[0].id }) { members[i].number = nil }
    }

    /// The list as the user sees it: the members one by one, but the two of a pair in one block.
    public var blocks: [Block] {
        var all: [Block] = []
        for (i, m) in members.enumerated() {
            if let last = all.last, last.members.count == 1, let pair = pair(of: m.id), pair.first == last.id, pair.second == m.id {
                all[all.count - 1] = Block(start: last.start, members: last.members + [m])
            } else { all.append(Block(start: i, members: [m])) }
        }
        return all
    }

    /// Moves a member by some blocks, together with the one it is paired with.
    public mutating func move(_ id: String, by offset: Int) {
        var all = blocks
        guard let i = all.firstIndex(where: { $0.contains(id) }) else { return }
        let block = all.remove(at: i)
        all.insert(block, at: min(max(i + offset, 0), all.count))
        members = all.flatMap(\.members)
    }

    /// Moves a member right behind another one's block.
    public mutating func move(_ id: String, behind other: String) {
        let all = blocks
        guard let i = all.firstIndex(where: { $0.contains(id) }), let j = all.firstIndex(where: { $0.contains(other) }) else { return }
        move(id, by: j < i ? j + 1 - i : j - i)
    }
}

extension [Member] {
    /// Those the user has added go before those App Clan has added by itself.
    public var byHandFirst: [Member] { filter { !$0.isAutomatic } + filter(\.isAutomatic) }
}

/// What stays together in the list: a member, or the two of a pair.
public struct Block: Equatable, Identifiable {
    /// Place of its first member in the list.
    public let start: Int
    public let members: [Member]
    public var id: String { members[0].id }
    public func contains(_ id: String) -> Bool { members.contains { $0.id == id } }
}

/// One file per group: `clan.json`, `clan-2.json`, `clan-3.json`…
public struct ClanStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    private var number: Int? {
        let name = url.lastPathComponent
        if name == "clan.json" { return 1 }
        guard name.hasPrefix("clan-"), name.hasSuffix(".json"),
              let n = Int(name.dropFirst(5).dropLast(5)), n > 1, name == "clan-\(n).json" else { return nil }
        return n
    }

    /// The saved groups, oldest first.
    public static func all(in directory: URL) -> [ClanStore] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.map(ClanStore.init).filter { $0.number != nil }.sorted { $0.number! < $1.number! }
    }

    /// A place for a new group; `others` may not have been saved yet.
    public static func next(in directory: URL, besides others: [ClanStore]) -> ClanStore {
        let n = ((all(in: directory) + others).compactMap(\.number).max() ?? 0) + 1
        return ClanStore(url: directory.appendingPathComponent(n == 1 ? "clan.json" : "clan-\(n).json"))
    }

    public func delete() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    /// nil when nothing was saved yet; throws when the file exists but cannot be read.
    public func load() throws -> ClanState? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var state = try JSONDecoder().decode(ClanState.self, from: Data(contentsOf: url))
        state.update()
        return state
    }

    /// Renames a file that cannot be read, so that it is kept as it is while the group is saved anew. Under its new
    /// name it is not taken for a group. Returns where it is now.
    public func setAside() throws -> URL {
        let directory = url.deletingLastPathComponent(), base = url.deletingPathExtension().lastPathComponent + "-damaged"
        // Moving fails when the name is taken, so an earlier one is never replaced.
        let free = (1...).lazy.map { directory.appendingPathComponent($0 == 1 ? "\(base).json" : "\(base)-\($0).json") }
            .first { !FileManager.default.fileExists(atPath: $0.path) }!
        try FileManager.default.moveItem(at: url, to: free)
        return free
    }

    public func save(_ state: ClanState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(state).write(to: url, options: .atomic)
    }
}
