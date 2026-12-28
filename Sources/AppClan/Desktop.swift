import AppKit

/// Which desktop windows are on. macOS has no public calls for this. Only our own windows are ever
/// moved. Should these calls disappear, the answers are nil or empty and nothing is moved.
enum Desktop {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SpacesOf = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Displays = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias Move = @convention(c) (Int32, CFArray, UInt64) -> Void
    private typealias Change = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias Place = @convention(c) (Int32, UInt32, UnsafePointer<CGPoint>) -> Int32
    private static let place = find("CGSMoveWindow", Place.self)
    private static let connection = find("CGSMainConnectionID", Connection.self)
    private static let spacesOf = find("CGSCopySpacesForWindows", SpacesOf.self)
    private static let displays = find("CGSCopyManagedDisplaySpaces", Displays.self)
    private static let move = find("CGSMoveWindowsToManagedSpace", Move.self)
    private static let join = find("CGSAddWindowsToSpaces", Change.self)
    private static let leave = find("CGSRemoveWindowsFromSpaces", Change.self)

    private static func find<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } // RTLD_DEFAULT
    }

    /// The screen is locked, or another user has it.
    static var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        return session["CGSSessionScreenIsLocked"] as? Bool == true || session[kCGSessionOnConsoleKey] as? Bool == false
    }

    /// Lets App Clan set the mouse pointer over its own panels although a member app is the active one.
    static func allowCursor() { _ = background }
    private static let background: Void = {
        typealias Property = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let connection, let set = find("CGSSetConnectionProperty", Property.self) else { return }
        _ = set(connection(), connection(), "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }()

    /// nil when unknown, or when the window is on several desktops at once.
    static func of(_ window: Int) -> Int? {
        let ids = all(window)
        return ids.count == 1 ? ids[0] : nil
    }

    private static func all(_ window: Int) -> [Int] {
        guard window > 0, let connection, let spacesOf else { return [] }
        return spacesOf(connection(), 7, [window] as CFArray)?.takeRetainedValue() as? [Int] ?? []
    }

    /// The desktops showing now, one for each display.
    static var showing: [Int] {
        guard let connection, let displays,
              let all = displays(connection())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return all.compactMap { ($0["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int }
    }

    /// Whether an app has windows on a desktop that does not show now. Accessibility does not list those.
    static func hasWindowsElsewhere(_ pid: pid_t) -> Bool { appsElsewhere(only: pid).contains(pid) }

    /// The apps that have such windows.
    static func appsElsewhere(only pid: pid_t? = nil) -> Set<pid_t> {
        let now = Set(showing), list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var found: Set<pid_t> = []
        for w in list {
            guard let owner = w[kCGWindowOwnerPID as String] as? pid_t, pid == nil || owner == pid, !found.contains(owner),
                  w[kCGWindowLayer as String] as? Int == 0, let number = w[kCGWindowNumber as String] as? Int else { continue }
            let on = all(number) // none for a closed window
            if !on.isEmpty && now.isDisjoint(with: on) { found.insert(owner) }
        }
        return found
    }

    /// Puts a window of ours where AppKit believes it is (Accessibility coordinates). AppKit itself
    /// skips such a move, and moving the window away and back would displace its children.
    static func put(_ window: NSWindow, at origin: CGPoint) {
        guard let connection, let place, window.windowNumber > 0 else { return }
        var origin = origin
        _ = place(connection(), UInt32(window.windowNumber), &origin)
    }

    /// Takes effect at once, without the windows going off screen in between, and leaves them where
    /// they are. The call that does it in one go also moves a window that comes from another display
    /// to the matching place there, a whole display away from the rest of its group.
    static func bring(_ windows: [NSWindow], to desktop: Int) {
        guard let connection, desktop > 0 else { return }
        guard let join, let leave, spacesOf != nil else {
            move?(connection(), windows.map(\.windowNumber) as CFArray, UInt64(desktop))
            return
        }
        for w in windows {
            let id = [w.windowNumber] as CFArray, others = all(w.windowNumber).filter { $0 != desktop }
            join(connection(), id, [desktop] as CFArray)
            if !others.isEmpty { leave(connection(), id, others as CFArray) }
        }
    }
}
