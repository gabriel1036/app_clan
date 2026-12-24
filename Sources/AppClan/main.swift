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
        HotKeys.register { [weak self] in self?.groups.current?.clan.select(index: $0) }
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
        menu.addItem(withTitle: "Cửa sổ nhóm mới", action: #selector(newGroup), keyEquivalent: "n").target = self
        if groups.current != nil {
            menu.addItem(withTitle: "Đóng cửa sổ nhóm đang dùng", action: #selector(closeGroup), keyEquivalent: "w").target = self
        }
        menu.addItem(.separator())
        for g in groups.all {
            let item = menu.addItem(withTitle: g.clan.state.title, action: #selector(showGroup(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = g
            item.state = g.isOpen ? .on : .off
        }
    }

    @objc private func newGroup() { groups.new() }
    @objc private func closeGroup() { if let g = groups.current { groups.close(g) } }
    @objc private func showGroup(_ item: NSMenuItem) { if let g = item.representedObject as? Group { groups.show(g) } }

    private var explaining = false
    private func explainTrust(_ member: Member) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Cho App Clan xếp cửa sổ \(member.name)?"
        if #available(macOS 27.3, *) {
            alert.informativeText = "macOS sẽ hỏi quyền ở bước sau. Hãy bấm “Choose Apps” và chỉ chọn \(member.name); App Clan không cần quyền trên toàn máy.\n\nNếu không thấy hộp thoại, mở System Settings → Privacy & Security → System & App Protection Override."
        } else {
            alert.informativeText = "Bật App Clan trong System Settings → Privacy & Security → Accessibility."
        }
        alert.addButton(withTitle: "Xin quyền")
        alert.addButton(withTitle: "Mở cài đặt")
        alert.addButton(withTitle: "Để sau")
        switch alert.runModal() {
        case .alertFirstButtonReturn: AX.canControl([member.bundleID], ask: true)
        case .alertSecondButtonReturn: AX.openSettings()
        default: break
        }
    }

    private func explainClosed(_ clan: Clan, _ member: Member) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Cửa sổ “\(clan.caption(member) ?? member.name)” đã đóng"
        alert.informativeText = "Mở lại cửa sổ đó trong \(member.name) rồi bấm icon lần nữa, hoặc bỏ icon này khỏi nhóm."
        alert.addButton(withTitle: "Để sau")
        alert.addButton(withTitle: "Bỏ icon")
        if alert.runModal() == .alertSecondButtonReturn { clan.remove(member.id) }
    }

    private func explainOutside(_ clan: Clan, _ apps: [Member], _ windows: [Clan.FreeWindow]) {
        guard !explaining else { return }
        explaining = true
        defer { explaining = false }
        NSApp.activate()
        let names = apps.map(\.name).joined(separator: ", ")
        var list = windows.prefix(6).map { "• \($0.app): \($0.label)" }
        if windows.count > 6 { list.append("• và \(windows.count - 6) cửa sổ khác") }
        let alert = NSAlert()
        alert.messageText = "\(names) còn \(windows.count) cửa sổ ngoài nhóm"
        alert.informativeText = "macOS chỉ ẩn được cả app, nên khi bạn chuyển sang app khác trong nhóm, các cửa sổ này cũng bị ẩn theo:\n\n"
            + list.joined(separator: "\n")
        alert.addButton(withTitle: "Đã hiểu")
        alert.addButton(withTitle: "Thêm các cửa sổ này vào nhóm")
        alert.addButton(withTitle: "Bỏ \(names) khỏi nhóm")
        let shown = clan.activeID
        switch alert.runModal() {
        case .alertSecondButtonReturn:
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
        sub.addItem(withTitle: "Giới thiệu App Clan", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        sub.addItem(.separator())
        sub.addItem(withTitle: "Thoát App Clan", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        holder.submenu = sub
        menu.addItem(holder)
        // Without this menu ⌘C, ⌘V and ⌘A do nothing in text fields.
        let editHolder = NSMenuItem(), edit = NSMenu(title: "Sửa")
        edit.addItem(withTitle: "Cắt", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Sao chép", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Dán", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Chọn tất cả", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editHolder.submenu = edit
        menu.addItem(editHolder)
        let groupHolder = NSMenuItem(), groupMenu = NSMenu(title: "Nhóm")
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
        shell.stack(around: nil)
        clan.previewMembers(["/System/Applications/Mail.app", "/System/Applications/Messages.app", "/System/Applications/Notes.app"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            for name in [NSAppearance.Name.aqua, .darkAqua] {
                NSApp.appearance = NSAppearance(named: name)
                RunLoop.main.run(until: Date() + 0.3)
                var image = NSImage()
                NSApp.appearance!.performAsCurrentDrawingAppearance { image = shell.composedPreview(dark: name == .darkAqua) }
                let png = image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
                try? png?.write(to: URL(fileURLWithPath: path + (name == .aqua ? "-light.png" : "-dark.png")))
            }
            exit(0)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
