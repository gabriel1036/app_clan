import AppClanCore
import AppKit
import Combine
import os

/// One group and, while it is open, its window.
final class Group: Identifiable {
    let clan: Clan
    fileprivate(set) var shell: Shell?
    var isOpen: Bool { shell != nil }
    fileprivate init(clan: Clan) { self.clan = clan }
}

/// All groups. Several can be open at once, each with its own window. An app belongs to at most
/// one group: macOS hides and shows whole apps, so two groups could not share one.
final class Groups: ObservableObject {
    @Published private(set) var all: [Group] = []
    var needTrust: ((Member) -> Void)?
    var windowClosed: ((Clan, Member) -> Void)?

    private let directory: URL
    private let hidden: HiddenApps
    private let corner: ParkedWindows
    private var changes: [ObjectIdentifier: AnyCancellable] = [:]
    private weak var lastUsed: Group?
    private var windowCatch: WindowCatch?

    init(directory: URL) {
        self.directory = directory
        hidden = HiddenApps(directory: directory)
        corner = ParkedWindows(directory: directory)
        ClanStore.all(in: directory).forEach { append(Clan(store: $0, hidden: hidden, corner: corner)) }
        if all.isEmpty { append(Clan(store: ClanStore.next(in: directory, besides: []), hidden: hidden, corner: corner, side: Preference.newSide)) }
        var seen: Set<String> = []
        for g in all {
            let apps = Set(g.clan.state.members.map(\.bundleID))
            apps.intersection(seen).forEach(g.clan.removeApp)
            seen.formUnion(apps)
        }
    }

    /// Opens the windows that were open last time, or the first one.
    func start() {
        showLeftHidden()
        fetchParked()
        let wanted = all.filter { !$0.clan.state.isClosed }
        (wanted.isEmpty ? Array(all.prefix(1)) : wanted).forEach(open)
        lastUsed = all.first(where: \.isOpen)
        windowCatch = WindowCatch(self)
    }

    /// Normally every app is shown again on quit. Apps still noted as hidden mean that App Clan
    /// crashed or was killed.
    private func showLeftHidden() {
        let log = Logger(subsystem: "dev.appclan.mac", category: "groups")
        for (id, pid) in hidden.pids {
            if let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == id {
                app.unhide()
                log.notice("showing \(id, privacy: .public) again, left hidden by the last run")
            }
            do { try hidden.remove(id) } catch {
                log.error("cannot save hidden apps: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The same for windows left in a corner of the screen: they go back to their group's place. One that cannot be
    /// found, as on another desktop or without access to its app, stays noted for the next start.
    private func fetchParked() {
        let log = Logger(subsystem: "dev.appclan.mac", category: "groups")
        let screens = NSScreen.screens.map { Layout.flip($0.frame, primaryHeight: Clan.primaryHeight) }
        for (icon, p) in corner.all {
            if NSRunningApplication(processIdentifier: p.pid)?.bundleIdentifier == p.bundleID {
                guard let w = AX.windows(p.pid).first(where: { AX.number($0) == p.number }), let f = AX.frame(w) else { continue }
                // The user may have moved it since.
                if Layout.isParked(f, screens: screens) {
                    let owner = all.first { $0.clan.state.members.contains { $0.id == icon } }
                    AX.setFrame(w, owner?.clan.targetFrame ?? p.frame)
                    log.notice("a window of \(p.bundleID, privacy: .public) is back from the corner, left there by the last run")
                }
            }
            do { try corner.set(nil, for: icon) } catch {
                log.error("cannot save parked windows: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The open group used most recently; keyboard shortcuts go to it. One on a desktop showing now
    /// comes first, or macOS would leave the desktop the user is working on.
    var current: Group? {
        let open = all.filter(\.isOpen)
        let last = open.first { $0 === lastUsed }
        guard open.count > 1, last?.shell?.isShown != true else { return last ?? open.first }
        return open.first { $0.shell?.isShown == true } ?? last ?? open.first
    }

    /// Before App Clan becomes the active app: groups on other desktops must not pull the user there.
    /// With no group on the desktop in use, going to one is what the user wants.
    func keepDesktop() {
        let shells = all.compactMap(\.shell)
        if shells.contains(where: \.isShown) { shells.forEach { $0.stayBehind() } }
    }

    func group(of clan: Clan) -> Group? { all.first { $0.clan === clan } }

    /// The other group holding this app.
    func owner(of bundleID: String, besides clan: Clan) -> Group? {
        all.first { $0.clan !== clan && $0.clan.state.members.contains { $0.bundleID == bundleID } }
    }

    func new() {
        let open = all.filter(\.isOpen).map(\.clan.currentFrame)
        let from = current?.clan.currentFrame, side = Preference.newSide
        let frame = from.map { Layout.cascade(from: $0, in: Clan.screen(containing: $0), avoiding: open, side) }
        let g = append(Clan(store: ClanStore.next(in: directory, besides: all.map(\.clan.store)), hidden: hidden, corner: corner, frame: frame, side: side))
        show(g)
    }

    /// Opens the group's window if needed and brings it to the front.
    func show(_ g: Group) {
        open(g)
        lastUsed = g
        if let id = g.clan.activeID { g.clan.select(id) } else { g.shell?.stack(around: []); g.shell?.focus() }
    }

    /// Goes to one app or window, in whichever group it is.
    func show(_ g: Group, member id: String) {
        open(g)
        lastUsed = g
        g.clan.select(id)
    }

    /// Closes the window and shows the group's apps again. The group can be reopened; an empty
    /// one is not worth keeping.
    func close(_ g: Group) {
        guard g.isOpen else { return }
        if g.clan.state.members.isEmpty { return delete(g) }
        shut(g)
        g.clan.setClosed(true)
    }

    func delete(_ g: Group) {
        shut(g)
        g.clan.deleteSaved()
        changes[ObjectIdentifier(g)] = nil
        all.removeAll { $0 === g }
    }

    /// Called on quit, so no window is left hidden.
    func showAllApps() { all.filter(\.isOpen).forEach { $0.clan.showAll() } }

    @discardableResult
    private func append(_ clan: Clan) -> Group {
        let g = Group(clan: clan)
        clan.used = { [weak self, weak g] in self?.lastUsed = g }
        clan.claim = { [weak self, weak clan] id in
            guard let self, let clan else { return }
            while let other = self.owner(of: id, besides: clan) { other.clan.removeApp(id) }
        }
        clan.windowClosed = { [weak self, weak clan] in if let clan { self?.windowClosed?(clan, $0) } }
        clan.needTrust = { [weak self] in self?.needTrust?($0) }
        // Menus list the members of every group.
        changes[ObjectIdentifier(g)] = clan.$state.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }
        all.append(g)
        return g
    }

    private func open(_ g: Group) {
        guard !g.isOpen else { return }
        objectWillChange.send()
        let clan = g.clan, shell = Shell(clan: clan, groups: self)
        g.shell = shell
        clan.placeShell = { [weak shell] in shell?.place(around: $0, occupied: $1, animated: $2) }
        clan.placeDivider = { [weak shell] in shell?.divide($0) }
        clan.sinkDivider = { [weak shell] in shell?.sinkDivider() }
        clan.cover = { [weak shell] in shell?.cover($0) }
        clan.stackShell = { [weak shell] in shell?.stack(around: $0) }
        clan.raiseShell = { [weak shell] in shell?.raise($0, around: $1) }
        clan.concealShell = { [weak shell] in shell?.conceal($0) }
        clan.verifyShell = { [weak shell] in shell?.verify() }
        clan.focusShell = { [weak shell] in shell?.focus() }
        clan.shellIsStacked = { [weak shell] in shell?.isStacked(around: $0, order: $1) ?? true }
        shell.place(around: clan.targetFrame, occupied: false)
        shell.stack(around: [])
        clan.setClosed(false)
        clan.start()
        if UserDefaults.standard.bool(forKey: Preference.opensApps) { clan.openAll() }
    }

    private func shut(_ g: Group) {
        guard let shell = g.shell else { return }
        objectWillChange.send()
        let clan = g.clan
        clan.stop()
        (clan.placeShell, clan.cover, clan.stackShell, clan.shellIsStacked) = (nil, nil, nil, nil)
        (clan.raiseShell, clan.focusShell, clan.concealShell, clan.verifyShell) = (nil, nil, nil, nil)
        (clan.placeDivider, clan.sinkDivider) = (nil, nil)
        shell.close()
        g.shell = nil
    }
}
