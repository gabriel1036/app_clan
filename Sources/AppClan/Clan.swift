import AppClanCore
import AppKit
import os

/// Keeps the group together: one member visible beside the bar, or two that share the place, the others hidden.
/// All state lives on the main thread; Accessibility calls run on `queue` because they can block.
///
/// Every member stands for one window. Windows of the same app lie on top of each other in the
/// member's place, the chosen one in front, because macOS can only hide the app as a whole.
final class Clan: ObservableObject {
    /// A window of a member app that has no icon yet.
    struct FreeWindow: Identifiable, Equatable {
        let id: Int
        let window: AXUIElement
        let bundleID: String, app: String, title: String
        var label: String { title.isEmpty ? String(localized: "Untitled window") : title }
    }

    @Published private(set) var state: ClanState
    @Published private(set) var activeID: String?
    /// The member shown beside the active one, or about to be, while two share the group's place.
    @Published private(set) var mateID: String?
    @Published private(set) var runningIDs: Set<String> = []
    @Published private(set) var badges: [String: String] = [:]
    /// Members macOS does not let us control yet.
    @Published private(set) var lockedIDs: Set<String> = []
    @Published private(set) var canReadDock = false
    @Published private(set) var freeWindows: [FreeWindow] = []
    /// Titles of the members' windows as last read, for the tabs. Kept in memory only.
    @Published private(set) var titles: [String: String] = [:]
    /// The same whichever side the list is on, for the search.
    private(set) var windowTitles: [String: String] = [:]

    /// Lays the shell around a member window, or what two of them take up (Accessibility coordinates).
    /// `occupied` is false while the place is empty.
    var placeShell: ((_ window: CGRect, _ occupied: Bool, _ animated: Bool) -> Void)?
    /// Puts the divider between two windows; nil takes it away.
    var placeDivider: ((_ windows: (first: CGRect, second: CGRect)?) -> Void)?
    /// Another member is about to come up over the two windows, and over the divider as well.
    var sinkDivider: (() -> Void)?
    /// Covers the member's place while the member behind it is exchanged; nil uncovers it.
    var cover: ((_ member: Member?) -> Void)?
    /// Orders the shell's panels around the given windows, front to back, or to the front when there is none.
    var stackShell: ((_ windows: [CGWindowID]) -> Void)?
    /// Keeps the list above the member window whatever is clicked, or lets it go back among the
    /// normal windows, next to the given ones.
    var raiseShell: ((_ on: Bool, _ windows: [CGWindowID]) -> Void)?
    /// Takes the shell out of sight, or back.
    var concealShell: ((_ on: Bool) -> Void)?
    /// Puts panels back that are not where they belong.
    var verifyShell: (() -> Void)?
    /// Makes the empty shell the window in use.
    var focusShell: (() -> Void)?
    var shellIsStacked: ((_ windows: [CGWindowID], _ order: [CGWindowID]) -> Bool)?
    /// Explains and asks for the Accessibility permission.
    var needTrust: ((Member) -> Void)?
    /// The member's window was closed while its app goes on with other windows.
    var windowClosed: ((Member) -> Void)?
    /// The user did something with this group.
    var used: (() -> Void)?
    /// Takes an app out of any other group before it joins this one.
    var claim: ((_ id: String) -> Void)?

    let store: ClanStore
    private let hidden: HiddenApps
    private let corner: ParkedWindows
    private let queue = DispatchQueue(label: "appclan.ax", qos: .userInteractive)
    private let log = Logger(subsystem: "dev.appclan.mac", category: "clan")
    /// Looks through the windows of all member apps, apart from `queue` so that a slow app does
    /// not hold up switching.
    private let scanQueue = DispatchQueue(label: "appclan.scan", qos: .utility)
    private var scanning = false, scanAgain = false
    /// Which window each member stands for, as far as known.
    private var bound: [String: AXUIElement] = [:]
    /// Members whose window is closed although their app is running.
    private var closedIDs: Set<String> = []
    /// Members whose window was seen to close, with the windows of the app that had no icon then: it does not
    /// stand for one of those. And since when members that go with their window have been without it.
    private var closedBeside: [String: [AXUIElement]] = [:]
    private var goingSince: [String: Date] = [:]
    private var lockedAt = Date.distantPast
    /// The window an icon will show that was not used yet.
    private var expected: [String: AXUIElement] = [:]
    /// Member apps that have windows outside the group. Hiding such an app would take those along, so only its
    /// members' windows are put out of sight: the ones in `parked`, by icon.
    private var outside: Set<String> = []
    private var parked: [String: AXUIElement] = [:] { didSet { noteParked(oldValue) } }
    /// Tells when the user goes from a window outside to one that is parked.
    private var outsideObserver: (pid: pid_t, observer: WindowObserver)?
    /// Such a window was clicked, but its app has not been read since.
    private var clickedOutside = false
    /// The window last clicked in another app: which one the user went to, before the app itself knows.
    private var lastClick: (number: CGWindowID, pid: pid_t, at: Date)?
    /// Apps opened out of sight just now, and until when they are kept there, see `openAll`.
    private var opening: [String: Date] = [:]
    private var openedAll = Date.distantPast
    /// Windows without an icon that were there before they could be added by themselves, or whose icon
    /// the user removed; and since when others have been waiting to be added.
    private var leftOut: [AXUIElement] = []
    private var waiting: [AXUIElement: Date] = [:]
    /// Apps whose windows so far are not new, although they have not been looked through yet: those that were running
    /// before the group was opened, and hidden ones.
    private var openBefore: Set<String> = []
    /// The user is dragging something onto an icon, see `spring`.
    private var carrying = false
    /// Last member shown of each app, and the active app's main window when last read.
    private var lastShown: [String: String] = [:]
    private var lastMain: AXUIElement?
    private var window: AXUIElement?
    private var windowFrame = CGRect.zero
    private struct Mate {
        let id: String, window: AXUIElement
        var frame: CGRect
    }
    /// The window beside the active one, while two members share the group's place.
    private var mate: Mate? { didSet { if mateID != mate?.id { mateID = mate?.id } } }
    private var mateObserver: WindowObserver?
    /// The pair the active member is in; the one that is shown, if two are.
    var pair: Pair? { activeID.flatMap(state.pair(of:)) }
    /// What was found out about the windows of each pair, so that they have the right sizes at once next time.
    private var fittings: [[String]: Fitting] = [:]
    /// The place both were asked to fill, and where they came to rest, the left or upper one first.
    private var area = CGRect.zero
    private var rested = (first: CGRect.zero, second: CGRect.zero)
    /// The group's place before its window, or one of the two, was zoomed.
    private var beforeZoom: CGRect?
    /// The two are being put in place, or are about to be.
    private var arranging = false
    private var arrangements = 0
    /// Where the two were seen while something moves them.
    private var seen: (CGRect, CGRect)?
    /// Since when they are there. They are at rest after `rest` in one place.
    private var seenSince = Date.distantPast
    private static let rest = 0.12
    /// Until then their apps change their windows by themselves; and how often that was undone lately.
    private var arrivingUntil = Date.distantPast
    private var undone = (times: 0, last: Date.distantPast)
    private var lifting = false
    private var divided = false { didSet { placeDivider?(divided ? rested : nil) } }
    /// The other one of a pair that has no window yet.
    private var awaited: String?
    /// Closed, minimized, hidden or quit: not shown beside another one until chosen again, or started.
    private var absent: Set<String> = []
    /// The active member's window was found and put in place (it may have been closed since).
    private var attached = false
    /// The member's window has its size and is about to appear, so there is nothing to cover.
    private var ready = false
    /// Apps that take on a new size only once they are visible.
    private var resizesLate: Set<String> = []
    /// Size of the member window when it last came to rest, and whether the user resized it since.
    private var restingSize = CGSize.zero
    private var userResized = false
    private var reading = false, readAgain = false, recheckPlanned = false
    private var observer: WindowObserver?
    private var generation = 0
    /// Window notifications before this time were caused by us.
    private var ignoreUntil = Date.distantPast
    /// The user drags the group by the list, and the member window is out of sight.
    private var dragging = false
    /// The mouse button is still down in such a drag.
    private var held = false
    /// The user drags the member window, and the shell is out of sight.
    private var concealed = false
    /// Runs while the mouse button is down on the member window.
    private var follower: WindowFollower?
    private var settle: DispatchWorkItem?
    private var fitHidden: DispatchWorkItem?
    private var timer: Timer?
    private var tokens: [NSObjectProtocol] = []
    private var clicks: Any?
    private var screens: NSObjectProtocol?
    private var knownScreens = NSScreen.screens.map(\.frame)
    /// Until then, changes of the window belong to a double click on its header.
    private var zoomingUntil = Date.distantPast
    private var levelCheckPlanned = false, titleCheckPlanned = false, scanPlanned = false
    private var canSave = true
    /// The group's file if it could not be read, where it is now. It is no longer in the way when `isSetAside`.
    private(set) var damaged: (file: URL, isSetAside: Bool)?

    /// `frame` and `side`: where a new group goes; a saved group knows its place.
    init(store: ClanStore, hidden: HiddenApps, corner: ParkedWindows, frame: CGRect? = nil, side: ListSide = .left) {
        self.store = store
        self.hidden = hidden
        self.corner = corner
        do { state = try store.load() ?? ClanState(side: side) } catch {
            state = ClanState(side: side)
            log.error("cannot read saved group: \(error.localizedDescription, privacy: .public)")
            do { damaged = (try store.setAside(), true) } catch {
                canSave = false // never overwrite a file we could not read
                damaged = (store.url, false)
                log.error("cannot set the file aside: \(error.localizedDescription, privacy: .public)")
            }
        }
        if state.frame == nil { state.frame = frame }
    }

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        tokens.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.cameToFront(app)
        })
        // Ahead of the activation, which is reported only after the window came to the front.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] in self?.clicked($0) }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshRunning() })
        }
        // Our own hiding never concerns the two that are shown.
        tokens.append(nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, self.mate != nil, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = app.bundleIdentifier, self.isShownApp(id) else { return }
            self.sync()
        })
        // The member may have come into view on a desktop where the shell is not.
        tokens.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.restack()
            // The list may still be raised from last time although another app is in front here now.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.updateLevel() }
        })
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            // macOS moves windows off a display that is gone first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.comeBackOnScreen() }
        }
        refreshRunning()
        openBefore = Set(state.members.map(\.bundleID).filter { app($0) != nil })
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.poll() }
        timer.map { RunLoop.main.add($0, forMode: .modalPanel) } // also while a dialog is open
        poll()
    }

    /// The group's window closes: let go of the apps. `start` takes them up again.
    func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        screens.map(NotificationCenter.default.removeObserver)
        screens = nil
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        timer?.invalidate()
        timer = nil
        fitHidden?.cancel()
        opening = [:]
        (leftOut, waiting, openBefore) = ([], [:], [])
        (closedBeside, goingSince) = ([:], [:])
        deactivate()
        showAll()
    }

    func setClosed(_ closed: Bool) {
        guard state.isClosed != closed else { return }
        state.isClosed = closed
        save()
    }

    func deleteSaved() {
        guard canSave else { return } // a file we could not read is the user's to deal with
        canSave = false
        do { try store.delete() } catch {
            log.error("cannot delete group: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Where the member windows go, on whichever screen the group was last on.
    var targetFrame: CGRect {
        state.frame.map { Self.resting($0, side) } ?? Layout.initialWindow(in: Self.screen(containing: nil), side)
    }

    private var side: ListSide { state.side }

    /// Moves the app list to another side. The outline of the group stays, the member window makes room.
    func setSide(_ new: ListSide) {
        guard new != side, !dragging else { return }
        let turn = {
            guard !self.dragging else { return }
            let old = self.side
            func turned(_ f: CGRect) -> CGRect { Self.resting(Layout.window(in: Layout.group(around: f, old), new), new) }
            let frame = turned(self.targetFrame)
            self.beforeZoom = self.beforeZoom.map(turned)
            self.state.side = new
            self.state.frame = frame
            self.save()
            guard let id = self.activeID, self.window != nil else { self.placeShell?(self.targetFrame, false, false); return }
            self.select(id, covered: false) // also brings the shell back into sight
        }
        guard window != nil else { return turn() }
        // Out of sight meanwhile: window and shell cannot change in the same instant.
        conceal(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: turn)
    }

    // MARK: Membership

    func add(url: URL) {
        guard url.pathExtension == "app", let b = Bundle(url: url), let id = b.bundleIdentifier,
              id != Bundle.main.bundleIdentifier else { return NSSound.beep() }
        if let own = state.members(of: id).first {
            // Adding an app again means one more of its windows.
            if let w = freeWindows.first(where: { $0.bundleID == id }) { add(window: w) } else { select(own.id) }
            return
        }
        join(id, url)
    }

    /// `window`: the one the app's icon stands for, instead of its main window.
    private func join(_ id: String, _ url: URL, window: AXUIElement? = nil) {
        claim?(id)
        let name = FileManager.default.displayName(atPath: url.path)
        if state.add(Member(bundleID: id, name: name.replacingOccurrences(of: ".app", with: ""),
                            path: url.standardizedFileURL.path)) {
            save()
        }
        refreshRunning()
        if let window { bind(id, to: window) }
        select(id)
    }

    /// Adds the window the user dropped on the list.
    func add(window number: CGWindowID, of app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, let url = app.bundleURL, !app.isTerminated else { return }
        // Without the permission the window cannot be told from the app's others.
        guard AX.canControl([id]) else { return add(url: url) }
        let pid = app.processIdentifier
        scanQueue.async {
            let w = AX.windows(pid).first { AX.isWindow($0, number) }, title = w.map(AX.title) ?? ""
            DispatchQueue.main.async {
                guard let w else { return NSSound.beep() } // a dialog or palette
                guard let first = self.state.members(of: id).first else { return self.join(id, url, window: w) }
                if let own = self.bound.first(where: { $0.value == w })?.key { return self.select(own) }
                if self.bound[first.id] == nil, self.expected[first.id] ?? w == w { self.bind(first.id, to: w); return self.select(first.id) }
                self.add(window: FreeWindow(id: Int(bitPattern: CFHash(w)), window: w, bundleID: id, app: first.name, title: title))
            }
        }
    }

    /// Gives a further window of a member app its own icon.
    func add(window w: FreeWindow) {
        if let id = giveIcon(to: w) { select(id) }
    }

    /// Returns the new icon.
    private func giveIcon(to w: FreeWindow, automatic: Bool = false) -> String? {
        guard let first = state.members(of: w.bundleID).first, !bound.values.contains(w.window) else { return nil }
        leftOut.removeAll { $0 == w.window }
        waiting[w.window] = nil
        let m = Member(bundleID: w.bundleID, name: first.name, path: first.path, key: UUID().uuidString, title: w.title, automatic: automatic)
        state.add(m)
        if bound[first.id] == nil, let e = expected[first.id], e != w.window { bind(first.id, to: e) }
        bind(m.id, to: w.window)
        freeWindows.removeAll { $0.window == w.window }
        // Next to the app's other icons.
        if let last = state.members(of: w.bundleID).dropLast().last { state.move(m.id, behind: last.id) }
        save()
        refreshRunning()
        return m.id
    }

    /// After a restart of the app its windows may have other titles. An icon that has not found its own takes any
    /// new one then, unless the user has named it.
    private func reuseIcon(for w: FreeWindow) -> String? {
        guard !bound.values.contains(w.window),
              let m = state.members(of: w.bundleID).byHandFirst.first(where: { closedIDs.contains($0.id) && closedBeside[$0.id] == nil && $0.customName == nil })
        else { return nil }
        waiting[w.window] = nil
        bind(m.id, to: w.window)
        freeWindows.removeAll { $0.window == w.window }
        return m.id
    }

    // MARK: New windows

    func addsWindows(_ m: Member) -> Bool { state.addsWindows(of: m.bundleID) }

    /// From now on: the windows that are open already are left as they are.
    func setAddsWindows(_ on: Bool, _ m: Member) {
        state.setAddsWindows(on, of: m.bundleID)
        if on {
            leaveOut(freeWindows.filter { $0.bundleID == m.bundleID }.map(\.window))
            // Those of a hidden app are seen only once it is shown.
            if app(m.bundleID)?.isHidden == true { openBefore.insert(m.bundleID) } else { openBefore.remove(m.bundleID) }
        }
        save()
    }

    private func leaveOut(_ windows: [AXUIElement]) { leftOut += windows.filter { !leftOut.contains($0) } }

    /// Gives new windows an icon once they have been open for a moment: some apps show a window for
    /// a start only, and a native tab looks like a new window until the member has followed it.
    /// `whole`: apps that listed the windows of all their icons.
    private func addNewWindows(whole: Set<String>) {
        var next: [AXUIElement: Date] = [:]
        for w in freeWindows where state.addsWindows(of: w.bundleID) && !leftOut.contains(w.window) { next[w.window] = waiting[w.window] ?? Date() }
        waiting = next
        guard !next.isEmpty else { return }
        let due = freeWindows.filter { w in
            // It may yet turn out to be the window of an icon that has none: after a start, titles come late.
            let missing = state.members(of: w.bundleID).contains { bound[$0.id] == nil && closedIDs.contains($0.id) }
            return whole.contains(w.bundleID) && next[w.window].map { Date().timeIntervalSince($0) > (missing ? 5 : 0.7) } ?? false
        }
        guard !due.isEmpty, NSEvent.pressedMouseButtons & 1 == 0, !dragging else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refreshWindows() }
            return
        }
        scanQueue.async {
            let read = due.map { (free: $0, fits: AX.isResizable($0.window), main: Self.isMain($0.window)) }
            DispatchQueue.main.async {
                guard !self.tokens.isEmpty else { return }
                for r in read {
                    guard self.state.addsWindows(of: r.free.bundleID), self.freeWindows.contains(r.free) else { continue }
                    guard r.fits else { self.leaveOut([r.free.window]); self.waiting[r.free.window] = nil; continue }
                    guard let id = self.reuseIcon(for: r.free) ?? self.giveIcon(to: r.free, automatic: true) else { continue }
                    self.log.notice("new window of \(r.free.bundleID, privacy: .public) added")
                    // The user has just opened it. Otherwise it waits behind the shown one, or hidden.
                    let active = self.activeID.flatMap(self.member)?.bundleID == r.free.bundleID
                    let apart = !self.isShownApp(r.free.bundleID) // the user is in a window outside
                    if self.attached, active || apart, r.main, self.app(id)?.isActive == true { self.select(id, covered: false) }
                    else if self.attached, self.isShownApp(r.free.bundleID) { self.putBehind(r.free.window, r.free.bundleID) }
                    else { self.tidyOutside(); self.fitHiddenSoon() }
                }
            }
        }
    }

    /// Lays a window behind the one shown of its app, which may have opened it in front of that while the user is
    /// in another app.
    private func putBehind(_ w: AXUIElement, _ bundleID: String) {
        let first = activeID.flatMap(member)?.bundleID == bundleID
        guard let shown = first ? window : mate?.window, let f = first ? windowFrame : mate?.frame else { return }
        let gen = generation, raises = app(bundleID)?.isActive == false
        queue.async {
            Self.align([w], to: f)
            guard raises else { return }
            AX.perform(shown, kAXRaiseAction)
            DispatchQueue.main.async { if gen == self.generation { self.restack() } }
        }
    }

    private static func isMain(_ w: AXUIElement) -> Bool { AX.get(w, kAXMainAttribute) as? Bool ?? false }

    /// `quietly`: another group is about to show the app, so this one does not come to the front.
    func remove(_ id: String, quietly: Bool = false) {
        guard let m = member(id) else { return }
        let app = app(id), wasPaired = state.pair(of: id) != nil
        state.remove(id)
        if let w = bound[id] { leaveOut([w]) } // or it would come back by itself
        let leaves = bound[id] != nil
        comeBack([id])
        bound[id] = nil
        closedBeside[id] = nil
        save()
        // It is outside from now on, and must not stay hidden with the others.
        if state.members(of: m.bundleID).isEmpty { outside.remove(m.bundleID) } else if leaves, !quietly {
            outside.insert(m.bundleID)
            if let app, app.isHidden, !isShownApp(m.bundleID) { putAway(app, m.bundleID) }
        }
        let sibling = state.members(of: m.bundleID).first { bound[$0.id] != nil }
        if state.members(of: m.bundleID).isEmpty, let app {
            if app.isHidden { checkOrderSoon() }
            unhide(app)
        }
        if let mate, let active = activeID, [mate.id, active].contains(id) {
            if quietly { goOn(without: id); return refreshWindows() }
            return select(id == active ? mate.id : active)
        }
        guard activeID == id else {
            if wasPaired { fitHiddenSoon() } // the other one has the whole place from now on
            return refreshWindows()
        }
        if let sibling { return select(sibling.id) }
        // The app has no window at all just now. Its next one is for the icon that is left.
        if attached, window == nil, let left = state.members(of: m.bundleID).first { activeID = left.id; return refreshWindows() }
        deactivate(); cover?(nil); placeShell?(targetFrame, false, false)
    }

    func removeApp(_ bundleID: String) {
        // The active one last, so that no other window of the app is shown in between.
        let ids = state.members(of: bundleID).map(\.id)
        (ids.filter { $0 != activeID } + ids.filter { $0 == activeID }).forEach { remove($0, quietly: true) }
    }

    /// The icon whose window was last closed from the list.
    private var closedFromList: String?
    /// It has been told to close, and neither has nor asks anything yet.
    private var closing = false

    /// Closes the window of this icon and no other: the app goes on with the rest of them.
    func closeWindow(of id: String) {
        let own = id == activeID ? window : id == mate?.id ? mate?.window : bound[id] ?? expected[id]
        guard let m = member(id), let pid = app(id)?.processIdentifier, let w = own else { return }
        log.notice("closing a window of \(m.bundleID, privacy: .public)")
        (closedFromList, closing) = (id, true)
        // On no queue of ours: an app that asks something may not answer until that is dealt with.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AX.close(w, pid)
            DispatchQueue.main.async {
                if self.closedFromList == id { self.closing = false }
                guard result != .closed else {
                    if self.isShownApp(m.bundleID) { self.windowChanged() }
                    return self.refreshWindows()
                }
                // What the app asks has to be seen, and some have the button only while the window can be seen.
                guard self.member(id) != nil else { return }
                self.select(id)
                guard result == .noButton else { return }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.6) { _ = AX.close(w, pid) }
            }
        }
    }

    private func member(_ id: String) -> Member? { state.members.first { $0.id == id } }

    /// The other icons of the same app.
    private func siblings(of m: Member) -> [Member] { state.members(of: m.bundleID).filter { $0.id != m.id } }

    func rename(_ id: String, to name: String) { state.rename(id, to: name); save() }

    func renameGroup(to name: String) { state.rename(to: name); save() }

    func setTint(_ tint: IconColor?, of id: String) { state.setTint(tint, of: id); save() }

    /// The name under an icon: the user's own, or what tells it apart from the app's first icon. nil when the
    /// icon alone is clear enough, as for that first one: it looks the same however many there are.
    func caption(_ m: Member) -> String? {
        m.customName == nil && m.number == nil ? nil : m.label(title: m.title)
    }

    /// What a tab says: like a browser's, the window's title, unless the user gave it a name.
    func tabTitle(_ m: Member) -> String {
        m.label(title: titles[m.id] ?? m.title)
    }

    var lockedApps: [String] { Set(state.members.filter { lockedIDs.contains($0.id) }.map(\.bundleID)).sorted() }

    func move(_ id: String, by offset: Int) { state.move(id, by: offset); save() }

    // MARK: Switching

    func select(index: Int) {
        if state.members.indices.contains(index) { select(state.members[index].id) }
    }

    /// The next or previous icon that can be shown right away: starting an app, or asking for the
    /// permission, would interrupt going through the group.
    func select(next forward: Bool) {
        if let m = state.neighbour(of: activeID, forward: forward, usable: { runningIDs.contains($0.id) && !lockedIDs.contains($0.id) }) {
            select(m.id)
        }
    }

    /// The member gets its size while it is still hidden, appears over the one shown so far, and
    /// only then that one is hidden, so that neither the desktop nor a wrong size is seen.
    /// `covered`: hide the exchange behind a cover if it takes long. Not used when macOS already
    /// brought the app to the front (Dock, ⌘Tab).
    func select(_ id: String, covered: Bool = true) {
        guard !dragging, let member = state.members.first(where: { $0.id == id }) else { return }
        used?()
        if closedIDs.contains(id), siblings(of: member).contains(where: { bound[$0.id] != nil }), let app = app(id), !app.isHidden {
            return lookAgain(for: member, app.processIdentifier)
        }
        if id != closedFromList { closedFromList = nil } // that one may ask first and close later
        absent.remove(id)
        if id == mate?.id, pair?.other(than: id) != nil, !arranging { turnToMate(); return focusMember() }
        opening[member.bundleID] = nil
        let changes = activeID != id || !attached
        // Another window of the app already on show just comes to the front.
        let sameApp = attached && activeID.flatMap(self.member)?.bundleID == member.bundleID
        // One of those shown so far may not answer: what is still waiting for it must not hold up this one.
        let chosen = [id, state.pair(of: id)?.other(than: id)].compactMap { $0.flatMap(app)?.processIdentifier }
        AX.unresponsive.leave(Set([activeID, mateID].compactMap { $0.flatMap(app)?.processIdentifier }).subtracting(chosen))
        deactivate()
        activeID = id
        // Without the permission the app would open wherever it likes, detached from the bar.
        // Once it is granted, `poll` selects this member again.
        guard AX.canControl([member.bundleID]) else { cover?(nil); refreshAccess(); RunLoop.main.soon { self.needTrust?(member) }; return }
        mateID = partner(of: id)?.id
        let started = Date(), gen = generation
        guard let app = app(id), !app.isTerminated else {
            // No cover: a launching app may first show a login or update window.
            cover?(nil)
            placeShell?(targetFrame, false, true)
            stackShell?([])
            open(member)
            return attach(member, gen, started, tries: 60, reopened: true)
        }
        let mayCover = covered && changes && !sameApp
        cover?(nil) // left from a switch this one interrupts
        raiseShell?(true, []) // before the window appears, or its shadow falls on the list
        attach(member, gen, started, tries: 60, reopened: false, mayCover: mayCover)
        guard mayCover else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Shell.coverAfter) {
            if gen == self.generation, !self.ready, !self.attached { self.cover?(member) }
        }
    }

    /// The window of a chosen icon is closed. Unless there is one for it by now, the user decides what becomes of the
    /// icon, and what is shown stays as it is.
    private func lookAgain(for m: Member, _ pid: pid_t) {
        let taken = Array(bound.values), title = m.title
        queue.async {
            let found = Self.pick(pid, own: nil, title: title, name: m.name, taken: taken, several: true, guess: true)
            DispatchQueue.main.async {
                guard self.member(m.id) != nil else { return }
                if let found, self.bound[m.id] == nil, !self.bound.values.contains(found) { self.bind(m.id, to: found) }
                if self.bound[m.id] != nil { return self.select(m.id) }
                if self.state.goesWithWindow(m.id) { return self.remove(m.id) }
                RunLoop.main.soon { self.windowClosed?(m) }
            }
        }
    }

    /// Once what is shown instead is in place: it would take the keyboard away from the dialog.
    private func tellClosed(_ m: Member, tries: Int = 30) {
        guard tries > 0, !attached || arranging else { return RunLoop.main.soon { self.windowClosed?(m) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.tellClosed(m, tries: tries - 1) }
    }

    /// Something is held over an icon: its app comes to the front to have it dropped there. An app that
    /// has to be started, or needs the permission, would interrupt the drag.
    func spring(to id: String) {
        guard id != activeID, id != mate?.id, runningIDs.contains(id), !lockedIDs.contains(id) else { return }
        carrying = true
        select(id)
    }

    /// Brings the shown member to the front without moving or exchanging anything. The shell never
    /// becomes active itself around a member, so pressing an empty spot of it has to do this.
    /// `activated` then restacks the shell. Without a member the shell is the window to focus.
    func focusMember() {
        used?()
        if window == nil { focusShell?() }
        guard let w = window, let id = activeID, let app = app(id),
              NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier || mate != nil || inOutside else { return }
        let pid = app.processIdentifier, alone = isOutside(id)
        raiseShell?(true, [])
        queue.async {
            AX.bringToFront(w, pid, alone: alone)
        }
    }

    /// Finds the member's window (it may still be launching), puts it in place and shows it.
    private func attach(_ member: Member, _ gen: Int, _ started: Date, tries: Int, reopened: Bool, mayCover: Bool = false) {
        guard gen == generation else { return }
        guard tries > 0 else {
            log.notice("no window found for \(member.bundleID, privacy: .public)")
            raiseShell?(false, [])
            return
        }
        // While the user drags the group its place is not known yet; that is not the app's fault.
        let left = dragging ? tries : tries - 1
        let retry = { (reopened: Bool) in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.attach(member, gen, started, tries: left, reopened: reopened, mayCover: mayCover)
            }
        }
        guard !dragging, let app = app(member.id) else { return retry(reopened) }
        let pid = app.processIdentifier, concealed = app.isHidden
        let coverFirst = mayCover && concealed && resizesLate.contains(member.bundleID)
        let others = siblings(of: member), several = !others.isEmpty
        let own = bound[member.id], title = self.member(member.id)?.title
        let taken = others.compactMap { bound[$0.id] }
        // While the app is starting, wait for the right window before settling for another one.
        let guess = !reopened || tries < 40
        let partner = partner(of: member.id).flatMap(seeker), alone = isOutside(member.id)
        queue.async {
            AX.unresponsive.lift()
            let found = Self.pick(pid, own: own, title: title, name: member.name, taken: taken, several: several, guess: guess)
            guard let w = found else {
                let live = several && taken.contains { !AX.isGone($0) }
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    if concealed { // perhaps the app only tells once it is visible
                        self.unhide(app)
                        return retry(reopened)
                    }
                    if live, !reopened {
                        self.bound[member.id] = nil
                        if self.state.goesWithWindow(member.id) { return self.remove(member.id) }
                        if let next = others.first(where: { self.bound[$0.id] != nil }) { self.select(next.id) }
                        return self.tellClosed(member)
                    }
                    // Running with every window closed: opening it again makes the app show one.
                    if !reopened { self.open(member) }
                    retry(true)
                }
                return
            }
            let full = AX.isFullScreen(w), target = DispatchQueue.main.sync { self.targetFrame }
            if !full, let other = partner?.find(besides: w) {
                return self.attach(Part(member: member, app: app, window: w, behind: taken.filter { $0 != other.window }), beside: other, gen, started)
            }
            if !full {
                AX.setFrame(w, target)
                Self.align(taken, to: target)
            }
            let early = AX.frame(w)?.size
            if coverFirst {
                DispatchQueue.main.sync { if gen == self.generation { self.cover?(member) } }
                usleep(UInt32(Shell.coverDelay * 1_000_000))
            }
            // Another member may have been chosen meanwhile; then this one stays hidden.
            let goOn = DispatchQueue.main.sync { () -> Bool in
                guard gen == self.generation else { return false }
                self.ready = true
                self.reveal(app, alone: alone)
                return true
            }
            guard goOn else { return }
            if AX.isMinimized(w) { AX.set(w, kAXMinimizedAttribute, kCFBooleanFalse) }
            var late = false
            if !full {
                AX.setFrame(w, target)
                self.bringToCurrentDesktop(w, pid, target) // also waits until the window is on screen
                Self.align(taken, to: target)
                late = concealed && AX.frame(w)?.size != early
            }
            AX.bringToFront(w, pid, alone: alone)
            let actual = full ? AX.frame(w) : self.keepOnScreen(w, asked: target)
            if !full, let actual, actual != target { Self.align(taken, to: actual) }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.window = w
                self.bind(member.id, to: w)
                self.lastShown[member.bundleID] = member.id
                self.attached = true
                self.mateID = nil // comes later, if at all
                self.ignoreUntil = Date() + 0.4
                if late { self.resizesLate.insert(member.bundleID) } else if concealed { self.resizesLate.remove(member.bundleID) }
                if !full, let actual { self.restingSize = actual.size; self.place(actual) }
                self.hideOthers()
                self.cover?(nil)
                self.restack()
                if self.held { self.parkMember() } // the drag has begun meanwhile
                if several { // the raised window may not be in front of its siblings yet
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if gen == self.generation { self.restack() } }
                }
                self.observe(pid)
                self.refreshWindows()
                self.sync() // some apps restore their own size right after being shown
                if !full { self.awaitPartner() }
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.log.notice("switched to \(member.bundleID, privacy: .public) in \(ms) ms, exact fit: \(actual == target), sized while hidden: \(concealed && !late), full screen: \(full)")
            }
        }
    }

    /// The window a member stands for. Runs on `queue`.
    private static func pick(_ pid: pid_t, own: AXUIElement?, title: String?, name: String,
                             taken: [AXUIElement], several: Bool, guess: Bool) -> AXUIElement? {
        if let own, !AX.isGone(own), several || AX.isListed(own, pid) { return own }
        let main = AX.mainWindow(pid)
        guard several else { return main }
        let free = AX.windows(pid).filter { !taken.contains($0) }
        if let i = WindowTitle.match([title], to: free.map(AX.title), app: name)[0] { return free[i] }
        guard guess else { return nil }
        return free.first { $0 == main } ?? free.first
    }

    /// Lays the app's other windows exactly behind the shown one. Runs on `queue`.
    private static func align(_ windows: [AXUIElement], to f: CGRect) {
        for w in windows where !AX.isFullScreen(w) && !AX.isMinimized(w) { AX.setFrame(w, f) }
    }

    private func bind(_ id: String, to w: AXUIElement) {
        for (other, x) in bound where other != id && x == w { bound[other] = nil }
        bound[id] = w
        closedBeside[id] = nil
        if closedIDs.remove(id) != nil { runningIDs.insert(id) }
    }

    /// The other windows of the active member's app that have an icon.
    private var windowsBehind: [AXUIElement] { activeID.map(windowsBehind) ?? [] }
    private func windowsBehind(_ id: String) -> [AXUIElement] {
        guard let m = member(id) else { return [] }
        return siblings(of: m).filter { $0.id != activeID && $0.id != mate?.id }.compactMap { bound[$0.id] }
    }

    /// Activating an app whose window is on another desktop makes macOS jump there, away from the
    /// group. There is no public call to change a window's desktop, but a window that enters a
    /// display joins the desktop shown on it, so a detour over a second display does it. With one
    /// display macOS jumps, and the shell follows (see `Shell.stack`). Runs on `queue`.
    private func bringToCurrentDesktop(_ w: AXUIElement, _ pid: pid_t, _ target: CGRect) {
        guard !isShown(w, pid) else { return }
        let detour = DispatchQueue.main.sync { () -> CGRect? in
            guard NSScreen.screensHaveSeparateSpaces else { return nil }
            let here = Self.screen(containing: target)
            return NSScreen.screens.map { Layout.flip($0.visibleFrame, primaryHeight: Self.primaryHeight) }.first { $0 != here }
        }
        if let detour {
            AX.setOrigin(w, CGPoint(x: detour.minX + 40, y: detour.minY + 40))
            AX.setFrame(w, target)
        }
        let moved = detour != nil && isShown(w, pid)
        log.notice("window was on another desktop, brought here: \(moved)")
    }

    /// Whether the window is on a desktop that is showing now. A window that was hidden or
    /// minimized takes a moment to appear, so this waits for a clear answer.
    private func isShown(_ w: AXUIElement, _ pid: pid_t, tries: Int = 40) -> Bool {
        for _ in 0..<tries {
            if let f = AX.frame(w), Self.windowNumber(pid: pid, frame: f) != nil { return true }
            if AX.unresponsive.skips(pid) { return false }
            usleep(15_000)
        }
        return false
    }

    private func observe(_ pid: pid_t) { observer = watch(pid); watchClosing() }

    private func watchClosing() {
        if let window { observer?.watchClosing(of: window) }
        if let mate { (mateObserver ?? observer)?.watchClosing(of: mate.window) }
    }

    private func watch(_ pid: pid_t) -> WindowObserver? {
        WindowObserver(pid: pid, titleChanged: side == .top ? { [weak self] in self?.titleChanged() } : nil) { [weak self] in
            self?.windowChanged()
        }
    }

    private func place(_ f: CGRect, animated: Bool = false) {
        windowFrame = f
        if divided { divided = false }
        placeShell?(besideList, true, animated)
    }

    /// Where the shell takes the member window to be. The list goes where the user moves the group,
    /// but stays on screen when the window was zoomed or tiled and leaves no room for it.
    private var besideList: CGRect {
        let screen = Self.screen(containing: windowFrame)
        if NSEvent.pressedMouseButtons & 1 != 0, !Layout.fills(windowFrame, screen, side) { return windowFrame }
        // Dropped against the menu bar, a window leaves no room for tabs until it has moved down.
        let atTop = side == .top && windowFrame.minY < Layout.window(in: screen, side).minY
        guard atTop || Layout.needsRoom(windowFrame, before: restingSize, in: screen, side) else { return windowFrame }
        return Layout.besideList(windowFrame, in: screen, side)
    }

    /// Makes room for the list, and keeps the group within reach. `asked`: the frame the window was
    /// just given; one with a large minimum size may reach past the screen's edge. Runs on `queue`.
    private func keepOnScreen(_ w: AXUIElement, asked: CGRect? = nil) -> CGRect? {
        guard let f = AX.frame(w) else { return nil }
        let (fitted, slides) = DispatchQueue.main.sync { () -> (CGRect, Bool) in
            let screen = Self.screen(containing: f)
            let side = self.side
            let fits = if let asked { f.size != asked.size && Layout.fit(asked, in: screen, side) == asked }
                else { Layout.needsRoom(f, before: self.restingSize, in: screen, side) }
            let fitted = fits ? Layout.fit(f, in: screen, side) : Self.resting(f, side)
            let slides = self.attached && fitted != f && (asked == nil || Layout.fills(f, screen, side)) && !Shell.calm
            if slides { self.ignoreUntil = Date() + 0.5 }
            if slides, asked == nil { self.place(fitted, animated: true) } // side by side with the window
            return (fitted, slides)
        }
        guard fitted != f else { return f }
        if slides { Self.slide(w, from: f, to: fitted) }
        AX.setFrame(w, fitted)
        return AX.frame(w)
    }

    /// Eases a window to where the group fits, in step with the shell. Goes by the clock, so that an app that is
    /// slow to resize takes fewer steps rather than longer. Runs on `queue`.
    private static func slide(_ w: AXUIElement, from: CGRect, to: CGRect) {
        let start = Date(), time = Shell.glideTime
        AX.withoutAnimation(w) {
            while true {
                let x = Date().timeIntervalSince(start) / time
                guard x < 1 else { return }
                let f = Layout.mix(from, to, 1 - pow(1 - x, 3))
                if from.size != to.size { AX.setSize(w, f.size) }
                AX.setOrigin(w, f.origin)
                usleep(8_000)
            }
        }
    }

    /// Puts the shell's panels directly in front of and behind the member window, so no other
    /// app's window can sit between them. A window that was just shown takes a moment to
    /// appear in the system's list, hence the retries.
    private func restack(tries: Int = 8) {
        guard window != nil, let id = activeID, let pid = app(id)?.processIdentifier else { return }
        let shown = onScreen
        if shown.count == (mate == nil ? 1 : 2) || (tries == 0 && !shown.isEmpty) {
            stackShell?(shown.map(\.number))
            // Right after a switch the app may not count as frontmost yet; do not lower the list then.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { updateLevel() }
            guard mate != nil else { return }
            // macOS may have been changing the order of the two just then.
            let gen = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                if let self, gen == self.generation { self.checkOrder() }
            }
            return
        }
        guard tries > 0 else { return }
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            if let self, gen == self.generation { self.restack(tries: tries - 1) }
        }
    }

    /// Clicking the shell, or activating App Clan, lets macOS reorder our two panels. An empty group
    /// needs nothing: its panels are attached to each other, and stacking it would fetch it from
    /// another desktop.
    func fixStacking() { restack() }

    /// The windows on screen, front to back.
    private static var windowList: [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    private static func windowNumber(pid: pid_t, frame: CGRect) -> CGWindowID? { index(in: windowList, pid: pid, frame: frame)?.number }

    private static func index(in list: [[String: Any]], pid: pid_t, frame: CGRect) -> (at: Int, number: CGWindowID)? {
        let i = list.firstIndex { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return abs(b.minX - frame.minX) < 3 && abs(b.minY - frame.minY) < 3
                && abs(b.width - frame.width) < 3 && abs(b.height - frame.height) < 3
        }
        return i.flatMap { i in (list[i][kCGWindowNumber as String] as? CGWindowID).map { (i, $0) } }
    }

    private typealias Shown = (number: CGWindowID, pid: pid_t, at: Int)
    /// The one or two windows that are shown, front to back. One that is not on screen (yet) is missing.
    private var onScreen: [Shown] { shown(in: Self.windowList) }
    private func shown(in list: [[String: Any]]) -> [Shown] {
        guard window != nil, let id = activeID else { return [] }
        let all = [(id, windowFrame)] + (mate.map { [($0.id, $0.frame)] } ?? [])
        return all.compactMap { id, frame in
            app(id).flatMap { a in Self.index(in: list, pid: a.processIdentifier, frame: frame).map { ($0.number, a.processIdentifier, $0.at) } }
        }.sorted { $0.at < $1.at }
    }

    private func deactivate() {
        generation += 1
        settle?.cancel()
        settle = nil
        if mate != nil { sinkDivider?() }
        mate = nil; mateObserver = nil; arranging = false; seen = nil; awaited = nil
        activeID = nil; window = nil; observer = nil
        follower?.stop(); follower = nil; dragging = false; conceal(false)
        attached = false; ready = false; userResized = false; lastMain = nil; clickedOutside = false
    }

    private func hideOthers() {
        if carrying {
            // What is being dragged may come from one of them, and would be lost with its window.
            if NSEvent.pressedMouseButtons & 1 != 0 {
                let gen = generation
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if gen == self.generation { self.hideOthers() } }
                return
            }
            carrying = false
        }
        for id in Set(state.members.map(\.bundleID)) {
            if isShownApp(id) { state.members(of: id).forEach { parked[$0.id] = nil }; continue } // `attach` has fetched them
            guard let a = app(id), !a.isHidden else { continue }
            putAway(a, id)
        }
        fitHiddenSoon()
    }

    // MARK: Windows outside the group

    private func isOutside(_ id: String) -> Bool { member(id).map { outside.contains($0.bundleID) } ?? false }

    /// The active app is in front, but with a window that is not the group's.
    private var inOutside: Bool { clickedOutside || lastMain.map { w in freeWindows.contains { $0.window == w } } ?? false }

    /// Takes a member app out of sight: hidden as a whole, or without the windows it has outside the group.
    private func putAway(_ app: NSRunningApplication, _ id: String) {
        let own = state.members(of: id).compactMap { m in (bound[m.id] ?? expected[m.id]).map { (id: m.id, window: $0) } }
        guard outside.contains(id), !own.isEmpty else { return hide(app, id) }
        for x in own { parked[x.id] = x.window }
        let from = targetFrame
        let spot = Layout.parking(from, screens: NSScreen.screens.map { Layout.flip($0.frame, primaryHeight: Self.primaryHeight) })
        let pid = app.processIdentifier
        queue.async {
            // macOS lets no window of a hidden app leave the screen.
            let hidden = DispatchQueue.main.sync { () -> Bool in
                guard app.isHidden, self.outside.contains(id), !self.isShownApp(id) else { return false }
                self.unhide(app)
                return true
            }
            if hidden { _ = self.isShown(own[0].window, pid) }
            for x in own {
                // It may have been chosen again meanwhile.
                guard DispatchQueue.main.sync(execute: { self.parked[x.id] == x.window && !self.isShownApp(id) }) else { continue }
                guard !AX.isFullScreen(x.window), !AX.isMinimized(x.window) else { continue }
                AX.withoutAnimation(x.window) { AX.setOrigin(x.window, spot) }
            }
        }
    }

    /// Keeps on disk which windows are in a corner, for a start after a crash.
    private func noteParked(_ before: [String: AXUIElement]) {
        for id in Set(before.keys).union(parked.keys) where before[id] != parked[id] {
            var entry: ParkedWindow?, pid: pid_t = 0
            if let w = parked[id], let number = AX.number(w), AXUIElementGetPid(w, &pid) == .success,
               let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier {
                entry = ParkedWindow(bundleID: app, pid: pid, number: number, frame: targetFrame)
            }
            note { try corner.set(entry, for: id) }
        }
    }

    /// Puts parked windows back into the group's place at once: they leave the group, or App Clan quits.
    private func comeBack(_ ids: [String]) {
        for id in ids {
            guard let w = parked.removeValue(forKey: id) else { continue }
            AX.setFrame(w, targetFrame)
        }
    }

    /// After a look through the windows: an app whose last window outside is gone is hidden like the others, and
    /// windows that have got an icon since are parked too.
    private func tidyOutside() {
        for id in Set(state.members.map(\.bundleID)) where !isShownApp(id) {
            let icons = state.members(of: id)
            guard icons.contains(where: { parked[$0.id] != nil }), let a = app(id) else { continue }
            if !outside.contains(id) {
                icons.forEach { parked[$0.id] = nil }
                if !a.isHidden { hide(a, id) } // or by the user already
                fitHiddenSoon()
            } else if icons.contains(where: { bound[$0.id] != nil && bound[$0.id] != parked[$0.id] }) { putAway(a, id) }
        }
        if let o = outsideObserver, !parked.keys.contains(where: { app($0)?.processIdentifier == o.pid }) { outsideObserver = nil }
    }

    /// The user is in a window outside the group. From there ⌘` leads to a parked one as well.
    private func watchOutside(_ id: String, _ pid: pid_t) {
        guard outsideObserver?.pid != pid else { return }
        outsideObserver = WindowObserver(pid: pid) { [weak self] in
            guard let self, !self.isShownApp(id) else { return }
            self.refreshSoon()
            self.queue.async {
                let main = AX.mainWindow(pid)
                // Closing the last one outside also leads there. Then the app is hidden instead.
                let others = AX.windows(pid).filter { !AX.isMinimized($0) }
                DispatchQueue.main.async {
                    guard !self.isShownApp(id), self.app(id)?.isActive == true, let main, others.contains(where: { !self.bound.values.contains($0) }),
                          let owner = self.parked.first(where: { $0.value == main })?.key else { return }
                    self.select(owner, covered: false)
                }
            }
        }.map { (pid, $0) }
    }

    /// Windows opened and closed outside are found soon after, not only by the next `poll`.
    private func refreshSoon() {
        guard !scanPlanned else { return }
        scanPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.scanPlanned = false
            self?.refreshWindows()
        }
    }

    /// Whether one of the shown windows is of this app.
    private func isShownApp(_ bundleID: String) -> Bool {
        [activeID, mate?.id].contains { $0.flatMap(member)?.bundleID == bundleID }
    }

    /// Gives the hidden members the group's place ahead of time, so that they appear right even
    /// when macOS shows them before we are told (Dock, ⌘Tab).
    private func fitHiddenSoon() {
        fitHidden?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let target = self.targetFrame
            let waiting = self.state.members.compactMap { m -> (AXUIElement, NSRunningApplication, CGRect)? in
                guard !self.isShownApp(m.bundleID), !self.lockedIDs.contains(m.id), let w = self.bound[m.id] ?? self.expected[m.id],
                      let a = self.app(m.id), a.isHidden else { return nil }
                return (w, a, self.place(of: m.id, in: target))
            }
            // Apart from `queue`: a slow app must not hold up switching.
            self.scanQueue.async {
                for (w, app, place) in waiting {
                    let still = DispatchQueue.main.sync { app.isHidden && self.targetFrame == target }
                    if still { Self.align([w], to: place) }
                }
            }
        }
        fitHidden = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work) // hiding takes a moment
    }

    private func hide(_ app: NSRunningApplication, _ bundleID: String) {
        note { try hidden.insert(bundleID, pid: app.processIdentifier) }
        app.hide()
    }

    private func unhide(_ app: NSRunningApplication) {
        app.unhide()
        if let id = app.bundleIdentifier { note { try hidden.remove(id) } }
    }

    /// Before a member is shown: `alone` leaves the app's other windows where they are, which `unhide` would bring up.
    private func reveal(_ app: NSRunningApplication, alone: Bool) {
        if !alone || app.isHidden { return unhide(app) }
        if let id = app.bundleIdentifier { note { try hidden.remove(id) } } // shown by the user meanwhile
    }

    private func note(_ change: () throws -> Void) {
        do { try change() } catch {
            log.error("cannot save what is hidden: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called on quit, so no window is left hidden. What the user has hidden stays so.
    func showAll() {
        comeBack(Array(parked.keys))
        outsideObserver = nil
        for id in Set(state.members.map(\.bundleID)) {
            if let app = app(id), hidden.contains(id, pid: app.processIdentifier) { unhide(app) }
        }
    }

    /// An app has come to the front. Now and then macOS tells so a moment before it counts the app as the one in
    /// front itself, so this looks again.
    private func cameToFront(_ app: NSRunningApplication, tries: Int = 4) {
        activated(app)
        updateLevel()
        guard tries > 0, NSWorkspace.shared.frontmostApplication != app else { return }
        let gen = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            if let self, gen == self.generation { self.cameToFront(app, tries: tries - 1) }
        }
    }

    private func activated(_ app: NSRunningApplication) {
        if let id = app.bundleIdentifier, isKeptBack(id) { return hide(app, id) }
        guard let id = app.bundleIdentifier, let first = state.members(of: id).first, !lockedIDs.contains(first.id),
              // A late event about an app that is no longer in front must not switch back to it.
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id else { return }
        // A window without an icon was clicked: the group stays as it is.
        let click = lastClick.flatMap { $0.pid == app.processIdentifier && Date().timeIntervalSince($0.at) < 1 ? $0.number : nil }
        if isShownApp(id) {
            if let click, outside.contains(id), !onScreen.contains(where: { $0.number == click }) {
                clickedOutside = true // until `sync` has read it from the app
                return sync()
            }
            used?()
            if activeID.flatMap(member)?.bundleID != id { turnToMate() }
            restack()
            liftMate()
            awaitPartner()
            return sync() // perhaps with another of its windows in front
        }
        guard state.members(of: id).count > 1 || outside.contains(id) else { return select(first.id, covered: false) }
        let gen = generation, pid = app.processIdentifier, looks = outside.contains(id)
        queue.async {
            let clicked = looks ? click.flatMap { n in AX.windows(pid).first { AX.isWindow($0, n) } } : nil
            // Just after coming to the front an app may still name the window used before.
            if looks, clicked == nil { usleep(100_000) }
            let main = clicked ?? AX.mainWindow(pid), title = main.map(AX.title)
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                let ids = self.state.members(of: id).map(\.id)
                if let main, self.outside.contains(id), !ids.contains(where: { (self.bound[$0] ?? self.expected[$0]) == main }),
                   self.freeWindows.contains(where: { $0.window == main }) || ids.allSatisfy({ self.bound[$0] != nil }) {
                    self.log.notice("a window of \(id, privacy: .public) outside the group is in use")
                    if self.attached { self.putAway(app, id) }
                    return self.watchOutside(id, pid)
                }
                let shown = ids.first { main != nil && self.bound[$0] == main } ?? self.heir(id, title) ?? ids.first { $0 == self.lastShown[id] } ?? ids.first
                if let shown { self.select(shown, covered: false) }
            }
        }
    }

    private func open(_ m: Member, hidden: Bool = false, activates: Bool = true, done: @escaping (NSRunningApplication?) -> Void = { _ in }) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = activates && !hidden
        config.hides = hidden
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: m.bundleID) ?? URL(fileURLWithPath: m.path)
        NSWorkspace.shared.openApplication(at: url, configuration: config) { [log] app, error in
            if let error { log.error("cannot open \(m.bundleID, privacy: .public): \(error.localizedDescription, privacy: .public)") }
            DispatchQueue.main.async { done(app) }
        }
    }

    // MARK: Opening the whole group

    var canOpenMore: Bool { state.members.contains { app($0.id) == nil } }

    /// Opens the apps that are not running, out of sight like every member that is not the chosen one.
    func openAll() {
        openedAll = Date()
        for id in Set(state.members.map(\.bundleID)) where app(id) == nil && opening[id] == nil {
            guard let m = state.members(of: id).first else { continue }
            opening[id] = .distantFuture
            open(m, hidden: true) { [weak self] app in
                guard let self, self.opening[id] != nil else {
                    // Chosen by the user meanwhile, or the group was closed.
                    if let self, let app, self.tokens.isEmpty { self.unhide(app) }
                    return
                }
                self.opening[id] = app == nil ? nil : Date() + 6
                if let app { self.keepBack(app, id) }
            }
        }
    }

    /// Some apps come up by themselves once they have started, or again with their first window.
    private func keepBack(_ app: NSRunningApplication, _ id: String) {
        guard let until = opening[id], !app.isTerminated else { return }
        guard !state.members(of: id).isEmpty else { opening[id] = nil; return unhide(app) }
        note { try hidden.insert(id, pid: app.processIdentifier) } // opened hidden: ours to show again
        if !app.isHidden { app.hide() }
        guard Date() < until else { opening[id] = nil; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.keepBack(app, id) }
    }

    /// Whether an app that comes to the front does so by itself while the group is being opened, not
    /// because the user went to it in the Dock or with ⌘Tab.
    private func isKeptBack(_ id: String) -> Bool {
        guard opening[id] != nil else { return false }
        let limit = min(1, Date().timeIntervalSince(openedAll) - 0.1) // the click on the menu does not count
        return ![CGEventType.leftMouseDown, .flagsChanged].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < limit
        }
    }

    // MARK: Moving together

    /// Whether this is the window the group shows, or one of the same app right behind it.
    func shows(_ bundleID: String, _ f: CGRect) -> Bool {
        guard window != nil else { return false }
        return [(activeID, windowFrame), (mate?.id, mate?.frame ?? .null)].contains { id, frame in
            id.flatMap(member)?.bundleID == bundleID && abs(f.minX - frame.minX) < 3 && abs(f.minY - frame.minY) < 3
        }
    }

    /// Where the member window is, or would be. Two of them count as one.
    var currentFrame: CGRect { window == nil ? targetFrame : mate == nil ? windowFrame : area }
    /// The active member's window alone.
    var activeFrame: CGRect { windowFrame }

    /// The user drags the group by the list. Until `endDrag` the member window is left alone.
    func beginDrag() {
        focusMember()
        (dragging, held) = (true, true)
        settle?.cancel()
    }

    /// Takes the member window out of sight, once a picture is in its place.
    func parkMember() {
        if let w = window { park([w] + windowsBehind, from: windowFrame) { self.held } }
        parkMate { self.held }
    }

    private func parkMate(while moving: @escaping () -> Bool) {
        if let mate { park([mate.window] + windowsBehindMate, from: mate.frame, while: moving) }
    }

    /// Takes windows out of sight while the group moves. Hiding the app instead would make another one
    /// active. macOS keeps a window from leaving the screens altogether, so a point of it stays in a corner.
    private func park(_ windows: [AXUIElement], from f: CGRect, while moving: @escaping () -> Bool) {
        guard !windows.isEmpty else { return }
        let gen = generation
        let spot = Layout.parking(f, screens: NSScreen.screens.map { Layout.flip($0.frame, primaryHeight: Self.primaryHeight) })
        queue.async {
            guard DispatchQueue.main.sync(execute: { moving() && gen == self.generation }) else { return }
            for x in windows where !AX.isFullScreen(x) && !AX.isMinimized(x) { AX.withoutAnimation(x) { AX.setOrigin(x, spot) } }
        }
    }

    /// Puts the member window where the group was dropped, or as near as it stays within reach, then
    /// calls `uncover`. `slide` moves the shell there first and tells how long that takes.
    func endDrag(at origin: CGPoint, slide: (CGRect) -> TimeInterval, uncover: @escaping () -> Void) {
        held = false
        guard let w = window, let pid = activeID.flatMap(app)?.processIdentifier else {
            // An empty group, or the app quit meanwhile.
            let target = Self.resting(CGRect(origin: origin, size: targetFrame.size), side)
            DispatchQueue.main.asyncAfter(deadline: .now() + slide(target)) {
                // An app that was starting is there now.
                guard self.window == nil else { return self.endDrag(at: target.origin, slide: { _ in 0 }, uncover: uncover) }
                self.dragging = false
                self.state.frame = target
                self.beforeZoom = nil
                uncover()
                self.placeShell?(target, false, false)
                self.stackShell?([])
                self.save()
                // Whatever was put off meanwhile: the app may have opened a window.
                self.sync()
            }
            return
        }
        if mate != nil { return endDragOfTwo(at: origin, slide: slide, uncover: uncover) }
        let gen = generation, behind = windowsBehind, started = Date()
        let target = Self.resting(CGRect(origin: origin, size: windowFrame.size), side)
        queue.asyncAfter(deadline: .now() + slide(target)) {
            AX.setFrame(w, target)
            let actual = AX.frame(w) ?? target
            Self.align(behind, to: actual)
            _ = self.isShown(w, pid, tries: 12)
            DispatchQueue.main.async {
                uncover()
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.log.notice("group dropped, member back in \(ms) ms, exact fit: \(actual == target)")
                guard gen == self.generation else { return }
                self.dragging = false
                self.ignoreUntil = Date() + 0.3
                self.state.frame = CGRect(origin: actual.origin, size: self.targetFrame.size)
                self.beforeZoom = nil
                self.restingSize = actual.size
                self.userResized = false
                self.place(actual, animated: actual.origin != target.origin)
                self.restack()
                self.save()
                self.fitHiddenSoon()
                // Whatever was put off meanwhile: another member may have come to the front.
                if let front = NSWorkspace.shared.frontmostApplication { self.activated(front) }
            }
        }
    }

    /// A display was added, taken away or changed: the group is shown whole again, list included.
    private func comeBackOnScreen() {
        let now = NSScreen.screens.map(\.frame)
        guard now != knownScreens, screens != nil, !dragging else { return } // also sent for the Dock
        knownScreens = now
        for id in Set(parked.keys.compactMap { member($0)?.bundleID }) { app(id).map { putAway($0, id) } }
        if mate != nil { return arrange(in: area) }
        let f = currentFrame, target = Layout.fit(f, in: Self.screen(containing: f), side)
        beforeZoom = nil
        state.frame = Layout.fit(CGRect(origin: target.origin, size: targetFrame.size), in: Self.screen(containing: target), side)
        save()
        guard let w = window else { placeShell?(targetFrame, false, true); return }
        queue.async {
            guard !AX.isFullScreen(w) else { return }
            let now = AX.frame(w) ?? f
            let to = DispatchQueue.main.sync { () -> CGRect in
                let to = Layout.fit(now, in: Self.screen(containing: now), self.side)
                if self.window == w, to != now { self.ignoreUntil = Date() + 0.5; self.place(to, animated: true) }
                return to
            }
            if to != now, !Shell.calm { Self.slide(w, from: now, to: to) }
            AX.setFrame(w, to)
            guard let actual = AX.frame(w) else { return }
            DispatchQueue.main.async {
                guard self.window == w else { return }
                self.restingSize = actual.size
                self.place(actual, animated: true)
                self.settleSoon()
            }
        }
    }

    /// The mouse went down on the member window: perhaps the user is about to drag it. The shell is
    /// out of sight while the window moves, and follows while it is resized. The app's other windows
    /// behind it would come to light where it was; they are laid behind it again once it is at rest.
    private func follow(_ number: CGWindowID) {
        follower?.stop()
        var changed = false
        follower = WindowFollower(number, changed: { [weak self] f in
            guard let self, f != self.windowFrame else { return }
            if !changed {
                self.park(self.windowsBehind, from: self.windowFrame) { self.follower != nil }
                if self.mate != nil { self.divided = false }
            }
            changed = true
            if self.concealed { self.windowFrame = f; return }
            if f.size == self.windowFrame.size {
                self.windowFrame = f
                self.conceal(true)
                self.parkMate { self.follower != nil } // it comes back beside this one
            } else {
                self.userResized = true
                if self.mate != nil { self.pull(to: f) } else { self.place(f) }
            }
        }, ended: { [weak self] in
            guard let self else { return }
            self.follower = nil
            if changed, self.mate != nil { return self.letGo(number) }
            if changed {
                self.place(self.windowFrame)
                self.restack()
                self.conceal(false)
                self.settleSoon(after: 0.15) // the app has word of the user's move by then, see `Layout.agreed`
            }
            self.sync()
        })
    }

    private func conceal(_ on: Bool) {
        guard on != concealed else { return }
        concealed = on
        concealShell?(on)
    }

    /// The member window moved, changed size, or was replaced: by the user or by the app itself.
    private func windowChanged() {
        guard follower == nil, !dragging else { return } // looks again when the button is up
        updateLevelSoon()
        if [activeID, mate?.id].contains(where: { $0.flatMap(member).map(addsWindows) ?? false }) { refreshWindows() } else { refreshSoon() }
        if Date() > ignoreUntil, NSEvent.pressedMouseButtons & 1 != 0 { userResized = true }
        sync()
    }

    /// Brings the shell in line with the member window. Notifications arrive faster than windows
    /// can be read, so there is one read at a time and one more after the last notification.
    private func sync() {
        guard attached, follower == nil, !dragging, !arranging else { return }
        let gen = generation, wait = ignoreUntil.timeIntervalSinceNow
        if wait > 0 {
            // Our own change is still settling. Look afterwards, or the app's reply to it is lost.
            guard !recheckPlanned else { return }
            recheckPlanned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.05) {
                self.recheckPlanned = false
                self.sync()
            }
            return
        }
        guard !reading else { readAgain = true; return }
        // Only now: the active one may have changed since this was asked for, as when one of two is closed.
        guard let pid = activeID.flatMap(app)?.processIdentifier else { return }
        reading = true
        if let mate { return syncTwo(mate, gen) }
        let old = window, target = targetFrame
        let active = activeID.flatMap(member)
        let others = active.map(siblings) ?? [], several = !others.isEmpty
        let behind = others.compactMap { m in bound[m.id].map { (id: m.id, window: $0) } }
        queue.async {
            // Stay with the window we have; another one takes over only when it is gone, so that
            // opening a settings window does not pull the shell away.
            var w = old
            if let o = old, AX.isGone(o) || AX.isMinimized(o) { w = nil }
            let main = AX.mainWindow(pid).flatMap { AX.isMinimized($0) ? nil : $0 }
            let title = old == nil && several ? main.map(AX.title) : nil
            if let main, w == nil || (!several && main != w && !AX.isListed(w!, pid)) { w = main }
            let other = behind.first { $0.window == main }?.id
            let replaced = w != old
            let full = w.map(AX.isFullScreen) ?? false
            if let w, replaced, other == nil, !full { AX.setFrame(w, target) }
            let f = w.flatMap { replaced && other == nil && !full ? self.keepOnScreen($0, asked: target) : AX.frame($0) }
            DispatchQueue.main.async {
                self.reading = false
                defer { if self.readAgain { self.readAgain = false; if gen == self.generation { self.sync() } } }
                guard gen == self.generation, self.follower == nil, !self.dragging, Date() > self.ignoreUntil, !(replaced && self.isAway) else { return }
                // The user went to another window that has its own icon, or closed this one.
                let turned = self.lastMain != nil && main != self.lastMain
                    && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                (self.lastMain, self.clickedOutside) = (main, false)
                self.updateLevelSoon() // lower while the user is in a window outside
                // It may have got its icon just now.
                let owner = other ?? (replaced ? self.bound.first { $0.value == w && $0.key != self.activeID }?.key : nil)
                if let owner, replaced || turned { return self.select(owner, covered: false) }
                guard let w else {
                    if old != nil { self.window = nil; self.placeShell?(self.targetFrame, false, true) }
                    return
                }
                // The app had no window for a while. This one may be for another icon, or belong beside another member.
                if old == nil, let id = self.activeID, let app = self.member(id)?.bundleID {
                    let next = self.heir(app, title) ?? id
                    if next != id || self.partner(of: id) != nil { self.bind(next, to: w); return self.select(next, covered: false) }
                }
                guard !full, let f else { return }
                if w != old {
                    self.log.notice("following another window of the active member")
                    self.window = w
                    self.watchClosing()
                    if let id = self.activeID { self.bind(id, to: w) }
                    self.ignoreUntil = Date() + 0.4
                    self.restingSize = f.size
                    self.place(f, animated: true)
                    self.restack()
                } else if f != self.windowFrame {
                    let fills = Layout.fills(f, Self.screen(containing: f), self.side)
                    self.place(f, animated: fills || Date() < self.zoomingUntil)
                    if several { self.queue.async { Self.align(behind.map(\.window), to: f) } }
                    self.settleSoon(after: fills ? 0.08 : 0.35) // make room for the list at once
                }
            }
        }
    }

    /// When movement stops: make sure bar and window are both on screen, then remember the place.
    private func settleSoon(after delay: TimeInterval = 0.35) {
        settle?.cancel()
        let gen = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, gen == self.generation else { return }
            self.settle = nil
            // Still held by the user: wait, or we would pull the window out of their hand.
            if NSEvent.pressedMouseButtons & 1 != 0 { return self.settleSoon() }
            guard let w = self.window else { return }
            let behind = self.windowsBehind, clicked = Date() < self.zoomingUntil + 0.5
            self.queue.async {
                guard !AX.isFullScreen(w), let f = AX.frame(w) else { return }
                let back = DispatchQueue.main.sync { () -> CGRect? in
                    guard gen == self.generation else { return nil }
                    let resized = abs(f.width - self.restingSize.width) > 1 || abs(f.height - self.restingSize.height) > 1
                    let zoom = Layout.zoom(self.targetFrame, before: self.beforeZoom, to: f, resized: resized, clicked: clicked,
                                           in: Self.screen(containing: f), self.side)
                    self.beforeZoom = zoom.before
                    if clicked { self.zoomingUntil = .distantPast } // what still comes belongs to this one
                    guard let back = zoom.back else { return nil }
                    self.ignoreUntil = Date() + 0.5
                    self.state.frame = back
                    self.restingSize = back.size
                    self.place(back, animated: true) // side by side with the window
                    return back
                }
                if let back {
                    if !Shell.calm { Self.slide(w, from: f, to: back) }
                    AX.setFrame(w, back)
                }
                let actual = self.keepOnScreen(w, asked: back) ?? back ?? f
                Self.align(behind, to: actual)
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.ignoreUntil = Date() + 0.3
                    // Zoomed or tiled by macOS: as deliberate as dragging the edge.
                    let filled = back == nil && f.height >= Self.screen(containing: f).height - 2
                    let group = Layout.groupFrame(self.targetFrame.size, before: self.restingSize, after: actual, byUser: self.userResized || filled)
                    self.log.notice("window came to rest at \(Int(actual.width))x\(Int(actual.height)), group is \(Int(group.width))x\(Int(group.height))")
                    self.state.frame = group
                    self.restingSize = actual.size
                    self.userResized = false
                    self.place(actual, animated: actual != f)
                    self.save()
                    self.fitHiddenSoon()
                }
            }
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: Two members at once

    /// Shows a member beside another one, from now on whenever one of the two is chosen.
    func show(_ id: String, beside other: String) {
        guard let m = member(id), !dragging else { return }
        guard AX.canControl([m.bundleID]) else { refreshAccess(); RunLoop.main.soon { self.needTrust?(m) }; return }
        state.show(id, beside: other)
        absent.subtract([id, other])
        save()
        select(id)
    }

    /// One of a pair is shown alone again. The other one is hidden like the rest of the group.
    func endPair(keeping id: String) {
        state.pair(of: id).map { absent.subtract([$0.first, $0.second]) }
        state.endPair(of: id)
        save()
        select(id)
    }

    func swapPair(of id: String) { changePair(of: id) { $0.swap() } }
    func stackPair(of id: String, _ on: Bool) { changePair(of: id) { $0.isStacked = on } }
    /// Divides the place of the two that are shown. `share`: of the first one.
    func divide(_ share: CGFloat) { activeID.map { changePair(of: $0) { $0.share = share } } }

    private func changePair(of id: String, _ change: (inout Pair) -> Void) {
        state.changePair(of: id, change)
        save()
        if mate != nil, pair?.other(than: id) != nil { arrange(in: area) } else { fitHiddenSoon() }
    }

    /// Where the divider would be if it were let go at `p`, and how much the first one would get.
    func divider(at p: CGPoint) -> (share: CGFloat, frame: CGRect)? {
        guard let pair, mate != nil else { return nil }
        // The line stops where one of the two gets no smaller.
        let known = fittings[[pair.first, pair.second]].flatMap { $0.isStacked == pair.isStacked ? $0.least : nil } ?? (0, 0)
        let share = Split.share(at: p, in: area, stacked: pair.isStacked, least: known)
        let f = Fitting(in: area, share: share, stacked: pair.isStacked, room: area)
        return (share, Split.divider(in: rested.first.union(rested.second), after: f.first, before: f.second, stacked: pair.isStacked))
    }

    private var dividerFrame: CGRect {
        Split.divider(in: rested.first.union(rested.second), after: rested.first, before: rested.second, stacked: pair?.isStacked ?? false)
    }

    /// The member that shares the place with this one.
    private func partner(of id: String) -> Member? {
        state.pair(of: id)?.other(than: id).flatMap { absent.contains($0) ? nil : member($0) }
    }

    private func fitting(_ pair: Pair, in area: CGRect, _ room: CGRect) -> Fitting {
        Fitting(in: area, share: pair.share, stacked: pair.isStacked, room: room, known: fittings[[pair.first, pair.second]])
    }

    /// The other windows of the mate's app that have an icon. Those of the active one's app lie behind that one.
    private var windowsBehindMate: [AXUIElement] {
        guard let id = mate?.id, member(id)?.bundleID != activeID.flatMap(member)?.bundleID else { return [] }
        return windowsBehind(id)
    }

    /// A place for two windows, and the room it is in. It is always entirely on screen: elsewhere one of them
    /// could end up out of sight.
    private func roomForTwo(_ f: CGRect) -> (area: CGRect, room: CGRect) {
        let screen = Self.screen(containing: f)
        let whole = CGRect(x: f.minX.rounded(), y: f.minY.rounded(), width: f.width.rounded(), height: f.height.rounded())
        return (Layout.fit(whole, in: screen, side), Layout.window(in: screen, side))
    }

    /// Where a hidden member will appear: in the whole place, or its part of it.
    private func place(of id: String, in target: CGRect) -> CGRect {
        guard let pair = state.pair(of: id), let other = partner(of: id), runningIDs.contains(other.id) else { return target }
        let (area, room) = roomForTwo(target), f = fitting(pair, in: area, room)
        return pair.first == id ? f.first : f.second
    }

    /// One of two windows that are about to share the place.
    private struct Part {
        let member: Member, app: NSRunningApplication, window: AXUIElement
        /// The app's other windows that have an icon.
        let behind: [AXUIElement]
        var pid: pid_t { app.processIdentifier }
    }

    /// Finds the window of the member to be shown beside another one.
    private struct Seeker {
        let member: Member, app: NSRunningApplication, own: AXUIElement?, others: [AXUIElement], several: Bool
        /// Runs on `queue`.
        func find(besides w: AXUIElement) -> Part? {
            let found = Clan.pick(app.processIdentifier, own: own, title: member.title, name: member.name, taken: others + [w], several: several, guess: true)
            guard let found, found != w, !AX.isFullScreen(found) else { return nil }
            return Part(member: member, app: app, window: found, behind: others.filter { $0 != w && $0 != found })
        }
    }

    private func seeker(for m: Member) -> Seeker? {
        guard AX.canControl([m.bundleID]), let app = app(m.id) else { return nil }
        let others = siblings(of: m)
        return Seeker(member: m, app: app, own: bound[m.id], others: others.compactMap { bound[$0.id] }, several: !others.isEmpty)
    }

    /// The second half of `attach` for two windows that share the place. Runs on `queue`.
    private func attach(_ me: Part, beside other: Part, _ gen: Int, _ started: Date) {
        let same = me.pid == other.pid, alone = DispatchQueue.main.sync { self.isOutside(me.member.id) }
        /// Not if it was ended meanwhile: then the chosen one is shown alone. Runs on the main queue.
        func stillWanted() -> Bool {
            guard gen == self.generation else { return false }
            if self.pair?.other(than: me.member.id) == other.member.id { return true }
            DispatchQueue.main.async { if gen == self.generation { self.select(me.member.id, covered: false) } }
            return false
        }
        let plan = DispatchQueue.main.sync { () -> (pair: Pair, fitting: Fitting, hidden: (Bool, Bool))? in
            guard stillWanted(), let pair = self.pair else { return nil }
            let (area, room) = self.roomForTwo(self.targetFrame)
            return (pair, self.fitting(pair, in: area, room), (me.app.isHidden, other.app.isHidden))
        }
        guard let plan else { return }
        let first = plan.pair.first == me.member.id
        var f = plan.fitting
        // Out of sight they get their sizes ahead of time. One that is visible waits until the other one is there.
        if plan.hidden.0 { AX.setFrame(me.window, first ? f.first : f.second) }
        if plan.hidden.1 { AX.setFrame(other.window, first ? f.second : f.first) }
        // Another member may have been chosen meanwhile; then these stay hidden.
        let goOn = DispatchQueue.main.sync { () -> Bool in
            guard gen == self.generation else { return false }
            self.ready = true
            self.reveal(me.app, alone: alone)
            if !same { self.reveal(other.app, alone: self.isOutside(other.member.id)) }
            return true
        }
        guard goOn else { return }
        for w in [me.window, other.window] where AX.isMinimized(w) { AX.set(w, kAXMinimizedAttribute, kCFBooleanFalse) }
        if plan.hidden.0 { AX.setFrame(me.window, first ? f.first : f.second) }
        if plan.hidden.1 { AX.setFrame(other.window, first ? f.second : f.first) }
        bringToCurrentDesktop(me.window, me.pid, first ? f.first : f.second) // also waits until the window is on screen
        bringToCurrentDesktop(other.window, other.pid, first ? f.second : f.first)
        // Once the app is in front, the other one comes up right behind it. Within one app the last one wins.
        if same { AX.perform(other.window, kAXRaiseAction) }
        AX.bringToFront(me.window, me.pid, alone: alone)
        if !same {
            AX.perform(other.window, kAXRaiseAction)
            AX.set(other.window, kAXMainAttribute, kCFBooleanTrue)
        }
        let (a, b) = Self.lay(first ? me.window : other.window, first ? other.window : me.window, &f)
        Self.align(me.behind, to: first ? a : b)
        if !same { Self.align(other.behind, to: first ? b : a) }
        let fitted = f, exact = a == f.first && b == f.second
        DispatchQueue.main.async {
            self.fittings[[plan.pair.first, plan.pair.second]] = fitted
            guard stillWanted() else { return }
            for p in [other, me] {
                self.bind(p.member.id, to: p.window)
                self.lastShown[p.member.bundleID] = p.member.id
            }
            self.window = me.window
            self.mate = Mate(id: other.member.id, window: other.window, frame: first ? b : a)
            self.area = fitted.area
            self.attached = true
            self.ignoreUntil = Date() + 0.4
            (self.arrivingUntil, self.undone.times) = (Date() + 2, 0)
            self.placeTwo(a, b)
            if self.pair != plan.pair { self.arrange(in: self.area) } // changed meanwhile
            self.hideOthers()
            self.cover?(nil)
            self.restack()
            if self.held { self.parkMember() } // the drag has begun meanwhile
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if gen == self.generation { self.restack(); self.liftMate() } }
            self.mateObserver = same ? nil : self.watch(other.pid)
            self.observe(me.pid)
            self.refreshWindows()
            self.sync() // some apps restore their own size right after being shown
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            self.log.notice("switched to \(me.member.bundleID, privacy: .public) beside \(other.member.bundleID, privacy: .public) in \(ms) ms, exact fit: \(exact)")
        }
    }

    /// The other one of a pair may have to be started, or has no window yet: it is shown once it has one. Not while
    /// the user is in some other app, which would lose the focus; `activated` comes back to it.
    private func awaitPartner(tries: Int = 60, opened: Bool = false) {
        guard attached, mate == nil, let w = window, let id = activeID, let other = partner(of: id), !lockedIDs.contains(other.id),
              tries < 60 || awaited == nil else { return }
        awaited = nil
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard front == member(id)?.bundleID || front == other.bundleID else { return }
        guard tries > 0 else {
            log.notice("no window found for \(other.bundleID, privacy: .public), to be shown beside the active one")
            absent.insert(other.id)
            return
        }
        awaited = other.id
        let gen = generation, seeker = seeker(for: other)
        queue.async {
            let found = seeker?.find(besides: w) != nil
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                if found, !self.dragging { return self.select(id, covered: false) }
                if !opened { self.open(other, activates: false) }
                else if let app = seeker?.app, app.isHidden { self.unhide(app) } // perhaps it only tells once it is visible
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if gen == self.generation { self.awaitPartner(tries: tries - 1, opened: true) }
                }
            }
        }
    }

    /// One of the two was closed, minimized, hidden or is no member any more: the other one has the whole place.
    /// That does not bring it to the front.
    private func goOn(without id: String) {
        guard mate != nil else { return }
        // An app stays in front without its window, and would get what is typed. One closed from the list hands over.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let handsOver = activeID == id && closedFromList == id && front != nil && front == app(id)?.processIdentifier
        closedFromList = nil
        if activeID == id { turnToMate() }
        mate = nil; mateObserver = nil; seen = nil; arranging = false; divided = false
        arrangements += 1
        absent.insert(id)
        // Its app may have more windows in the group, which lay behind it.
        func putRestAway() {
            guard let gone = member(id), !isShownApp(gone.bundleID), siblings(of: gone).contains(where: { bound[$0.id] != nil }),
                  let app = app(id), !app.isHidden else { return }
            putAway(app, gone.bundleID)
        }
        guard let w = window else { return putRestAway() }
        let gen = generation, target = targetFrame, from = windowFrame, behind = windowsBehind
        let next = handsOver ? activeID.flatMap(app)?.processIdentifier : nil, alone = activeID.map(isOutside) ?? false
        log.notice("the other window is gone, this one takes the whole place")
        windowFrame = target
        guard !dragging else { return putRestAway() } // put in place when the group is dropped
        ignoreUntil = Date() + 1
        queue.async {
            if let next { AX.bringToFront(w, next, alone: alone) }
            guard !AX.isFullScreen(w) else { return }
            if !Shell.calm { Self.slide(w, from: from, to: target) }
            AX.setFrame(w, target)
            let actual = self.keepOnScreen(w, asked: target) ?? target
            Self.align(behind, to: actual)
            DispatchQueue.main.async {
                guard gen == self.generation, self.mate == nil, self.window == w else { return }
                self.ignoreUntil = Date() + 0.4
                self.restingSize = actual.size
                self.place(actual, animated: true)
                self.restack()
                self.conceal(false)
                putRestAway() // not before the one that is left is in front and has the place
                self.fitHiddenSoon()
            }
        }
    }

    /// The user went to the other of the two windows.
    private func turnToMate() {
        guard let other = mate, let w = window, let id = activeID else { return }
        mate = Mate(id: id, window: w, frame: windowFrame)
        (activeID, window, windowFrame, restingSize) = (other.id, other.window, other.frame, other.frame.size)
        if mateObserver != nil { swap(&observer, &mateObserver) } // one is enough for two windows of one app
        if let m = member(other.id) { lastShown[m.bundleID] = m.id }
        lastMain = other.window
        ignoreUntil = max(ignoreUntil, Date() + 0.2) // until macOS has turned to it as well
    }

    /// macOS brings only the clicked window, or one app, to the front. The other of the two comes along, right
    /// behind it, if another app's window lies over it. Raised while macOS is still bringing the active one to the
    /// front, it can end up behind the others all the same: hence `tries`.
    private func liftMate(tries: Int = 2) {
        guard let mate, let w = window, let pid = activeID.flatMap(app)?.processIdentifier, let other = app(mate.id)?.processIdentifier,
              !lifting, !arranging, !inOutside, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
        let list = Self.windowList, same = pid == other
        guard let at = Self.index(in: list, pid: other, frame: mate.frame)?.at else { return }
        let over = list.prefix(at).contains { w in
            guard let owner = w[kCGWindowOwnerPID as String] as? pid_t, ![pid, other, getpid()].contains(owner),
                  w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return b.intersects(mate.frame)
        }
        guard over else { return }
        lifting = true
        let gen = generation
        // Within one app raising a window also turns to it, and a press in progress would be lost.
        guard !same || NSEvent.pressedMouseButtons & 1 == 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.lifting = false; if gen == self.generation { self.liftMate(tries: tries) } }
            return
        }
        if same { ignoreUntil = max(ignoreUntil, Date() + 0.3) }
        queue.async {
            AX.perform(mate.window, kAXRaiseAction)
            if same {
                AX.perform(w, kAXRaiseAction)
                AX.set(w, kAXMainAttribute, kCFBooleanTrue)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.lifting = false
                guard gen == self.generation else { return }
                self.restack()
                guard tries > 0 else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if gen == self.generation { self.liftMate(tries: tries - 1) } }
            }
        }
    }

    /// Takes note of where the two are and lays the shell around them.
    private func placeTwo(_ first: CGRect, _ second: CGRect, animated: Bool = true) {
        guard let pair, mate != nil else { return }
        let mine = pair.first == activeID
        rested = (first, second)
        windowFrame = mine ? first : second
        mate?.frame = mine ? second : first
        (restingSize, userResized, seen) = (windowFrame.size, false, nil)
        placeShell?(first.union(second), true, animated)
        divided = true
    }

    /// Puts the two in place and lays the shell around them. `resized`: the whole group gets this size.
    /// `slides`: eases the active one there from wherever macOS has put it.
    private func arrange(in wanted: CGRect, resized: Bool = false, slides: Bool = false) {
        guard let mate, let w = window, let pair, activeID.flatMap(app) != nil else { return }
        let (wanted, room) = roomForTwo(wanted), mine = pair.first == activeID, behind = (windowsBehind, windowsBehindMate)
        var f = fitting(pair, in: wanted, room)
        arranging = true
        arrangements += 1
        let gen = generation, count = arrangements, slides = slides && !Shell.calm
        if slides { placeShell?(f.first.union(f.second), true, true) }
        queue.async {
            if slides {
                // The other one first: it lies beneath and is uncovered.
                AX.setFrame(mate.window, mine ? f.second : f.first)
                if let now = AX.frame(w) { Self.slide(w, from: now, to: mine ? f.first : f.second) }
            }
            let (a, b) = Self.lay(mine ? w : mate.window, mine ? mate.window : w, &f)
            Self.align(behind.0, to: mine ? a : b)
            Self.align(behind.1, to: mine ? b : a)
            let fitted = f, area = f.area
            DispatchQueue.main.async {
                self.fittings[[pair.first, pair.second]] = fitted
                guard gen == self.generation, count == self.arrangements, self.mate != nil else { return }
                self.arranging = false
                self.area = area
                self.ignoreUntil = Date() + 0.3
                self.state.frame = CGRect(origin: area.origin, size: resized ? area.size : self.targetFrame.size)
                self.placeTwo(a, b)
                self.restack()
                self.conceal(false)
                self.save()
                self.fitHiddenSoon()
                self.sync() // an app may answer late
                self.log.notice("two windows at \(Int(a.width))x\(Int(a.height)) and \(Int(b.width))x\(Int(b.height)), place is \(Int(area.width))x\(Int(area.height))")
            }
        }
    }

    /// Gives two windows their places, and others if one does not get as small or as large. Returns what they
    /// have taken. Runs on `queue`.
    private static func lay(_ one: AXUIElement, _ two: AXUIElement, _ f: inout Fitting) -> (first: CGRect, second: CGRect) {
        var a = AX.frame(one) ?? f.first, b = AX.frame(two) ?? f.second
        for _ in 0..<Fitting.tries {
            // The one that grows goes first, or what is behind them would show between the two.
            if f.first.width * f.first.height > a.width * a.height { AX.setFrame(one, f.first); AX.setFrame(two, f.second) }
            else { AX.setFrame(two, f.second); AX.setFrame(one, f.first) }
            (a, b) = (AX.frame(one) ?? f.first, AX.frame(two) ?? f.second)
            if !f.learn(a.size, b.size) { break }
        }
        return (a, b)
    }

    /// The user pulls at an edge of the active one. The list follows at once; the other one makes room when it is let go.
    private func pull(to f: CGRect) {
        guard let pair else { return }
        let first = pair.first == activeID, old = first ? rested.first : rested.second
        windowFrame = f
        placeShell?(Split.pulled(area, first: first, from: old, to: f, stacked: pair.isStacked).area, true, false)
    }

    /// The user has let go of one of the two, which macOS may be about to tile.
    private func letGo(_ number: CGWindowID) {
        guard let w = window, let pair else { return }
        arranging = true
        let gen = generation, count = arrangements, first = pair.first == activeID
        WindowFollower.whenAtRest(number) {
            guard gen == self.generation, count == self.arrangements else { return }
            self.queue.async {
                let now = AX.frame(w)
                DispatchQueue.main.async {
                    guard gen == self.generation, count == self.arrangements else { return }
                    self.arranging = false
                    self.respond(to: now ?? self.windowFrame, first: first, byUser: true)
                }
            }
        }
    }

    /// One of the two is no longer where it was put. `now`: where the left or upper one is, or the other one.
    private func respond(to now: CGRect, first: Bool, byUser: Bool) {
        guard let pair, mate != nil else { return }
        let zooming = Date() < zoomingUntil + 0.5, old = first ? rested.first : rested.second
        let place = Split.Place(area: area, share: pair.share, beforeZoom: beforeZoom)
        let next = Split.follow(now, from: old, first: first, stacked: pair.isStacked, place,
                                in: Self.screen(containing: now), side, byUser: byUser, zooming: zooming && !byUser)
        if byUser, next == nil { return arrange(in: area) }
        guard let next, byUser || zooming || Date() > arrivingUntil else {
            // Its app's own doing. Not for ever: some insist.
            undone = (Date() > undone.last + 5 ? 1 : undone.times + 1, Date())
            log.notice("a window of two has changed by itself to \(Int(now.width))x\(Int(now.height)), undone \(self.undone.times) times")
            if undone.times > 3 { return placeTwo(first ? now : rested.first, first ? rested.second : now) }
            return arrange(in: area)
        }
        undone.times = 0
        zoomingUntil = .distantPast
        beforeZoom = next.beforeZoom
        if next.share != pair.share { state.changePair(of: pair.first) { $0.share = next.share } }
        let resized = next.area.size != area.size
        arrange(in: next.area, resized: resized, slides: resized && !byUser && first == (pair.first == activeID))
    }

    /// As in `sync`, for two windows.
    private func syncTwo(_ mate: Mate, _ gen: Int) {
        guard let w = window, let me = activeID.flatMap(member), let it = member(mate.id), let mine = app(me.id), let its = app(it.id) else {
            reading = false
            return
        }
        let count = arrangements, hidden = (mine.isHidden, its.isHidden), several = (!siblings(of: me).isEmpty, !siblings(of: it).isEmpty)
        let taken = bound.filter { $0.key != me.id && $0.key != it.id }.map(\.value)
        let pids = (mine.processIdentifier, its.processIdentifier)
        queue.async {
            let main = Self.inUse(pids.0)
            let a = hidden.0 ? nil : Self.current(w, main: main, pids.0, taken: taken + [mate.window], several: several.0)
            let b = hidden.1 ? nil : Self.current(mate.window, main: Self.inUse(pids.1), pids.1, taken: taken + [w], several: several.1)
            let full = [a, b].contains { $0.map(AX.isFullScreen) ?? false }
            let frames = (a.flatMap(AX.frame), b.flatMap(AX.frame))
            DispatchQueue.main.async {
                self.reading = false
                defer { if self.readAgain { self.readAgain = false; if gen == self.generation { self.sync() } } }
                guard gen == self.generation, count == self.arrangements, !self.arranging, self.follower == nil, !self.dragging,
                      Date() > self.ignoreUntil, self.mate?.id == it.id, !full, a == w && b == mate.window || !self.isAway else { return }
                if hidden.0, hidden.1 { self.divided = false; return } // until one of them is back
                // The user went to another window that has its own icon, or closed this one.
                let turned = self.lastMain != nil && main != self.lastMain
                (self.lastMain, self.clickedOutside) = (main, false)
                self.updateLevelSoon()
                if turned || a == nil, NSWorkspace.shared.frontmostApplication?.processIdentifier == pids.0 {
                    let owner = self.bound.first { $0.value == main }?.key
                    switch Turn(to: owner, active: me.id, mate: it.id, isGone: a == nil, closed: self.closedFromList, isClosing: self.closing) {
                    case .select(let id): return self.select(id, covered: false)
                    case .toMate: self.turnToMate(); self.restack(); return self.liftMate()
                    case .goOn: return self.goOn(without: me.id)
                    case .wait: return self.refreshSoon() // `closeWindow` looks again once it is closed
                    case .none: break
                    }
                }
                guard let a else { return self.goOn(without: me.id) }
                guard let b else { return self.goOn(without: it.id) }
                if a != w || b != mate.window {
                    self.log.notice("following another window of one of the two members")
                    self.window = a
                    self.mate = Mate(id: it.id, window: b, frame: mate.frame)
                    self.watchClosing()
                    self.bind(me.id, to: a)
                    self.bind(it.id, to: b)
                    return self.arrange(in: self.area) // a new tab, for one, takes the place of the last one
                }
                guard let mine = frames.0, let its = frames.1 else { return } // too busy to answer
                let first = self.pair?.first == me.id
                self.look(at: (first ? mine : its, first ? its : mine))
            }
        }
    }

    /// The app's window in use, unless it is minimized. Runs on `queue`.
    private static func inUse(_ pid: pid_t) -> AXUIElement? { AX.mainWindow(pid).flatMap { AX.isMinimized($0) ? nil : $0 } }

    /// The window of a shown member: the one so far, or another one of its app without an icon once that is gone.
    /// Runs on `queue`.
    private static func current(_ old: AXUIElement, main: AXUIElement?, _ pid: pid_t, taken: [AXUIElement], several: Bool) -> AXUIElement? {
        let gone = AX.isGone(old) || AX.isMinimized(old)
        guard gone || (!several && main != old && !AX.isListed(old, pid)) else { return old }
        if let main, !taken.contains(main) { return main }
        return gone ? nil : old
    }

    /// Where the two are now, the left or upper one first. Something that moves them is waited for.
    private func look(at now: (first: CGRect, second: CGRect)) {
        func near(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.maxX - b.maxX) <= 1 && abs(a.maxY - b.maxY) <= 1 }
        let same = (near(now.first, rested.first), near(now.second, rested.second))
        if same.0, same.1 {
            if !divided || seen != nil { placeTwo(now.first, now.second) }
            return
        }
        guard let seen, seen == now, NSEvent.pressedMouseButtons & 1 == 0 else {
            (seen, seenSince) = (now, Date())
            divided = false
            let gen = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest) { if gen == self.generation { self.sync() } }
            return
        }
        // Word of every step comes at once, so two looks in a row tell nothing.
        guard Date().timeIntervalSince(seenSince) >= Self.rest - 0.02 else { return }
        self.seen = nil
        // If both have changed, what happened to the active one counts.
        let first = same.0 != same.1 ? !same.0 : pair?.first == activeID
        respond(to: first ? now.first : now.second, first: first, byUser: userResized)
    }

    private func endDragOfTwo(at origin: CGPoint, slide: (CGRect) -> TimeInterval, uncover: @escaping () -> Void) {
        guard let mate, let w = window, let pair, let pid = activeID.flatMap(app)?.processIdentifier,
              let other = app(mate.id)?.processIdentifier else { return }
        let gen = generation, started = Date(), mine = pair.first == activeID, behind = (windowsBehind, windowsBehindMate)
        let (wanted, room) = roomForTwo(CGRect(origin: origin, size: area.size))
        var f = fitting(pair, in: wanted, room)
        arrangements += 1
        queue.asyncAfter(deadline: .now() + slide(f.area)) {
            let (a, b) = Self.lay(mine ? w : mate.window, mine ? mate.window : w, &f)
            Self.align(behind.0, to: mine ? a : b)
            Self.align(behind.1, to: mine ? b : a)
            _ = self.isShown(w, pid, tries: 12)
            _ = self.isShown(mate.window, other, tries: 12)
            let fitted = f, area = f.area
            DispatchQueue.main.async {
                self.fittings[[pair.first, pair.second]] = fitted
                uncover()
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.log.notice("group dropped, both members back in \(ms) ms, exact fit: \(a == f.first && b == f.second)")
                guard gen == self.generation else { return }
                self.dragging = false
                self.ignoreUntil = Date() + 0.3
                self.state.frame = CGRect(origin: area.origin, size: self.targetFrame.size)
                self.area = area
                self.beforeZoom = nil
                if self.mate != nil { self.placeTwo(a, b, animated: false) } else if let w = self.window {
                    // The other one is gone meanwhile.
                    let target = self.targetFrame
                    self.queue.async { AX.setFrame(w, target) }
                    self.place(target)
                }
                self.restack()
                self.save()
                self.fitHiddenSoon()
                // Whatever was put off meanwhile: another member may have come to the front.
                if let front = NSWorkspace.shared.frontmostApplication { self.activated(front) }
            }
        }
    }

    // MARK: Status

    /// The list is raised only while the member's app is in front, so that it never covers other
    /// apps, and not while another window of that app (settings, say) reaches over the list.
    private func updateLevel() {
        guard let id = activeID, let app = app(id) else { raiseShell?(false, []); return }
        let pid = app.processIdentifier
        guard window != nil else {
            // Being put in place: `select` has raised the list already.
            if attached { raiseShell?(false, []) }
            return
        }
        let all = Self.windowList, shown = shown(in: all)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, !inOutside else {
            raiseShell?(false, shown.map(\.number))
            return
        }
        // Not found while it changes size: the list must stay above it just then.
        guard shown.contains(where: { $0.pid == pid }) else { return }
        var list = Layout.bar(beside: mate == nil ? besideList : rested.first.union(rested.second), side)
        if side == .left { list.size.width += ShellStyle.innerRadius } else { list.size.height += ShellStyle.innerRadius }
        // What the shell has in front of the members.
        let parts = mate == nil ? [list] : [list, dividerFrame, Split.rest(rested.first, rested.second, stacked: pair?.isStacked ?? false) ?? .null]
        let covered = shown.contains { member in
            all.prefix(member.at).contains { w in
                guard w[kCGWindowOwnerPID as String] as? pid_t == member.pid, w[kCGWindowLayer as String] as? Int == 0,
                      w[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                      let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
                let sibling = [windowFrame, mate?.frame ?? windowFrame].contains { abs(b.minX - $0.minX) < 3 && abs(b.minY - $0.minY) < 3 }
                return !sibling && b.width > 50 && b.height > 50 && parts.contains(where: b.intersects)
            }
        }
        raiseShell?(!covered, shown.map(\.number))
    }

    /// Windows opening or moving are reported in bursts.
    private func updateLevelSoon() {
        guard !levelCheckPlanned else { return }
        levelCheckPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.levelCheckPlanned = false
            self?.updateLevel()
        }
    }

    /// A tab follows its page at once. Some apps change their title many times a second.
    private func titleChanged() {
        guard side == .top, !titleCheckPlanned else { return }
        titleCheckPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.titleCheckPlanned = false
            let windows = self.state.members.filter { self.isShownApp($0.bundleID) }
                .compactMap { m in self.bound[m.id].map { (id: m.id, window: $0) } }
            self.scanQueue.async {
                let read = windows.map { ($0.id, AX.title($0.window)) }
                DispatchQueue.main.async {
                    var next = self.titles
                    for (id, t) in read where self.bound[id] != nil && !t.isEmpty { next[id] = t }
                    if self.side == .top, next != self.titles { self.titles = next }
                }
            }
        }
    }

    /// A mouse press in some other app.
    private func clicked(_ event: NSEvent) {
        let hit = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        lastClick = Self.windowList.first { $0[kCGWindowNumber as String] as? Int == hit }
            .flatMap { $0[kCGWindowOwnerPID as String] as? pid_t }.map { (CGWindowID(hit), $0, Date()) }
        guard window != nil, let id = activeID, let pid = app(id)?.processIdentifier else { return }
        if let mate, event.type == .leftMouseDown, !event.modifierFlags.contains(.command), !arranging, let other = app(mate.id)?.processIdentifier,
           Self.windowNumber(pid: other, frame: mate.frame).map(Int.init) == hit {
            turnToMate()
            return pressed(CGWindowID(hit), event)
        }
        if let number = Self.windowNumber(pid: pid, frame: windowFrame), hit == Int(number) { pressed(number, event) }
    }

    private func pressed(_ number: CGWindowID, _ event: NSEvent) {
        if inOutside { (lastMain, clickedOutside) = (window, false) }
        raiseShell?(true, [number])
        // macOS zooms the window now, or back; the shell glides along.
        let y = Self.primaryHeight - NSEvent.mouseLocation.y - windowFrame.minY
        let zooms = event.type == .leftMouseDown && event.clickCount == 2 && y < 40
        if zooms { zoomingUntil = Date() + 0.8 }
        if event.type == .leftMouseDown, !zooms, !arranging { follow(number) }
    }

    /// An app that is shown again may put its windows between ours, and does not tell when.
    private func checkOrderSoon() {
        for t in [0.1, 0.25, 0.5, 0.9] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                if let self, !self.dragging { self.checkOrder() }
            }
        }
    }

    /// Picking the member in Mission Control raises it without telling us, so check now and then.
    private func checkStacking() {
        checkOrder()
        liftMate()
    }
    private func checkOrder() {
        let list = Self.windowList, shown = shown(in: list).map(\.number)
        guard !shown.isEmpty else { return }
        let area = mate.map { $0.frame.union(windowFrame) } ?? windowFrame
        let members = [activeID, mate?.id].compactMap { $0.flatMap(app)?.processIdentifier }
        // Ours, and what other apps have there. More windows of the members' own apps do no harm anywhere.
        let order = list.compactMap { w -> CGWindowID? in
            guard let number = w[kCGWindowNumber as String] as? CGWindowID, let owner = w[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            if shown.contains(number) || owner == getpid() { return number }
            guard !members.contains(owner), w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return nil }
            return b.intersects(area) ? number : nil
        }
        if shellIsStacked?(shown, order) == false { stackShell?(shown) }
    }

    private func poll() {
        // Reading windows and the Dock keeps the apps busy, which shows as a stutter in a drag.
        guard NSEvent.pressedMouseButtons & 1 == 0, !dragging, !isAway else { return }
        verifyShell?()
        checkStacking()
        updateLevel()
        sync() // in case a notification was missed
        refreshAccess()
        refreshWindows()
        guard canReadDock, !state.members.isEmpty else { return }
        queue.async {
            let all = AX.dockBadges()
            DispatchQueue.main.async {
                var next: [String: String] = [:]
                var seen: Set<String> = [] // the badge is the app's: show it once
                for m in self.state.members where seen.insert(m.bundleID).inserted {
                    if let label = all[self.app(m.id)?.bundleURL?.standardizedFileURL.path ?? m.path] { next[m.id] = label }
                }
                if next != self.badges { self.badges = next }
            }
        }
    }

    /// While the screen is locked, and for a moment after that, every app looks as if it had no windows. Nothing may
    /// be concluded from that: the two of a pair stay together, and no icon goes.
    private var isAway: Bool {
        if Desktop.isLocked { lockedAt = Date() }
        return Date().timeIntervalSince(lockedAt) < 3
    }

    /// Finds out which window belongs to which member and which have no icon yet.
    func refreshWindows() {
        guard !tokens.isEmpty else { return }
        guard !scanning else { scanAgain = true; return }
        guard !isAway else { goingSince = [:]; return }
        let apps = Set(state.members.filter { !lockedIDs.contains($0.id) }.map(\.bundleID))
            .compactMap { id in app(id).map { (id: id, pid: $0.processIdentifier) } }
        let known = bound, left = leftOut
        scanning = true
        scanQueue.async {
            let leftGone = left.filter(AX.isGone)
            let gone = Set(known.filter { AX.isGone($0.value) }.keys)
            let found = apps.map { a in
                (id: a.id, main: AX.mainWindow(a.pid), windows: AX.windows(a.pid).map { (window: $0, title: AX.title($0)) })
            }
            let icons = Array(known.values)
            let minimized = found.flatMap(\.windows).map(\.window).filter { !icons.contains($0) && AX.isMinimized($0) }
            let away = Desktop.appsElsewhere(), elsewhere = Set(apps.filter { away.contains($0.pid) }.map(\.id))
            DispatchQueue.main.async {
                self.scanning = false
                if self.scanAgain {
                    self.scanAgain = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.refreshWindows() }
                }
                guard !self.tokens.isEmpty, !self.isAway else { return }
                for id in gone where self.bound[id] == known[id] {
                    self.bound[id] = nil
                    self.closedBeside[id] = self.freeWindows.filter { $0.bundleID == self.member(id)?.bundleID }.map(\.window)
                }
                var whole: Set<String> = []
                var free: [FreeWindow] = [], closed: Set<String> = [], next = self.state, titles: [String: String] = [:]
                for a in found {
                    let members = self.state.members(of: a.id)
                    guard let first = members.first else { continue }
                    var rest = a.windows.filter { !self.bound.values.contains($0.window) }
                    if members.count == 1 {
                        // An icon that was not used yet will show the main window.
                        if self.bound[first.id] == nil {
                            self.expected[first.id] = a.main
                            rest.removeAll { $0.window == a.main }
                        }
                        if first.title != nil { next.setTitle(nil, of: first.id) }
                    } else {
                        // Every window was closed, and this one has been opened since.
                        if next.addsWindows(of: a.id), members.allSatisfy({ self.closedBeside[$0.id] != nil }),
                           let i = rest.firstIndex(where: { w in !members.contains { self.closedBeside[$0.id]!.contains(w.window) } }),
                           let id = self.heir(a.id, rest[i].title) { self.bind(id, to: rest.remove(at: i).window) }
                        let unbound = members.byHandFirst.filter { self.bound[$0.id] == nil } // there may not be a window for each
                        let hits = WindowTitle.match(unbound.map(\.title), to: rest.map(\.title), app: first.name) { icon, window in
                            !(self.closedBeside[unbound[icon].id]?.contains(rest[window].window) ?? false)
                        }
                        for (m, hit) in zip(unbound, hits) {
                            if let hit { self.bind(m.id, to: rest[hit].window) } else { closed.insert(m.id) }
                        }
                        rest.removeAll { self.bound.values.contains($0.window) }
                        // App Clan has just started. Some titles have changed in between, but these are the group's
                        // windows, as another icon has found its own among them.
                        if self.openBefore.contains(a.id), next.addsWindows(of: a.id), members.contains(where: { self.bound[$0.id] != nil }) {
                            for m in unbound where closed.contains(m.id) && m.customName == nil && self.closedBeside[m.id] == nil && !rest.isEmpty {
                                self.bind(m.id, to: rest.removeFirst().window)
                                closed.remove(m.id)
                            }
                        }
                        for m in members {
                            guard let w = self.bound[m.id], let t = a.windows.first(where: { $0.window == w })?.title,
                                  !t.isEmpty, t != m.title else { continue }
                            next.setTitle(t, of: m.id)
                        }
                    }
                    for m in members {
                        guard let w = self.bound[m.id] ?? self.expected[m.id] else { continue }
                        // An app too busy to answer keeps its title.
                        titles[m.id] = a.windows.first { $0.window == w }?.title ?? self.windowTitles[m.id]
                    }
                    if members.allSatisfy({ m in self.bound[m.id].map { w in a.windows.contains { $0.window == w } } ?? true }) { whole.insert(a.id) }
                    free += rest.map { FreeWindow(id: Int(bitPattern: CFHash($0.window)), window: $0.window, bundleID: a.id, app: first.name, title: $0.title) }
                }
                if next != self.state { self.state = next; self.save() }
                if free != self.freeWindows { self.freeWindows = free }
                self.windowTitles = titles
                let shownTitles = self.side == .top ? titles : [:]
                if shownTitles != self.titles { self.titles = shownTitles }
                self.leftOut.removeAll(where: leftGone.contains)
                // Of an app that is hidden only the main window can be told.
                for a in found where self.app(a.id)?.isHidden == false && self.openBefore.remove(a.id) != nil {
                    self.leaveOut(free.filter { $0.bundleID == a.id }.map(\.window))
                }
                self.addNewWindows(whole: whole)
                // Those about to go are not dimmed first.
                let going = self.going(closed), dimmed = closed.filter { going[$0] ?? 10 > 1 || self.closedBeside[$0] == nil }
                if dimmed != self.closedIDs { self.closedIDs = dimmed; self.refreshRunning() }
                self.noteOutside(found.compactMap { a in
                    // A minimized window is not in sight, and Accessibility does not list those on other desktops.
                    let here = free.contains { $0.bundleID == a.id && !minimized.contains($0.window) }
                    // With the group itself on another desktop nothing new can be told.
                    return here || whole.contains(a.id) ? (a.id, here || elsewhere.contains(a.id) && self.app(a.id)?.isHidden == false) : nil
                })
                self.takeAway(going)
            }
        }
    }

    /// The icon the app's next window is for, while none of them has one: the one that stays, or it would leave
    /// its pair and its place in the list behind.
    private func heir(_ bundleID: String, _ title: String?) -> String? {
        let icons = state.members(of: bundleID)
        guard icons.count > 1, !icons.contains(where: { bound[$0.id] != nil }) else { return nil }
        return state.iconForNextWindow(of: bundleID, title: title, lastShown: lastShown[bundleID])
    }

    /// Which of the icons without a window go with it, and after how many seconds: an app that quits closes its
    /// windows first, and keeps its icons.
    private func going(_ closed: Set<String>) -> [String: TimeInterval] {
        var all: [String: TimeInterval] = [:]
        for id in closed where state.goesWithWindow(id) {
            guard let m = member(id), let app = app(id) else { continue }
            let icons = state.members(of: m.bundleID)
            if !icons.contains(where: { bound[$0.id] != nil }) {
                // Every window is closed. One icon stays and stands for the app.
                if id != icons.byHandFirst[0].id, closedBeside[id] != nil { all[id] = 10 }
            } else if closedBeside[id] != nil {
                all[id] = 0.6
            } else if m.isAutomatic, m.customName == nil, !app.isHidden, (app.launchDate ?? .distantPast).timeIntervalSinceNow < -20 {
                // Not seen to close: an app brings its windows back one by one after its start, and some tell of them only once visible.
                all[id] = 0.6
            }
        }
        return all
    }

    private func takeAway(_ going: [String: TimeInterval]) {
        goingSince = goingSince.filter { going[$0.key] != nil }
        // Windows closing one after the other may be those of an app about to quit: count from the last one.
        for id in going.keys where goingSince[id] == nil {
            for other in going.keys where member(other)?.bundleID == member(id)?.bundleID { goingSince[other] = Date() }
        }
        let free = NSEvent.pressedMouseButtons & 1 == 0 && !dragging
        var again = false
        for m in state.members {
            guard let wait = going[m.id], let since = goingSince[m.id].map({ -$0.timeIntervalSinceNow }) else { continue }
            guard free, since >= wait else { again = again || wait < 1 && since >= 0; continue } // `poll` sees to the others
            // Accessibility does not list windows on other desktops. A look there takes a while, so not all the time.
            if closedBeside[m.id] == nil, let app = app(m.id), Desktop.hasWindowsElsewhere(app.processIdentifier) {
                goingSince[m.id] = Date() + 10
                continue
            }
            log.notice("window of \(m.bundleID, privacy: .public) closed, its icon goes")
            remove(m.id)
        }
        if again { DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in self?.refreshWindows() } }
    }

    /// `seen`: whether an app has windows outside the group.
    private func noteOutside(_ seen: [(id: String, has: Bool)]) {
        for (id, has) in seen {
            // Of a hidden app only the main window can be told: what was known before counts.
            if app(id)?.isHidden == true, !has { continue }
            if has { outside.insert(id) } else { outside.remove(id) }
        }
        tidyOutside()
    }

    private func refreshAccess() {
        let before = lockedIDs
        let apps = Set(state.members.map(\.bundleID)).filter { !AX.canControl([$0]) }
        let locked = Set(state.members.filter { apps.contains($0.bundleID) }.map(\.id))
        if locked != before {
            lockedIDs = locked
            log.notice("members without access: \(locked.sorted().joined(separator: " "), privacy: .public)")
        }
        let dock = AX.canControl([AX.dockID])
        if dock != canReadDock { canReadDock = dock; log.notice("dock access: \(dock)") }
        // Access just granted to the member the user is waiting for: put it in place.
        if let id = activeID, [id, partner(of: id)?.id ?? id].contains(where: { before.contains($0) && !locked.contains($0) }), !locked.contains(id) { select(id) }
    }

    private func refreshRunning() {
        let open = Set(state.members.map(\.id).filter { app($0) != nil })
        // Quit by the user: it is not started again only because the other one of a pair is chosen.
        absent = absent.union(runningIDs.subtracting(open)).subtracting(open.subtracting(runningIDs).subtracting(closedIDs))
        bound = bound.filter { open.contains($0.key) }
        parked = parked.filter { open.contains($0.key) }
        outside = outside.filter { app($0) != nil }
        closedBeside = closedBeside.filter { open.contains($0.key) }
        runningIDs = open.subtracting(closedIDs)
        openBefore.formIntersection(state.members.filter { open.contains($0.id) }.map(\.bundleID))
        // The other one of two goes on by itself.
        if let mate, let id = activeID, open.contains(mate.id) != open.contains(id) { return goOn(without: open.contains(id) ? mate.id : id) }
        if let id = activeID, attached, !open.contains(id) {
            deactivate()
            placeShell?(targetFrame, false, true)
        }
    }

    /// The running app of a member, or with this bundle identifier.
    func app(_ id: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: member(id)?.bundleID ?? id).first { !$0.isTerminated }
    }

    private func save() {
        guard canSave else { return }
        do { try store.save(state) } catch {
            log.error("cannot save group: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Screens

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Where a window left at `f` stays: within reach, and not where its app would move it away.
    static func resting(_ f: CGRect, _ side: ListSide) -> CGRect {
        let screens = NSScreen.screensHaveSeparateSpaces
            ? NSScreen.screens.map { (frame: Layout.flip($0.frame, primaryHeight: primaryHeight), scale: $0.backingScaleFactor) } : []
        let r = Layout.agreed(f, screens: screens)
        return Layout.reachable(r, in: screen(containing: r), side)
    }

    /// Usable area of the screen holding most of `r`, in Accessibility coordinates.
    static func screen(containing r: CGRect?) -> CGRect {
        let areas = NSScreen.screens.map { Layout.flip($0.visibleFrame, primaryHeight: primaryHeight) }
        func overlap(_ a: CGRect) -> CGFloat {
            guard let r else { return 0 }
            let i = a.intersection(r)
            return i.isNull ? 0 : i.width * i.height
        }
        let best = areas.max { overlap($0) < overlap($1) }
        if let best, overlap(best) > 0 { return best }
        return areas.first ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
    }
}

extension Clan {
    /// Fills the bar with sample data for `--snapshot`, without opening or moving any app.
    func previewMembers(_ paths: [String]) {
        for p in paths {
            guard let id = Bundle(path: p)?.bundleIdentifier else { continue }
            state.add(Member(bundleID: id, name: id, path: p))
        }
        state.rename(to: "Website relaunch")
        if let m = state.members.first { state.rename(m.id, to: "Work") }
        titles = ["com.apple.MobileSMS": "Family", "com.apple.Notes": "Shopping list"]
        if let m = state.members.last { // two windows of one app
            state.setTitle("To-do list", of: m.id)
            state.add(Member(bundleID: m.bundleID, name: m.name, path: m.path, key: "2", title: "main.swift — app_clan"))
        }
        for (m, tint) in zip(state.members, [IconColor.green, nil, .orange]) { state.setTint(tint, of: m.id) }
        runningIDs = Set(state.members.dropLast().map(\.id))
        activeID = state.members.first?.id
        if state.members.count > 1 { badges = [state.members[1].id: "3"] }
    }

    /// Shows two members, side by side with a second pair in the list or one above the other; nil: only the first one.
    func previewPairs(stacked: Bool?) {
        for m in state.members { state.endPair(of: m.id) }
        mateID = nil
        guard let stacked, let id = activeID else { return }
        state.show("com.apple.Notes", beside: id)
        state.changePair(of: id) { $0.isStacked = stacked }
        if !stacked { state.show("2", beside: "com.apple.MobileSMS") }
        mateID = "com.apple.Notes"
    }
}
