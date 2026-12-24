import AppKit

/// Which desktop windows are on. macOS has no public calls for this. Only our own windows are ever
/// moved. Should these calls disappear, the answers are nil or empty and nothing is moved.
enum Desktop {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SpacesOf = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias Move = @convention(c) (Int32, CFArray, UInt64) -> Void
    private static let connection = find("CGSMainConnectionID", Connection.self)
    private static let spacesOf = find("CGSCopySpacesForWindows", SpacesOf.self)
    private static let displays = find("CGSCopyManagedDisplaySpaces", Displays.self)
    private static let move = find("CGSMoveWindowsToManagedSpace", Move.self)

    private static func find<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } // RTLD_DEFAULT
    }

    /// nil when unknown, or when the window is on several desktops at once.
    static func of(_ window: Int) -> Int? {
        guard window > 0, let connection, let spacesOf,
              let ids = spacesOf(connection(), 7, [window] as CFArray)?.takeRetainedValue() as? [Int],
              ids.count == 1 else { return nil }
        return ids[0]
    }

    /// The desktops showing now, one for each display.
    static var showing: [Int] {
        guard let connection, let displays,
              let all = displays(connection())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return all.compactMap { ($0["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int }
    }

    /// Takes effect at once, without the windows going off screen in between.
    static func bring(_ windows: [NSWindow], to desktop: Int) {
        guard let connection, let move, desktop > 0 else { return }
        move(connection(), windows.map(\.windowNumber) as CFArray, UInt64(desktop))
    }
}
