import AppClanCore
import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var groups: Groups!

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = CommandLine.arguments
        let snapshot = args.firstIndex(of: "--snapshot").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        let dir = snapshot == nil
            ? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AppClan")
            : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        groups = Groups(directory: dir)
        if let snapshot { return writeSnapshot(to: snapshot) }
        groups.needTrust = { [weak self] in self?.explainTrust($0) }
        groups.windowClosed = { [weak self] in self?.explainClosed($0, $1) }
        groups.windowsOutside = { [weak self] in self?.explainOutside($0, $1, $2) }
        buildMenu()
        HotKeys.shared.start { [weak self] action in
            guard let groups = self?.groups else { return }
            if action == .search { return SearchPanel.toggle(groups) }
            guard let clan = groups.current?.clan else { return }
            switch action {
            case .search: break
            case .next: clan.select(next: true)
            case .previous: clan.select(next: false)
            case .app(let i): clan.select(index: i)
            }
        }
        groups.start()
    }

    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if let g = groups.current ?? groups.all.first { groups.show(g) } else { groups.new() }
        return false
    }

    func applicationWillBecomeActive(_ n: Notification) { groups?.keepDesktop() }

    func applicationDidBecomeActive(_ n: Notification) {
        DispatchQueue.main.async {
            self.groups?.all.filter(\.isOpen).forEach { $0.clan.fixStacking() }
        }
    }

    func applicationWillTerminate(_ n: Notification) { groups.showAllApps() }

    // MARK: Group menus (menu bar and Dock)

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        fill(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    private func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: String(localized: "New Group Window"), action: #selector(newGroup), keyEquivalent: "n").target = self
        if groups.current != nil {
            menu.addItem(withTitle: String(localized: "Close Current Group Window"), action: #selector(closeGroup), keyEquivalent: "w").target = self
        }
        menu.addItem(withTitle: String(localized: "Find App or Window…"), action: #selector(find), keyEquivalent: "").target = self
        menu.addItem(.separator())
        for g in groups.all {
            let item = menu.addItem(withTitle: g.clan.state.title, action: #selector(showGroup(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = g
            item.image = g.clan.state.tint?.dot
            item.state = g.isOpen ? .on : .off
        }
    }

    @objc private func newGroup() { groups.new() }
    @objc private func find() { SearchPanel.show(groups) }
    /// ⌘W, which in the settings window is for that window.
    @objc private func closeGroup() {
        if let w = NSApp.keyWindow, w.styleMask.contains(.closable) { return w.performClose(nil) }
        if let g = groups.current { groups.close(g) }
    }
    @objc private func showSettings() { SettingsWindow.show() }
    @objc private func showGroup(_ item: NSMenuItem) { if let g = item.representedObject as? Group { groups.show(g) } }

    private var explaining = false
    private func explainTrust(_ member: Member) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        let alert = NSAlert()
        alert.messageText = String(localized: "Let App Clan arrange the windows of \(member.name)?")
        if #available(macOS 27.3, *) {
            alert.informativeText = String(localized: "macOS will ask for permission next. Click “Choose Apps” and select only \(member.name); App Clan does not need access to the whole Mac.\n\nIf no dialog appears, open System Settings → Privacy & Security → System & App Protection Override.")
        } else {
            alert.informativeText = String(localized: "Turn on App Clan in System Settings → Privacy & Security → Accessibility.")
        }
        alert.addButton(withTitle: String(localized: "Ask for Permission"))
        alert.addButton(withTitle: String(localized: "Open Settings"))
        alert.addButton(withTitle: String(localized: "Later"))
        switch Dialog.run(alert) {
        case .alertFirstButtonReturn: AX.canControl([member.bundleID], ask: true)
        case .alertSecondButtonReturn: AX.openSettings()
        default: break
        }
    }

    private func explainClosed(_ clan: Clan, _ member: Member) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        let alert = NSAlert()
        alert.messageText = String(localized: "The window “\(clan.caption(member) ?? member.name)” is closed")
        alert.informativeText = String(localized: "Open that window again in \(member.name) and click the icon once more, or remove this icon from the group.")
        alert.addButton(withTitle: String(localized: "Later"))
        alert.addButton(withTitle: String(localized: "Remove Icon"))
        if Dialog.run(alert) == .alertSecondButtonReturn { clan.remove(member.id) }
        clan.focusMember()
    }

    private func explainOutside(_ clan: Clan, _ apps: [Member], _ windows: [Clan.FreeWindow]) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        let names = apps.map(\.name).joined(separator: ", ")
        var list = windows.prefix(6).map { "• \($0.app): \($0.label)" }
        if windows.count > 6 { list.append(String(localized: "• and \(windows.count - 6) more")) }
        let alert = NSAlert()
        alert.messageText = String(localized: "Windows of \(names) outside the group: \(windows.count)")
        alert.informativeText = String(localized: "macOS can only hide an app as a whole. When you switch to another app in the group, these windows are hidden too:\n\n")
            + list.joined(separator: "\n")
        alert.addButton(withTitle: String(localized: "Got It"))
        alert.addButton(withTitle: String(localized: "Add These Windows to the Group"))
        alert.addButton(withTitle: String(localized: "Remove \(names) from the Group"))
        switch Dialog.run(alert) {
        case .alertSecondButtonReturn:
            let shown = clan.activeID
            // Some may have been closed or given an icon meanwhile.
            for w in windows where clan.freeWindows.contains(where: { $0.window == w.window }) { clan.add(window: w) }
            if let shown { clan.select(shown) }
        case .alertThirdButtonReturn: apps.forEach { clan.removeApp($0.bundleID) }
        default: clan.focusMember()
        }
    }

    private func buildMenu() {
        let menu = NSMenu()
        let holder = NSMenuItem(), sub = NSMenu(title: "App Clan")
        sub.addItem(withTitle: String(localized: "About App Clan"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        sub.addItem(.separator())
        sub.addItem(withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        sub.addItem(.separator())
        sub.addItem(withTitle: String(localized: "Quit App Clan"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        holder.submenu = sub
        menu.addItem(holder)
        // Without this menu ⌘C, ⌘V and ⌘A do nothing in text fields.
        let editHolder = NSMenuItem(), edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editHolder.submenu = edit
        menu.addItem(editHolder)
        let groupHolder = NSMenuItem(), groupMenu = NSMenu(title: String(localized: "Group"))
        groupMenu.delegate = self
        fill(groupMenu) // so that its shortcuts work before it is first opened
        groupHolder.submenu = groupMenu
        menu.addItem(groupHolder)
        NSApp.mainMenu = menu
    }

    /// Development aid: `AppClan --snapshot out` draws the group around a stand-in window.
    private func writeSnapshot(to path: String) {
        let clan = groups.all[0].clan, shell = Shell(clan: clan, groups: groups)
        shell.place(around: clan.targetFrame, occupied: false)
        shell.stack(around: [])
        clan.previewMembers(["/System/Applications/Mail.app", "/System/Applications/Messages.app", "/System/Applications/Notes.app"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            // In a narrow window only the icons of the tabs are left.
            // `shorter`: how much less than its place one window of two takes up, the first one if above zero.
            for (side, width, title, stacked, shorter) in [
                (ListSide.left, 530.0, "", nil as Bool?, 0.0), (.left, 530, "-two", false, 0), (.left, 530, "-two-stacked", true, 0),
                (.left, 530, "-two-short", false, 5), (.left, 530, "-two-fixed", false, -120), (.left, 530, "-two-fixed-first", false, 120), (.left, 530, "-two-narrow", true, -90),
                (.top, 530, "-tabs", nil, 0), (.top, 530, "-tabs-two", false, 0), (.top, 530, "-tabs-two-stacked", true, 0),
                (.top, 530, "-tabs-two-fixed", false, 120), (.top, 260, "-tabs-narrow", nil, 0),
            ] {
                clan.setSide(side)
                clan.previewPairs(stacked: stacked)
                shell.place(around: clan.targetFrame, occupied: false)
                for name in [NSAppearance.Name.aqua, .darkAqua] {
                    NSApp.appearance = NSAppearance(named: name)
                    var image = NSImage()
                    NSApp.appearance!.performAsCurrentDrawingAppearance {
                        _ = shell.composedPreview(dark: false, windowWidth: width, stacked: stacked, shorter: shorter) // gives the views their size
                        RunLoop.main.run(until: Date() + 0.3)
                        image = shell.composedPreview(dark: name == .darkAqua, windowWidth: width, stacked: stacked, shorter: shorter)
                    }
                    let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
                    try? png?.write(to: URL(fileURLWithPath: path + title + (name == .aqua ? "-light.png" : "-dark.png")))
                }
            }
            SettingsWindow.writePictures(to: path)
            SearchPanel.writePictures(self.groups, to: path)
            exit(0)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
