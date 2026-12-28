import CoreGraphics
import Foundation

/// A window of the group that was moved to a corner of the screen, as its app has windows outside the group.
public struct ParkedWindow: Codable, Equatable {
    public let bundleID: String
    public let pid: Int32
    /// Its number in the system's list, the same as long as the window exists.
    public let number: UInt32
    /// Where it goes should its group be gone.
    public let frame: CGRect
    public init(bundleID: String, pid: Int32, number: UInt32, frame: CGRect) {
        (self.bundleID, self.pid, self.number, self.frame) = (bundleID, pid, number, frame)
    }
}

/// The windows in a corner of the screen, by icon, kept on disk so that they can be brought back after a crash.
public final class ParkedWindows {
    private let url: URL
    public private(set) var all: [String: ParkedWindow]

    /// An unreadable file counts as empty: it only ever holds what a crash left behind.
    public init(directory: URL) {
        url = directory.appendingPathComponent("parked.json")
        all = (try? JSONDecoder().decode([String: ParkedWindow].self, from: Data(contentsOf: url))) ?? [:]
    }

    /// Call before moving a window away, so that a crash in between loses nothing; nil once it is back.
    public func set(_ window: ParkedWindow?, for icon: String) throws {
        guard all[icon] != window else { return }
        all[icon] = window
        try save()
    }

    /// There is no file while nothing is in a corner.
    private func save() throws {
        if all.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: url, options: .atomic)
    }
}
