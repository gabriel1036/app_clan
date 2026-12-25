import AppClanCore
import SwiftUI
import UniformTypeIdentifiers

struct BarView: View {
    @ObservedObject var clan: Clan
    let groups: Groups
    @ObservedObject var reorder: Reorder
    @State private var dropping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                members
                ScrollViewReader { list in
                    ScrollView(showsIndicators: false) { members }
                        // A new app is as a rule the last one: show it right above the add button.
                        .onChange(of: clan.state.members.map(\.id)) { old, new in
                            if let added = new.first(where: { !old.contains($0) }) { list.scrollTo(added) }
                        }
                        .onReceive(reorder.reveal) { i in
                            guard clan.state.members.indices.contains(i) else { return }
                            withAnimation(Reorder.animation) { list.scrollTo(clan.state.members[i].id) }
                        }
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.visible = $0 }
            // The place the next app will take. Outside the scrolling list, so it is always in reach.
            AddMenu(clan: clan, groups: groups)
                .padding(.top, clan.state.members.isEmpty ? 0 : MemberButton.spacing)
            if clan.state.members.isEmpty {
                Text("or\ndrag apps\nhere").font(.system(size: 9)).multilineTextAlignment(.center).fixedSize()
                    .foregroundStyle(.secondary).allowsHitTesting(false)
            }
            Spacer(minLength: 8)
            if !clan.lockedIDs.isEmpty {
                Button { AX.canControl(clan.lockedApps, ask: true) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 17))
                        Text("Allow").font(.system(size: 9)).fixedSize()
                    }.foregroundStyle(.orange).frame(width: Layout.barWidth, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Let App Clan arrange the windows of the apps with a lock")
            }
            MoreMenu(clan: clan, groups: groups)
                .padding(2)
                .background(.primary.opacity(0.07), in: Circle())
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
                let lifted = reorder.held && reorder.id == m.id
                MemberButton(clan: clan, member: m, index: i)
                    .scaleEffect(lifted ? 1.12 : 1)
                    .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: 5, y: 2)
                    .modifier(Shift(y: reorder.shift(i, id: m.id), instant: lifted))
                    .zIndex(reorder.id == m.id ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) { marker }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.list = $0 }
        .padding(.top, 12)
    }
}

private extension BarView {
    /// Sits on the edge shared with the member window, points at the active member and slides
    /// from one to the next.
    @ViewBuilder var marker: some View {
        if let i = clan.state.members.firstIndex(where: { $0.id == clan.activeID }) {
            Capsule().fill(Color.accentColor).frame(width: 4, height: 28).padding(.trailing, 3)
                .offset(y: CGFloat(i) * Reorder.step + (MemberButton.height - 28) / 2)
                .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: clan.activeID)
                .modifier(Shift(y: reorder.shift(i, id: clan.activeID ?? ""), instant: reorder.held && reorder.id == clan.activeID))
                .allowsHitTesting(false)
        }
    }
}

/// `instant`: under the mouse, which no animation may lag behind.
private struct Shift: ViewModifier {
    let y: CGFloat, instant: Bool
    func body(content: Content) -> some View {
        content.offset(y: y).transaction(value: y) { if instant { $0.animation = nil } }
    }
}

struct MemberButton: View {
    @ObservedObject var clan: Clan
    let member: Member
    let index: Int
    static let height: CGFloat = 50, spacing: CGFloat = 4, icon: CGFloat = 34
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
                    .resizable().frame(width: Self.icon, height: Self.icon)
                if let caption {
                    Text(caption).font(.system(size: 10)).lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(member.id == clan.activeID ? .primary : .secondary)
                        .padding(.horizontal, 4)
                }
            }
                .frame(width: Layout.barWidth)
                .frame(height: Self.height)
                .overlay(alignment: .topTrailing) {
                    if let badge = clan.badges[member.id] {
                        Text(badge).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(.red, in: Capsule()).padding(.trailing, 3)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if clan.lockedIDs.contains(member.id) {
                        Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.white)
                            .padding(4).background(.orange, in: Circle()).padding(.trailing, 5)
                    }
                }
                .opacity(clan.runningIDs.contains(member.id) ? 1 : 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(index < 9 ? "\(fullName)  ⌃⌥\(index + 1)" : fullName)
        .accessibilityLabel(fullName)
        // Dragging is out of reach for VoiceOver.
        .accessibilityAction(named: "Move Up") { clan.move(member.id, by: -1) }
        .accessibilityAction(named: "Move Down") { clan.move(member.id, by: 1) }
        .contextMenu {
            Button("Rename…") { RunLoop.main.perform(rename) }
            Divider()
            let more = clan.freeWindows.filter { $0.bundleID == member.bundleID }
            if !more.isEmpty {
                Menu("Add Another Window") {
                    ForEach(more) { w in Button(w.label) { clan.add(window: w) } }
                }
            }
            Divider()
            Button("Remove from Group") { clan.remove(member.id) }
            Button("Quit \(member.name)") { clan.app(member.id)?.terminate() }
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
        alert.messageText = String(localized: "Name for \(clan.caption(member) ?? member.name)")
        alert.informativeText = String(localized: "The name appears below the icon in the list. Leave it empty to use the automatic name again.")
        alert.icon = NSWorkspace.shared.icon(forFile: member.path)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { clan.rename(member.id, to: field.stringValue) }
    }
}

/// Adds apps, or further windows of them, to the list. As large as a member, so that a new app
/// appears where this was and this moves down one place.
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
            Section("Running") {
                ForEach(running, id: \.processIdentifier) { app in
                    Button(label(app)) { clan.add(url: app.bundleURL!) }
                }
            }
            if !clan.freeWindows.isEmpty {
                Section("Other Windows of Apps in the Group") {
                    ForEach(clan.freeWindows) { w in Button("\(w.app): \(w.label)") { clan.add(window: w) } }
                }
            }
            Button("Choose Another App…", action: choose)
        } label: { Image(systemName: "plus") }
            .menuStyle(.button).buttonStyle(AddButtonStyle(icon: MemberButton.icon, height: MemberButton.height)).menuIndicator(.hidden).fixedSize()
            .help("Add an app to the group")
            .accessibilityLabel("Add an app to the group")
    }

    private func label(_ app: NSRunningApplication) -> String {
        let name = app.localizedName ?? "?"
        let elsewhere = app.bundleIdentifier.flatMap { groups.owner(of: $0, besides: clan) } != nil
        return elsewhere ? String(localized: "\(name) (move from another group)") : name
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
            Button("New Group Window") { later { groups.new() } }
            let closed = groups.all.filter { !$0.isOpen }
            if !closed.isEmpty {
                Menu("Reopen Group") {
                    ForEach(closed) { g in Button(g.clan.state.title) { later { groups.show(g) } } }
                }
            }
            if let g = groups.group(of: clan) {
                Button("Close This Group Window") { later { groups.close(g) } }
                Button("Delete This Group…") { later { confirmDelete(g) } }
            }
            if !clan.canReadDock {
                Divider()
                Button("Show Unread Counts (needs permission for the Dock)") { AX.canControl([AX.dockID], ask: true) }
            }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(BarButtonStyle()).menuIndicator(.hidden).fixedSize()
            .help("Open, close or delete groups")
            .accessibilityLabel("More group actions")
    }

    /// After the menu is done: closing takes away the view the menu belongs to.
    private func later(_ action: @escaping () -> Void) { RunLoop.main.perform(action) }

    private func confirmDelete(_ g: Group) {
        if !g.clan.state.members.isEmpty {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete the group “\(g.clan.state.title)”?")
            alert.informativeText = String(localized: "The apps stay on your Mac and are shown again. Only this group’s list is deleted. This cannot be undone.")
            alert.addButton(withTitle: String(localized: "Delete Group")).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel"))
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
