import AppKit
import AppClanCore
import ApplicationServices

/// Thin wrapper over the Accessibility API. Only window geometry, window titles and Dock badges are read;
/// never the contents of another app's windows.
enum AX {
    static let dockID = "com.apple.dock"

    /// Whether we may control these apps. macOS 27.3 grants access app by app; before that the
    /// permission covers everything. With `ask`, macOS asks the user about the missing ones.
    @discardableResult
    static func canControl(_ bundleIDs: [String], ask: Bool = false) -> Bool {
        var options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: ask]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = bundleIDs
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// Opens "System & App Protection Override" ("Accessibility" before macOS 27.3).
    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    static func app(_ pid: pid_t) -> AXUIElement {
        let e = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(e, 1) // a hung app must not hang us
        return e
    }

    /// Apps that do not answer, see there.
    static let unresponsive = Unresponsive()
    /// Every question to another app goes through here.
    private static func ask(_ e: AXUIElement, _ question: () -> AXError) -> AXError {
        var pid: pid_t = 0
        AXUIElementGetPid(e, &pid)
        guard !unresponsive.skips(pid) else { return .cannotComplete }
        let began = Date(), result = question()
        unresponsive.note(pid, failed: result == .cannotComplete, after: Date().timeIntervalSince(began))
        return result
    }

    static func get(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return ask(e) { AXUIElementCopyAttributeValue(e, attr as CFString, &v) } == .success ? v : nil
    }

    static func element(_ e: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = get(e, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func set(_ e: AXUIElement, _ attr: String, _ v: CFTypeRef) {
        _ = ask(e) { AXUIElementSetAttributeValue(e, attr as CFString, v) }
    }

    static func perform(_ e: AXUIElement, _ action: String) {
        _ = ask(e) { AXUIElementPerformAction(e, action as CFString) }
    }

    /// The app's main standard window. Apps with custom-drawn windows may not report one as
    /// standard; then any reasonably large window counts, so dialogs and palettes stay out.
    static func mainWindow(_ pid: pid_t) -> AXUIElement? {
        let app = app(pid)
        func standard(_ w: AXUIElement) -> Bool { get(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
        if let w = element(app, kAXMainWindowAttribute), standard(w) { return w }
        let all = get(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        return all.first(where: standard) ?? all.first {
            guard let s = frame($0)?.size else { return false }
            return s.width >= 400 && s.height >= 300
        }
    }

    /// The windows that can have an icon of their own, frontmost first.
    static func windows(_ pid: pid_t) -> [AXUIElement] {
        let all = get(app(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
        let standard = all.filter { get($0, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole }
        return standard.isEmpty ? mainWindow(pid).map { [$0] } ?? [] : standard
    }

    static func title(_ w: AXUIElement) -> String { get(w, kAXTitleAttribute) as? String ?? "" }

    static func frame(_ w: AXUIElement) -> CGRect? {
        guard let p = get(w, kAXPositionAttribute), let s = get(w, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func setOrigin(_ w: AXUIElement, _ p: CGPoint) {
        var p = p
        set(w, kAXPositionAttribute, AXValueCreate(.cgPoint, &p)!)
    }

    static func setSize(_ w: AXUIElement, _ s: CGSize) {
        var s = s
        set(w, kAXSizeAttribute, AXValueCreate(.cgSize, &s)!)
    }

    /// Every step may be drawn by the app, so only what differs is sent.
    static func setFrame(_ w: AXUIElement, _ r: CGRect) {
        let now = frame(w)
        guard now != r else { return }
        withoutAnimation(w) {
            // What gets smaller does so first. Moved with its old size it may reach below the screen, and macOS
            // then leaves it larger than it is asked to be, however often.
            if let now, now.origin != r.origin, now.height > r.height || now.width > r.width {
                setSize(w, CGSize(width: min(now.width, r.width), height: min(now.height, r.height)))
            }
            // Position before what grows: macOS clamps size against the screen the window is currently on.
            if now?.origin != r.origin { setOrigin(w, r.origin) }
            guard frame(w)?.size != r.size else { return }
            setSize(w, r.size)
            // Once more if the old size or place got in the way of the new one.
            guard let f = frame(w), f != r else { return }
            if f.size != r.size {
                // A window that reaches below the Dock's edge keeps its height when the new one would
                // end right at that edge, but takes a smaller one.
                if f.height > r.height { setSize(w, CGSize(width: r.width, height: r.height - 8)) }
                setSize(w, r.size)
                // One that already reaches below the screen gets no smaller there at all, only further up.
                let bottom = Clan.screen(containing: r).maxY
                if let g = frame(w), g.height > r.height + 1, g.maxY > bottom + 1 {
                    setOrigin(w, CGPoint(x: r.minX, y: r.minY - (g.maxY - bottom)))
                    setSize(w, r.size)
                }
            }
            if let g = frame(w), g.origin != r.origin { setOrigin(w, r.origin) }
        }
    }

    /// Apps that were told an assistive app is at work animate every change of a window's frame.
    /// Rectangle, yabai and AeroSpace turn that off for the moment too.
    static func withoutAnimation(_ w: AXUIElement, _ change: () -> Void) {
        let attr = "AXEnhancedUserInterface"
        var pid: pid_t = 0
        guard AXUIElementGetPid(w, &pid) == .success else { return change() }
        let app = app(pid)
        guard get(app, attr) as? Bool == true else { return change() }
        set(app, attr, kCFBooleanFalse)
        change()
        set(app, attr, kCFBooleanTrue)
    }

    static func isMinimized(_ w: AXUIElement) -> Bool { get(w, kAXMinimizedAttribute) as? Bool ?? false }

    /// The window was closed, as opposed to its app being too busy to answer.
    static func isGone(_ w: AXUIElement) -> Bool {
        var v: CFTypeRef?
        return ask(w) { AXUIElementCopyAttributeValue(w, kAXRoleAttribute as CFString, &v) } == .invalidUIElement
    }

    enum Closing { case closed, asks, noButton }
    /// Closes a window as its red button does, which leaves the app and its other windows alone. `asks`: it is still
    /// there after a moment, as with unsaved work.
    static func close(_ w: AXUIElement, _ pid: pid_t) -> Closing {
        guard let button = element(w, kAXCloseButtonAttribute) else { return isGone(w) ? .closed : .noButton }
        let listed = isListed(w, pid)
        perform(button, kAXPressAction)
        for _ in 0..<12 {
            // An app too busy to answer has not closed it.
            let all = get(app(pid), kAXWindowsAttribute) as? [AXUIElement]
            if isGone(w) || listed && all?.contains(w) == false { return .closed }
            usleep(50_000)
        }
        return .asks
    }

    /// Whether the app still lists the window. Windows on another desktop are not listed.
    static func isListed(_ w: AXUIElement, _ pid: pid_t) -> Bool {
        (get(app(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []).contains(w)
    }

    /// False for most settings and information windows.
    static func isResizable(_ w: AXUIElement) -> Bool {
        var can = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &can) == .success && can.boolValue
    }

    private typealias NumberOf = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    /// macOS has no public call for this.
    private static let numberOf = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: NumberOf.self) }

    /// Its number in the system's list.
    static func number(_ w: AXUIElement) -> CGWindowID? {
        var n: CGWindowID = 0
        return numberOf?(w, &n) == .success ? n : nil
    }

    /// Whether this is the window with that number in the system's list. Should the call disappear, the
    /// place on screen tells.
    static func isWindow(_ w: AXUIElement, _ number: CGWindowID) -> Bool {
        var n: CGWindowID = 0
        if let numberOf, numberOf(w, &n) == .success { return n == number }
        guard let f = frame(w), let g = WindowFollower.frame(of: number) else { return false }
        return abs(f.minX - g.minX) < 3 && abs(f.minY - g.minY) < 3 && abs(f.width - g.width) < 3 && abs(f.height - g.height) < 3
    }

    private typealias ProcessOf = @convention(c) (pid_t, UnsafeMutableRawPointer) -> OSStatus
    private typealias SetFront = @convention(c) (UnsafeMutableRawPointer, CGWindowID, UInt32) -> Int32
    private static let processOf = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID").map { unsafeBitCast($0, to: ProcessOf.self) }
    private static let setFront = dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), "_SLPSSetFrontProcessWithOptions")
        .map { unsafeBitCast($0, to: SetFront.self) }

    private typealias PostRecord = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32
    private static let postRecord = dlsym(dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), "SLPSPostEventRecordTo")
        .map { unsafeBitCast($0, to: PostRecord.self) }

    /// Tells an app which of its windows takes the keyboard, the way yabai and AltTab do. Without it the app keeps
    /// to the window used before, though another one is in front, and what is typed goes there.
    private static func makeKey(_ process: UnsafeMutableRawPointer, _ window: CGWindowID) {
        var record = [UInt8](repeating: 0, count: 0xf8)
        (record[0x04], record[0x3a]) = (0xf8, 0x10)
        for i in 0x20..<0x30 { record[i] = 0xff } // a point outside the window: nothing in it is pressed
        withUnsafeBytes(of: window) { for (i, b) in $0.enumerated() { record[0x3c + i] = b } }
        for step: UInt8 in [1, 2] { // button down and up
            record[0x08] = step
            _ = record.withUnsafeMutableBytes { postRecord?(process, $0.baseAddress!) }
        }
    }

    /// Apps that were brought to the front by one window. macOS keeps to that window: it comes up with every later
    /// public call as well, so for these apps the private one has to name the window each time.
    private static var byWindow: Set<pid_t> = []
    private static let byWindowLock = NSLock()

    /// Makes this the window in use. `alone`: the app's other windows stay where they are among those of other apps,
    /// on every display. The public calls bring up all of them, or the one used last if that is on another display.
    /// Should the private one disappear, the public ones have to do.
    static func bringToFront(_ w: AXUIElement, _ pid: pid_t, alone: Bool) {
        var number: CGWindowID = 0, process: (UInt32, UInt32) = (0, 0)
        let names = byWindowLock.withLock { alone || byWindow.contains(pid) }
        // First the app with this window, then the window within it: the other way round it may stay behind.
        let done = names && numberOf?(w, &number) == .success && processOf?(pid, &process) == noErr
            && setFront?(&process, number, 0x200) == 0 // as if the user did it
        if done {
            byWindowLock.withLock { _ = byWindow.insert(pid) }
            makeKey(&process, number)
        }
        perform(w, kAXRaiseAction)
        set(w, kAXMainAttribute, kCFBooleanTrue)
        if alone, done || NSRunningApplication(processIdentifier: pid)?.activate(options: []) == true { return }
        set(app(pid), kAXFrontmostAttribute, kCFBooleanTrue)
    }

    static func isFullScreen(_ w: AXUIElement) -> Bool { get(w, "AXFullScreen") as? Bool ?? false }

    /// Badge text of running apps as shown on the Dock, keyed by app path.
    static func dockBadges() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: dockID).first
        else { return [:] }
        var out: [String: String] = [:]
        for list in get(app(dock.processIdentifier), kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            for item in get(list, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                guard let label = get(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let url = get(item, kAXURLAttribute) as? URL else { continue }
                out[url.standardizedFileURL.path] = label
            }
        }
        return out
    }
}

/// Reports moves and resizes of one app's windows, and on request changes of their titles, on the main thread.
final class WindowObserver {
    private var observer: AXObserver?
    private let handler: () -> Void
    private let titleChanged: (() -> Void)?

    init?(pid: pid_t, titleChanged: (() -> Void)? = nil, handler: @escaping () -> Void) {
        (self.handler, self.titleChanged) = (handler, titleChanged)
        let callback: AXObserverCallback = { _, _, name, ref in
            let me = Unmanaged<WindowObserver>.fromOpaque(ref!).takeUnretainedValue()
            switch name as String {
            case kAXTitleChangedNotification: me.titleChanged?()
            // The app may be about to put another window in its place.
            case kAXUIElementDestroyedNotification: DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak me] in me?.handler() }
            default: me.handler()
            }
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return nil }
        let me = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXMainWindowChangedNotification,
                  kAXWindowCreatedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(observer, AX.app(pid), n as CFString, me)
        }
        if titleChanged != nil { AXObserverAddNotification(observer, AX.app(pid), kAXTitleChangedNotification as CFString, me) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    /// Tells when this window is closed, too. Unless it is the main one, nothing else about the app changes then.
    func watchClosing(of window: AXUIElement) {
        guard let observer else { return }
        AXObserverAddNotification(observer, window, kAXUIElementDestroyedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
    }
}
