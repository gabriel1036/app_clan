import AppKit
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

    static func get(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }

    static func element(_ e: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = get(e, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static func set(_ e: AXUIElement, _ attr: String, _ v: CFTypeRef) {
        AXUIElementSetAttributeValue(e, attr as CFString, v)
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
            // Position first: macOS clamps size against the screen the window is currently on.
            if now?.origin != r.origin { setOrigin(w, r.origin) }
            guard now?.size != r.size else { return }
            setSize(w, r.size)
            // Once more if the old size or place got in the way of the new one.
            guard let f = frame(w), f != r else { return }
            if f.size != r.size {
                // A window that reaches below the Dock's edge keeps its height when the new one would
                // end right at that edge, but takes a smaller one.
                if f.height > r.height { setSize(w, CGSize(width: r.width, height: r.height - 8)) }
                setSize(w, r.size)
            }
            if f.origin != r.origin { setOrigin(w, r.origin) }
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
        return AXUIElementCopyAttributeValue(w, kAXRoleAttribute as CFString, &v) == .invalidUIElement
    }

    enum Closing { case closed, asks, noButton }
    /// Closes a window as its red button does, which leaves the app and its other windows alone. `asks`: it is still
    /// there after a moment, as with unsaved work.
    static func close(_ w: AXUIElement, _ pid: pid_t) -> Closing {
        guard let button = element(w, kAXCloseButtonAttribute) else { return isGone(w) ? .closed : .noButton }
        let listed = isListed(w, pid)
        AXUIElementPerformAction(button, kAXPressAction as CFString)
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

    /// Whether this is the window with that number in the system's list. Should the call disappear, the
    /// place on screen tells.
    static func isWindow(_ w: AXUIElement, _ number: CGWindowID) -> Bool {
        var n: CGWindowID = 0
        if let numberOf, numberOf(w, &n) == .success { return n == number }
        guard let f = frame(w), let g = WindowFollower.frame(of: number) else { return false }
        return abs(f.minX - g.minX) < 3 && abs(f.minY - g.minY) < 3 && abs(f.width - g.width) < 3 && abs(f.height - g.height) < 3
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
