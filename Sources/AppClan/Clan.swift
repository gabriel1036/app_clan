import AppClanCore
import AppKit
import os

/// Keeps the group together: one member visible beside the bar, the others hidden.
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

    /// Lays the shell around a member window (Accessibility coordinates). `occupied` is false
    /// while the place is empty.
    var placeShell: ((_ window: CGRect, _ occupied: Bool, _ animated: Bool) -> Void)?
    /// Covers the member's place while the member behind it is exchanged; nil uncovers it.
    var cover: ((_ member: Member?) -> Void)?
    /// Orders the shell's panels around the given window, or to the front when nil.
    var stackShell: ((_ window: CGWindowID?) -> Void)?
    /// Keeps the list above the member window whatever is clicked, or lets it go back among the
    /// normal windows, next to the given one.
    var raiseShell: ((_ on: Bool, _ window: CGWindowID?) -> Void)?
    /// Takes the shell out of sight, or back.
    var concealShell: ((_ on: Bool) -> Void)?
    /// Puts panels back that are not where they belong.
    var verifyShell: (() -> Void)?
    /// Makes the empty shell the window in use.
    var focusShell: (() -> Void)?
    var shellIsStacked: ((_ window: CGWindowID, _ order: [CGWindowID]) -> Bool)?
    /// Explains and asks for the Accessibility permission.
    var needTrust: ((Member) -> Void)?
    /// The member's window was closed while its app goes on with other windows.
    var windowClosed: ((Member) -> Void)?
    /// Apps just added have windows without an icon, which will be hidden along with the app.
    var windowsOutside: ((_ apps: [Member], _ windows: [FreeWindow]) -> Void)?
    /// The user did something with this group.
    var used: (() -> Void)?
    /// Takes an app out of any other group before it joins this one.
    var claim: ((_ id: String) -> Void)?

    let store: ClanStore
    private let hidden: HiddenApps
    private let queue = DispatchQueue(label: "appclan.ax", qos: .userInteractive)
    private let log = Logger(subsystem: "dev.appclan.mac", category: "clan")
    /// Looks through the windows of all member apps, apart from `queue` so that a slow app does
    /// not hold up switching.
    private let scanQueue = DispatchQueue(label: "appclan.scan", qos: .utility)
    private var scanning = false
    /// Which window each member stands for, as far as known.
    private var bound: [String: AXUIElement] = [:]
    /// Members whose window is closed although their app is running.
    private var closedIDs: Set<String> = []
    /// The window an icon will show that was not used yet.
    private var expected: [String: AXUIElement] = [:]
    /// Apps just added, and until when to look for windows of theirs without an icon: an app that
    /// is starting may open its windows one after the other.
    private var newApps: [String: Date] = [:]
    /// Apps opened out of sight just now, and until when they are kept there, see `openAll`.
    private var opening: [String: Date] = [:]
    private var openedAll = Date.distantPast
    /// Windows without an icon that were there before they could be added by themselves, or whose icon
    /// the user removed; and since when others have been waiting to be added.
    private var leftOut: [AXUIElement] = []
    private var waiting: [AXUIElement: Date] = [:]
    /// Apps that were running before the group was opened, until their windows have been looked through.
    private var openBefore: Set<String> = []
    /// The user is dragging something onto an icon, see `spring`.
    private var carrying = false
    /// Last member shown of each app, and the active app's main window when last read.
    private var lastShown: [String: String] = [:]
    private var lastMain: AXUIElement?
    private var window: AXUIElement?
    private var windowFrame = CGRect.zero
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
    private var levelCheckPlanned = false, titleCheckPlanned = false
    private var canSave = true

    /// `frame` and `side`: where a new group goes; a saved group knows its place.
    init(store: ClanStore, hidden: HiddenApps, frame: CGRect? = nil, side: ListSide = .left) {
        self.store = store
        self.hidden = hidden
        do { state = try store.load() ?? ClanState(side: side) } catch {
            state = ClanState()
            canSave = false // never overwrite a file we could not read
            log.error("cannot read saved group: \(error.localizedDescription, privacy: .public)")
        }
        if state.frame == nil { state.frame = frame }
    }

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        tokens.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.activated(app)
            self?.updateLevel()
        })
        // Ahead of the activation, which is reported only after the window came to the front.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] in self?.clicked($0) }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            tokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshRunning() })
        }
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
            let group = Layout.group(around: self.targetFrame, self.side)
            self.state.side = new
            self.state.frame = Self.resting(Layout.window(in: group, new), new)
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
            newApps[id] = .distantFuture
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
    private func giveIcon(to w: FreeWindow) -> String? {
        guard let first = state.members(of: w.bundleID).first, !bound.values.contains(w.window) else { return nil }
        leftOut.removeAll { $0 == w.window }
        waiting[w.window] = nil
        let m = Member(bundleID: w.bundleID, name: first.name, path: first.path, key: UUID().uuidString, title: w.title)
        state.add(m)
        if bound[first.id] == nil, let e = expected[first.id], e != w.window { bind(first.id, to: e) }
        bind(m.id, to: w.window)
        freeWindows.removeAll { $0.window == w.window }
        // Next to the app's other icons.
        if let last = state.members.dropLast().lastIndex(where: { $0.bundleID == w.bundleID }) {
            state.move(m.id, by: last + 1 - (state.members.count - 1))
        }
        save()
        refreshRunning()
        return m.id
    }

    // MARK: New windows

    func addsWindows(_ m: Member) -> Bool { state.addsWindows(of: m.bundleID) }

    /// From now on: the windows that are open already are left as they are.
    func setAddsWindows(_ on: Bool, _ m: Member) {
        state.setAddsWindows(on, of: m.bundleID)
        if on { leaveOut(freeWindows.filter { $0.bundleID == m.bundleID }.map(\.window)); openBefore.remove(m.bundleID) }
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
                    guard let id = self.giveIcon(to: r.free) else { continue }
                    self.log.notice("new window of \(r.free.bundleID, privacy: .public) added")
                    let shown = self.attached && self.activeID.flatMap(self.member)?.bundleID == r.free.bundleID
                    // The user has just opened it. Otherwise it waits behind the shown one, or hidden.
                    if shown, r.main, self.app(id)?.isActive == true { self.select(id, covered: false) }
                    else if shown { let f = self.windowFrame; self.queue.async { Self.align([r.free.window], to: f) } }
                    else { self.fitHiddenSoon() }
                }
            }
        }
    }

    private static func isMain(_ w: AXUIElement) -> Bool { AX.get(w, kAXMainAttribute) as? Bool ?? false }

    func remove(_ id: String) {
        guard let m = member(id) else { return }
        let app = app(id)
        state.remove(id)
        if let w = bound[id] { leaveOut([w]) } // or it would come back by itself
        bound[id] = nil
        save()
        let sibling = state.members(of: m.bundleID).first { bound[$0.id] != nil }
        if state.members(of: m.bundleID).isEmpty { app.map(unhide) }
        guard activeID == id else { return refreshWindows() }
        if let sibling { return select(sibling.id) }
        deactivate(); cover?(nil); placeShell?(targetFrame, false, false)
    }

    func removeApp(_ bundleID: String) {
        // The active one last, so that no other window of the app is shown in between.
        let ids = state.members(of: bundleID).map(\.id)
        (ids.filter { $0 != activeID } + ids.filter { $0 == activeID }).forEach(remove)
    }

    private func member(_ id: String) -> Member? { state.members.first { $0.id == id } }

    /// The other icons of the same app.
    private func siblings(of m: Member) -> [Member] { state.members(of: m.bundleID).filter { $0.id != m.id } }

    func rename(_ id: String, to name: String) { state.rename(id, to: name); save() }

    func renameGroup(to name: String) { state.rename(to: name); save() }

    func setTint(_ tint: GroupColor?) { state.tint = tint; save() }

    /// The name under an icon: the user's own, or what tells the icons of one app apart. nil when
    /// the icon alone is clear enough.
    func caption(_ m: Member) -> String? {
        if let name = m.customName { return name }
        guard !siblings(of: m).isEmpty else { return nil }
        let t = WindowTitle.short(m.title ?? "", app: m.name)
        return t.isEmpty ? m.name : t
    }

    /// What a tab says: like a browser's, the window's title, unless the user gave it a name.
    func tabTitle(_ m: Member) -> String {
        if let name = m.customName { return name }
        let t = WindowTitle.short(titles[m.id] ?? m.title ?? "", app: m.name)
        return t.isEmpty ? m.name : t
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
        opening[member.bundleID] = nil
        let changes = activeID != id || !attached
        // Another window of the app already on show just comes to the front.
        let sameApp = attached && activeID.flatMap(self.member)?.bundleID == member.bundleID
        deactivate()
        activeID = id
        // Without the permission the app would open wherever it likes, detached from the bar.
        // Once it is granted, `poll` selects this member again.
        guard AX.canControl([member.bundleID]) else { cover?(nil); refreshAccess(); needTrust?(member); return }
        let started = Date(), gen = generation
        guard let app = app(id), !app.isTerminated else {
            // No cover: a launching app may first show a login or update window.
            cover?(nil)
            placeShell?(targetFrame, false, true)
            stackShell?(nil)
            open(member)
            return attach(member, gen, started, tries: 60, reopened: true)
        }
        let mayCover = covered && changes && !sameApp
        cover?(nil) // left from a switch this one interrupts
        raiseShell?(true, nil) // before the window appears, or its shadow falls on the list
        attach(member, gen, started, tries: 60, reopened: false, mayCover: mayCover)
        guard mayCover else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Shell.coverAfter) {
            if gen == self.generation, !self.ready, !self.attached { self.cover?(member) }
        }
    }

    /// Something is held over an icon: its app comes to the front to have it dropped there. An app that
    /// has to be started, or needs the permission, would interrupt the drag.
    func spring(to id: String) {
        guard id != activeID, runningIDs.contains(id), !lockedIDs.contains(id) else { return }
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
              NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier else { return }
        let pid = app.processIdentifier
        raiseShell?(true, nil)
        queue.async {
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            AX.set(AX.app(pid), kAXFrontmostAttribute, kCFBooleanTrue)
        }
    }

    /// Finds the member's window (it may still be launching), puts it in place and shows it.
    private func attach(_ member: Member, _ gen: Int, _ started: Date, tries: Int, reopened: Bool, mayCover: Bool = false) {
        guard gen == generation else { return }
        guard tries > 0 else {
            log.notice("no window found for \(member.bundleID, privacy: .public)")
            raiseShell?(false, nil)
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
        queue.async {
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
                        if let next = others.first(where: { self.bound[$0.id] != nil }) { self.select(next.id) }
                        // Not inside this block: a dialog here would hold up the main queue.
                        RunLoop.main.perform { self.windowClosed?(member) }
                        return
                    }
                    // Running with every window closed: opening it again makes the app show one.
                    if !reopened { self.open(member) }
                    retry(true)
                }
                return
            }
            let full = AX.isFullScreen(w), target = DispatchQueue.main.sync { self.targetFrame }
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
                self.unhide(app)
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
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            AX.set(w, kAXMainAttribute, kCFBooleanTrue)
            AX.set(AX.app(pid), kAXFrontmostAttribute, kCFBooleanTrue)
            let actual = full ? AX.frame(w) : self.keepOnScreen(w, asked: target)
            if !full, let actual, actual != target { Self.align(taken, to: actual) }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.window = w
                self.bind(member.id, to: w)
                self.lastShown[member.bundleID] = member.id
                self.attached = true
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
                self.sync(pid) // some apps restore their own size right after being shown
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
        if closedIDs.remove(id) != nil { runningIDs.insert(id) }
    }

    /// Windows of the active member's siblings.
    private var windowsBehind: [AXUIElement] {
        activeID.flatMap(member).map { siblings(of: $0).compactMap { bound[$0.id] } } ?? []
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
            usleep(15_000)
        }
        return false
    }

    private func observe(_ pid: pid_t) {
        observer = WindowObserver(pid: pid, titleChanged: side == .top ? { [weak self] in self?.titleChanged() } : nil) { [weak self] in
            self?.windowChanged(pid)
        }
    }

    private func place(_ f: CGRect, animated: Bool = false) {
        windowFrame = f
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
        if let number = Self.windowNumber(pid: pid, frame: windowFrame) {
            stackShell?(number)
            // Right after a switch the app may not count as frontmost yet; do not lower the list then.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { updateLevel() }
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

    private static func windowNumber(pid: pid_t, frame: CGRect) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.first { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return abs(b.minX - frame.minX) < 3 && abs(b.minY - frame.minY) < 3
                && abs(b.width - frame.width) < 3 && abs(b.height - frame.height) < 3
        }?[kCGWindowNumber as String] as? CGWindowID
    }

    private func deactivate() {
        generation += 1
        settle?.cancel()
        settle = nil
        activeID = nil; window = nil; observer = nil
        follower?.stop(); follower = nil; dragging = false; conceal(false)
        attached = false; ready = false; userResized = false; lastMain = nil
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
        let active = activeID.flatMap(member)?.bundleID
        for m in state.members where m.bundleID != active {
            guard let a = app(m.id), !a.isHidden else { continue }
            hide(a, m.bundleID)
        }
        fitHiddenSoon()
    }

    /// Gives the hidden members the group's place ahead of time, so that they appear right even
    /// when macOS shows them before we are told (Dock, ⌘Tab).
    private func fitHiddenSoon() {
        fitHidden?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let target = self.targetFrame, active = self.activeID.flatMap(self.member)?.bundleID
            let waiting = self.state.members.compactMap { m -> (AXUIElement, NSRunningApplication)? in
                guard m.bundleID != active, !self.lockedIDs.contains(m.id), let w = self.bound[m.id] ?? self.expected[m.id],
                      let a = self.app(m.id), a.isHidden else { return nil }
                return (w, a)
            }
            // Apart from `queue`: a slow app must not hold up switching.
            self.scanQueue.async {
                for (w, app) in waiting {
                    let still = DispatchQueue.main.sync { app.isHidden && self.targetFrame == target }
                    if still { Self.align([w], to: target) }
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

    private func note(_ change: () throws -> Void) {
        do { try change() } catch {
            log.error("cannot save hidden apps: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Called on quit, so no window is left hidden.
    func showAll() { state.members.forEach { app($0.id).map(unhide) } }

    private func activated(_ app: NSRunningApplication) {
        if let id = app.bundleIdentifier, isKeptBack(id) { return hide(app, id) }
        guard let id = app.bundleIdentifier, let first = state.members(of: id).first, !lockedIDs.contains(first.id),
              // A late event about an app that is no longer in front must not switch back to it.
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == id else { return }
        if activeID.flatMap(member)?.bundleID == id {
            used?()
            restack()
            return sync(app.processIdentifier) // perhaps with another of its windows in front
        }
        guard state.members(of: id).count > 1 else { return select(first.id, covered: false) }
        let gen = generation, pid = app.processIdentifier
        queue.async {
            let main = AX.mainWindow(pid)
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                let ids = self.state.members(of: id).map(\.id)
                let shown = ids.first { main != nil && self.bound[$0] == main } ?? ids.first { $0 == self.lastShown[id] } ?? ids.first
                if let shown { self.select(shown, covered: false) }
            }
        }
    }

    private func open(_ m: Member, hidden: Bool = false, done: @escaping (NSRunningApplication?) -> Void = { _ in }) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = !hidden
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
        window != nil && activeID.flatMap(member)?.bundleID == bundleID && abs(f.minX - windowFrame.minX) < 3 && abs(f.minY - windowFrame.minY) < 3
    }

    /// Where the member window is, or would be.
    var currentFrame: CGRect { window == nil ? targetFrame : windowFrame }

    /// The user drags the group by the list. Until `endDrag` the member window is left alone.
    func beginDrag() {
        focusMember()
        (dragging, held) = (true, true)
        settle?.cancel()
    }

    /// Takes the member window out of sight, once a picture is in its place.
    func parkMember() {
        if let w = window { park([w] + windowsBehind) { self.held } }
    }

    /// Takes windows out of sight while the group moves. Hiding the app instead would make another one
    /// active. macOS keeps a window from leaving the screens altogether, so a point of it stays in a corner.
    private func park(_ windows: [AXUIElement], while moving: @escaping () -> Bool) {
        guard !windows.isEmpty else { return }
        let gen = generation
        let spot = Layout.parking(windowFrame, screens: NSScreen.screens.map { Layout.flip($0.frame, primaryHeight: Self.primaryHeight) })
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
                uncover()
                self.placeShell?(target, false, false)
                self.stackShell?(nil)
                self.save()
                // Whatever was put off meanwhile: the app may have opened a window.
                if let id = self.activeID, let app = self.app(id) { self.sync(app.processIdentifier) }
            }
            return
        }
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
        let f = currentFrame, target = Layout.fit(f, in: Self.screen(containing: f), side)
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
            if !changed { self.park(self.windowsBehind) { self.follower != nil } }
            changed = true
            if self.concealed { self.windowFrame = f; return }
            if f.size == self.windowFrame.size {
                self.windowFrame = f
                self.conceal(true)
            } else {
                self.userResized = true
                self.place(f)
            }
        }, ended: { [weak self] in
            guard let self else { return }
            self.follower = nil
            if changed {
                self.place(self.windowFrame)
                self.restack()
                self.conceal(false)
                self.settleSoon(after: 0.15) // the app has word of the user's move by then, see `Layout.agreed`
            }
            if let id = self.activeID, let app = self.app(id) { self.sync(app.processIdentifier) }
        })
    }

    private func conceal(_ on: Bool) {
        guard on != concealed else { return }
        concealed = on
        concealShell?(on)
    }

    /// The member window moved, changed size, or was replaced: by the user or by the app itself.
    private func windowChanged(_ pid: pid_t) {
        guard follower == nil, !dragging else { return } // looks again when the button is up
        updateLevelSoon()
        if let m = activeID.flatMap(member), addsWindows(m) { refreshWindows() }
        if Date() > ignoreUntil, NSEvent.pressedMouseButtons & 1 != 0 { userResized = true }
        sync(pid)
    }

    /// Brings the shell in line with the member window. Notifications arrive faster than windows
    /// can be read, so there is one read at a time and one more after the last notification.
    private func sync(_ pid: pid_t) {
        guard attached, follower == nil, !dragging else { return }
        let gen = generation, wait = ignoreUntil.timeIntervalSinceNow
        if wait > 0 {
            // Our own change is still settling. Look afterwards, or the app's reply to it is lost.
            guard !recheckPlanned else { return }
            recheckPlanned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.05) {
                self.recheckPlanned = false
                if gen == self.generation { self.sync(pid) }
                else if self.attached, let id = self.activeID, let now = self.app(id) { self.sync(now.processIdentifier) }
            }
            return
        }
        guard !reading else { readAgain = true; return }
        reading = true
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
            if let main, w == nil || (!several && main != w && !AX.isListed(w!, pid)) { w = main }
            let other = behind.first { $0.window == main }?.id
            let replaced = w != old
            let full = w.map(AX.isFullScreen) ?? false
            if let w, replaced, other == nil, !full { AX.setFrame(w, target) }
            let f = w.flatMap { replaced && other == nil && !full ? self.keepOnScreen($0, asked: target) : AX.frame($0) }
            DispatchQueue.main.async {
                self.reading = false
                defer { if self.readAgain { self.readAgain = false; if gen == self.generation { self.sync(pid) } } }
                guard gen == self.generation, self.follower == nil, !self.dragging, Date() > self.ignoreUntil else { return }
                // The user went to another window that has its own icon, or closed this one.
                let turned = self.lastMain != nil && main != self.lastMain
                    && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                self.lastMain = main
                if let other, replaced || turned { return self.select(other, covered: false) }
                guard let w else {
                    if old != nil { self.window = nil; self.placeShell?(self.targetFrame, false, true) }
                    return
                }
                guard !full, let f else { return }
                if w != old {
                    self.log.notice("following another window of the active member")
                    self.window = w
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
            let behind = self.windowsBehind
            self.queue.async {
                guard !AX.isFullScreen(w), let f = AX.frame(w) else { return }
                let actual = self.keepOnScreen(w) ?? f
                Self.align(behind, to: actual)
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.ignoreUntil = Date() + 0.3
                    // Zoomed or tiled by macOS: as deliberate as dragging the edge.
                    let filled = f.height >= Self.screen(containing: f).height - 2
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

    // MARK: Status

    /// The list is raised only while the member's app is in front, so that it never covers other
    /// apps, and not while another window of that app (settings, say) reaches over the list.
    private func updateLevel() {
        guard let id = activeID, let app = app(id) else { raiseShell?(false, nil); return }
        let pid = app.processIdentifier
        guard window != nil else {
            // Being put in place: `select` has raised the list already.
            if attached { raiseShell?(false, nil) }
            return
        }
        let number = Self.windowNumber(pid: pid, frame: windowFrame)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            raiseShell?(false, number)
            return
        }
        // Not found while it changes size: the list must stay above it just then.
        guard let number else { return }
        var list = Layout.bar(beside: besideList, side)
        if side == .left { list.size.width += ShellStyle.innerRadius } else { list.size.height += ShellStyle.innerRadius }
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let inFront = all.prefix { $0[kCGWindowNumber as String] as? CGWindowID != number }
        let covered = inFront.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0,
                  w[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            let sibling = abs(b.minX - windowFrame.minX) < 3 && abs(b.minY - windowFrame.minY) < 3
            return !sibling && b.width > 50 && b.height > 50 && b.intersects(list)
        }
        raiseShell?(!covered, number)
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
            guard let m = self.activeID.flatMap(self.member) else { return }
            let windows = self.state.members(of: m.bundleID).compactMap { m in self.bound[m.id].map { (id: m.id, window: $0) } }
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
        guard window != nil, let id = activeID, let pid = app(id)?.processIdentifier,
              let number = Self.windowNumber(pid: pid, frame: windowFrame),
              NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == Int(number) else { return }
        raiseShell?(true, number)
        // macOS zooms the window now, or back; the shell glides along.
        let y = Self.primaryHeight - NSEvent.mouseLocation.y - windowFrame.minY
        let zooms = event.type == .leftMouseDown && event.clickCount == 2 && y < 40
        if zooms { zoomingUntil = Date() + 0.8 }
        if event.type == .leftMouseDown, !zooms { follow(number) }
    }

    /// Picking the member in Mission Control raises it without telling us, so check now and then.
    private func checkStacking() {
        guard window != nil, let id = activeID, let pid = app(id)?.processIdentifier,
              let number = Self.windowNumber(pid: pid, frame: windowFrame) else { return }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let order = list.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
        if shellIsStacked?(number, order) == false { stackShell?(number) }
    }

    private func poll() {
        // Reading windows and the Dock keeps the apps busy, which shows as a stutter in a drag.
        guard NSEvent.pressedMouseButtons & 1 == 0, !dragging else { return }
        verifyShell?()
        checkStacking()
        updateLevel()
        if let id = activeID, let app = app(id) { sync(app.processIdentifier) } // in case a notification was missed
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

    /// Finds out which window belongs to which member and which have no icon yet.
    func refreshWindows() {
        guard !scanning, !tokens.isEmpty else { return }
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
            DispatchQueue.main.async {
                self.scanning = false
                guard !self.tokens.isEmpty else { return }
                for id in gone where self.bound[id] == known[id] { self.bound[id] = nil }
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
                        let unbound = members.filter { self.bound[$0.id] == nil }
                        let hits = WindowTitle.match(unbound.map(\.title), to: rest.map(\.title), app: first.name)
                        for (m, hit) in zip(unbound, hits) {
                            if let hit { self.bind(m.id, to: rest[hit].window) } else { closed.insert(m.id) }
                        }
                        rest.removeAll { self.bound.values.contains($0.window) }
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
                for a in found where self.openBefore.remove(a.id) != nil { self.leaveOut(free.filter { $0.bundleID == a.id }.map(\.window)) }
                self.addNewWindows(whole: whole)
                if closed != self.closedIDs { self.closedIDs = closed; self.refreshRunning() }
                self.checkNewApps(found.filter { !$0.windows.isEmpty }.map(\.id))
            }
        }
    }

    /// `seen`: apps that have windows by now.
    private func checkNewApps(_ seen: [String]) {
        // Not while a member is still being put in place: its window may count as free, and it
        // would take the focus from the dialog.
        guard attached, !newApps.isEmpty else { return }
        var apps: [Member] = []
        for id in seen {
            guard let until = newApps[id], let m = state.members(of: id).first else { continue }
            if state.addsWindows(of: id) {
                newApps[id] = nil // no need to ask
            } else if freeWindows.contains(where: { $0.bundleID == id }) {
                newApps[id] = nil
                apps.append(m)
            } else if until == .distantFuture {
                newApps[id] = Date() + 10
            } else if until < Date() {
                newApps[id] = nil
            }
        }
        guard !apps.isEmpty else { return }
        let windows = freeWindows.filter { w in apps.contains { $0.bundleID == w.bundleID } }
        // Not inside this block: a dialog here would hold up the main queue.
        RunLoop.main.perform { self.windowsOutside?(apps, windows) }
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
        if let id = activeID, before.contains(id), !locked.contains(id) { select(id) }
    }

    private func refreshRunning() {
        let open = Set(state.members.map(\.id).filter { app($0) != nil })
        bound = bound.filter { open.contains($0.key) }
        runningIDs = open.subtracting(closedIDs)
        openBefore.formIntersection(state.members.filter { open.contains($0.id) }.map(\.bundleID))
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
        if let m = state.members.first { state.rename(m.id, to: "Work") }
        titles = ["com.apple.MobileSMS": "Family", "com.apple.Notes": "Shopping list"]
        if let m = state.members.last { // two windows of one app
            state.setTitle("To-do list", of: m.id)
            state.add(Member(bundleID: m.bundleID, name: m.name, path: m.path, key: "2", title: "main.swift — app_clan"))
        }
        state.tint = .green
        runningIDs = Set(state.members.dropLast().map(\.id))
        activeID = state.members.first?.id
        if state.members.count > 1 { badges = [state.members[1].id: "3"] }
    }
}
