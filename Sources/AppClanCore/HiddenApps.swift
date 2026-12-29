import Foundation

/// The apps App Clan has hidden and not shown again, kept on disk so that they can be brought back
/// after a crash. Apps the user hid are not in it. The process number tells whether an app is
/// still the same run: one started since then was not hidden by us.
public final class HiddenApps {
    private let url: URL
    public private(set) var pids: [String: Int32]

    /// An unreadable file counts as empty: it only ever holds what a crash left behind.
    public init(directory: URL) {
        url = directory.appendingPathComponent("hidden.json")
        pids = (try? JSONDecoder().decode([String: Int32].self, from: Data(contentsOf: url))) ?? [:]
    }

    /// Call before hiding, so that a crash in between loses nothing.
    public func insert(_ bundleID: String, pid: Int32) throws {
        guard pids[bundleID] != pid else { return }
        pids[bundleID] = pid
        try save()
    }

    public func remove(_ bundleID: String) throws {
        if pids.removeValue(forKey: bundleID) != nil { try save() }
    }

    /// Whether App Clan has hidden this run of the app, and not the user.
    public func contains(_ bundleID: String, pid: Int32) -> Bool { pids[bundleID] == pid }

    /// There is no file while nothing is hidden.
    private func save() throws {
        if pids.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(pids).write(to: url, options: .atomic)
    }
}
