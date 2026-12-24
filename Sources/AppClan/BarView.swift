import AppClanCore
import SwiftUI
import UniformTypeIdentifiers

struct BarView: View {
    @ObservedObject var clan: Clan
    let groups: Groups
    @State private var dropping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                members
                ScrollView(showsIndicators: false) { members }
            }
            Spacer(minLength: 8)
            if !clan.lockedIDs.isEmpty {
                Button { AX.canControl(clan.lockedApps, ask: true) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 17))
                        Text("Cấp quyền").font(.system(size: 10))
                    }.foregroundStyle(.orange).frame(width: 64, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Cho App Clan xếp cửa sổ của các app có hình ổ khoá")
            }
            // One capsule for both, like grouped buttons in the toolbars of Finder and Mail.
            HStack(spacing: 0) {
                AddMenu(clan: clan, groups: groups)
                MoreMenu(clan: clan, groups: groups)
            }
            .padding(2)
            .background(.primary.opacity(0.07), in: Capsule())
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Any empty spot moves the group, like a title bar.
            DragArea(clan: clan)
                .background(Color(nsColor: ShellStyle.color))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: ShellStyle.outerRadius, bottomLeadingRadius: ShellStyle.outerRadius))
        }
        .overlay { if dropping { RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 2).padding(5).allowsHitTesting(false) } }
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { clan.add(url: url) } }
                }
            }
            return true
        }
    }

    private var members: some View {
        VStack(spacing: MemberButton.spacing) {
            ForEach(Array(clan.state.members.enumerated()), id: \.element.id) { i, m in
                MemberButton(clan: clan, member: m, index: i)
            }
            if clan.state.members.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down").font(.system(size: 20))
                    Text("Kéo app\nvào đây").font(.system(size: 11)).multilineTextAlignment(.center)
                }.foregroundStyle(.secondary).padding(.top, 20).allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) { marker }
        .padding(.top, 12)
    }
}

private extension BarView {
    /// Sits on the edge shared with the member window, points at the active member and slides
    /// from one to the next.
    @ViewBuilder var marker: some View {
        if let i = clan.state.members.firstIndex(where: { $0.id == clan.activeID }) {
            Capsule().fill(Color.accentColor).frame(width: 4, height: 28).padding(.trailing, 3)
                .offset(y: CGFloat(i) * (MemberButton.height + MemberButton.spacing) + (MemberButton.height - 28) / 2)
                .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: i)
                .allowsHitTesting(false)
        }
    }
}

private struct MemberButton: View {
    @ObservedObject var clan: Clan
    let member: Member
    let index: Int
    static let height: CGFloat = 50, spacing: CGFloat = 4
    private var fullName: String {
        let window = member.title.flatMap { $0.isEmpty ? nil : $0 }
        let own = [member.customName, member.name].compactMap { $0 }.joined(separator: " – ")
        return window.map { "\(own): \($0)" } ?? own
    }

    var body: some View {
        Button { clan.select(member.id) } label: {
            let caption = clan.caption(member)
            VStack(spacing: 1) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: member.path))
                    .resizable().frame(width: caption == nil ? 40 : 34, height: caption == nil ? 40 : 34)
                if let caption {
                    Text(caption).font(.system(size: 10)).lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(member.id == clan.activeID ? .primary : .secondary)
                        .padding(.horizontal, 6)
                }
            }
                .frame(width: Layout.barWidth)
                .frame(height: Self.height)
                .overlay(alignment: .topTrailing) {
                    if let badge = clan.badges[member.id] {
                        Text(badge).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(.red, in: Capsule()).padding(.trailing, 9)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if clan.lockedIDs.contains(member.id) {
                        Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.white)
                            .padding(4).background(.orange, in: Circle()).padding(.trailing, 11)
                    }
                }
                .opacity(clan.runningIDs.contains(member.id) ? 1 : 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(index < 9 ? "\(fullName)  ⌃⌥\(index + 1)" : fullName)
        .accessibilityLabel(fullName)
        .contextMenu {
            Button("Đổi tên…") { RunLoop.main.perform(rename) }
            Divider()
            Button("Đưa lên") { clan.move(member.id, by: -1) }
            Button("Đưa xuống") { clan.move(member.id, by: 1) }
            let more = clan.freeWindows.filter { $0.bundleID == member.bundleID }
            if !more.isEmpty {
                Menu("Thêm cửa sổ khác") {
                    ForEach(more) { w in Button(w.label) { clan.add(window: w) } }
                }
            }
            Divider()
            Button("Bỏ khỏi nhóm") { clan.remove(member.id) }
            Button("Thoát \(member.name)") { clan.app(member.id)?.terminate() }
        }
    }
}

private extension MemberButton {
    func rename() {
        NSApp.activate()
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = member.customName ?? ""
        field.placeholderString = member.title.map { WindowTitle.short($0, app: member.name) } ?? member.name
        let alert = NSAlert()
        alert.messageText = "Đặt tên cho \(clan.caption(member) ?? member.name)"
        alert.informativeText = "Tên hiện dưới icon trong danh sách. Để trống để dùng lại tên tự động."
        alert.icon = NSWorkspace.shared.icon(forFile: member.path)
        alert.accessoryView = field
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { clan.rename(member.id, to: field.stringValue) }
    }
}

/// Adds apps, or further windows of them, to the list.
private struct AddMenu: View {
    @ObservedObject var clan: Clan
    @ObservedObject var groups: Groups
    var body: some View {
        Menu {
            let ids = Set(clan.state.members.map(\.bundleID))
            let running = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.bundleURL != nil
                    && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !ids.contains($0.bundleIdentifier ?? "")
            }
            Section("Đang chạy") {
                ForEach(running, id: \.processIdentifier) { app in
                    Button(label(app)) { clan.add(url: app.bundleURL!) }
                }
            }
            if !clan.freeWindows.isEmpty {
                Section("Cửa sổ khác của app trong nhóm") {
                    ForEach(clan.freeWindows) { w in Button("\(w.app): \(w.label)") { clan.add(window: w) } }
                }
            }
            Button("Chọn app khác…", action: choose)
        } label: { Image(systemName: "plus") }
            .menuStyle(.button).buttonStyle(BarButtonStyle()).menuIndicator(.hidden).fixedSize()
            .help("Thêm app vào nhóm")
            .accessibilityLabel("Thêm app vào nhóm")
    }

    private func label(_ app: NSRunningApplication) -> String {
        let name = app.localizedName ?? "?"
        let elsewhere = app.bundleIdentifier.flatMap { groups.owner(of: $0, besides: clan) } != nil
        return elsewhere ? "\(name) (chuyển từ nhóm khác)" : name
    }

    private func choose() {
        NSApp.activate()
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.applicationBundle]
        p.allowsMultipleSelection = true
        p.begin { if $0 == .OK { p.urls.forEach(clan.add) } }
    }
}

/// Everything about the group itself and its window.
private struct MoreMenu: View {
    @ObservedObject var clan: Clan
    @ObservedObject var groups: Groups
    var body: some View {
        Menu {
            Button("Cửa sổ nhóm mới") { later { groups.new() } }
            let closed = groups.all.filter { !$0.isOpen }
            if !closed.isEmpty {
                Menu("Mở lại nhóm") {
                    ForEach(closed) { g in Button(g.clan.state.title) { later { groups.show(g) } } }
                }
            }
            if let g = groups.group(of: clan) {
                Button("Đóng cửa sổ nhóm này") { later { groups.close(g) } }
                Button("Xoá nhóm này…") { later { confirmDelete(g) } }
            }
            if !clan.canReadDock {
                Divider()
                Button("Bật số chưa đọc (cần quyền với Dock)") { AX.canControl([AX.dockID], ask: true) }
            }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(BarButtonStyle()).menuIndicator(.hidden).fixedSize()
            .help("Mở, đóng hoặc xoá nhóm")
            .accessibilityLabel("Chức năng khác của nhóm")
    }

    /// After the menu is done: closing takes away the view the menu belongs to.
    private func later(_ action: @escaping () -> Void) { RunLoop.main.perform(action) }

    private func confirmDelete(_ g: Group) {
        if !g.clan.state.members.isEmpty {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Xoá nhóm “\(g.clan.state.title)”?"
            alert.informativeText = "Các app vẫn còn trên máy và được hiện lại. Chỉ danh sách của nhóm này bị xoá, không khôi phục được."
            alert.addButton(withTitle: "Xoá nhóm").hasDestructiveAction = true
            alert.addButton(withTitle: "Huỷ")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        groups.delete(g)
    }
}

private struct DragArea: NSViewRepresentable {
    let clan: Clan
    func makeNSView(context: Context) -> ShellDragView { ShellDragView(clan: clan) }
    func updateNSView(_ v: ShellDragView, context: Context) {}
}
