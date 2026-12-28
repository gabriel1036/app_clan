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
    public var name: String
    public var path: String
    public var id: String { key ?? bundleID }
    public init(bundleID: String, name: String, path: String, key: String? = nil, title: String? = nil) {
        (self.bundleID, self.name, self.path, self.key, self.title) = (bundleID, name, path, key, title)
    }
}

/// The colours a group can be given.
public enum GroupColor: String, CaseIterable, Identifiable {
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
    /// As text: a colour from a later version must not make the file unreadable.
    private var color: String?
    public var tint: GroupColor? {
        get { color.flatMap(GroupColor.init) }
        set { color = newValue?.rawValue }
    }
    /// Which side the app list is on; as text for the same reason, and absent for the left one.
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
        members.append(m)
        return true
    }

    /// The icons belonging to one app.
    public func members(of bundleID: String) -> [Member] { members.filter { $0.bundleID == bundleID } }

    /// An empty name brings back the automatic one.
    public mutating func rename(_ id: String, to name: String) {
        guard let i = members.firstIndex(where: { $0.id == id }) else { return }
        members[i].customName = Self.trimmed(name)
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
        if members(of: app).isEmpty { setAddsWindows(false, of: app) }
    }

    public mutating func move(_ id: String, by offset: Int) {
        guard let i = members.firstIndex(where: { $0.id == id }) else { return }
        let j = min(max(i + offset, 0), members.count - 1)
        members.insert(members.remove(at: i), at: j)
    }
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
        return try JSONDecoder().decode(ClanState.self, from: Data(contentsOf: url))
    }

    public func save(_ state: ClanState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(state).write(to: url, options: .atomic)
    }
}
