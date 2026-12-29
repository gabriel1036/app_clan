import AppClanCore
import SwiftUI
import UniformTypeIdentifiers

struct BarView: View {
    @ObservedObject var clan: Clan
    let groups: Groups
    @ObservedObject var reorder: Reorder
    @State private var dropping = false
    @State private var spring = Spring()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        list
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                // Any empty spot moves the group, like a title bar.
                let r = ShellStyle.outerRadius, left = reorder.side == .left
                DragArea(clan: clan)
                    .background(Color(nsColor: ShellStyle.color))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: left ? r : 0, topTrailingRadius: left ? 0 : r))
            }
            .overlay {
                if dropping {
                    RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor, lineWidth: 2)
                        .padding(reorder.side == .left ? 5 : 3).allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .item], delegate: ListDrop(clan: clan, reorder: reorder, spring: spring, dropping: $dropping))
    }

    /// Goes by what the shell shows, so that view and window turn together.
    @ViewBuilder private var list: some View {
        switch reorder.side {
        case .left: column
        case .top: GeometryReader { row($0.size.width) }
        }
    }

    /// The members one by one, and the two of a pair as one.
    private func blocks<V: View>(@ViewBuilder _ view: @escaping (Block) -> V) -> some View {
        ForEach(Array(clan.state.blocks.enumerated()), id: \.element.id) { i, block in
            view(block).modifier(Movable(reorder: reorder, index: i, id: block.id))
        }
    }

    // MARK: Icons on the left

    private var column: some View {
        VStack(spacing: 0) {
            // Outside the scrolling list, like the add button.
            if let name = clan.state.name {
                GroupLabel(clan: clan, name: name, size: 9, inset: 3, lines: 2).frame(width: Layout.barWidth - 6).padding(.top, 10)
            }
            ViewThatFits(in: .vertical) {
                icons
                ScrollViewReader { list in
                    ScrollView(showsIndicators: false) { icons }.modifier(Reveal(clan: clan, reorder: reorder, list: list))
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.visible = $0 }
            // The place the next app will take. Outside the scrolling list, so it is always in reach.
            AddMenu(clan: clan, groups: groups, icon: MemberButton.icon, size: CGSize(width: Layout.barWidth, height: MemberButton.height))
                .padding(.top, clan.state.members.isEmpty ? 0 : MemberButton.spacing)
            if clan.state.members.isEmpty {
                Text("or\ndrag apps\nhere").font(.system(size: 9)).multilineTextAlignment(.center).fixedSize()
                    .foregroundStyle(.secondary).allowsHitTesting(false)
            }
            Spacer(minLength: 8)
            if !clan.lockedIDs.isEmpty {
                AllowButton(clan: clan) {
                    VStack(spacing: 2) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 17))
                        Text("Allow").font(.system(size: 9)).fixedSize()
                    }.frame(width: Layout.barWidth, height: 44)
                }
            }
            MoreMenu(clan: clan, groups: groups)
                .padding(2)
                .background(.primary.opacity(0.07), in: Circle())
                .padding(.bottom, 12)
        }
    }

    private var icons: some View {
        VStack(spacing: MemberButton.spacing) {
            blocks { block in
                VStack(spacing: MemberButton.spacing) {
                    ForEach(block.numbered, id: \.member.id) { MemberButton(clan: clan, member: $0.member, index: $0.index) }
                }
                .background { PairFrame(block: block, radius: 12).padding(.horizontal, 4) }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            // On the edge shared with the member window.
            markers(CGSize(width: 4, height: 28), step: MemberButton.height + MemberButton.spacing, item: MemberButton.height).padding(.trailing, 3)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.list = $0 }
        .padding(.top, 12)
    }

    // MARK: Tabs on top

    private static let end: CGFloat = 6, add = CGSize(width: 30, height: ListSide.top.thickness), more: CGFloat = 28, allow: CGFloat = 76
    /// Always left free, to take hold of the group.
    private static let handle: CGFloat = 24

    private func row(_ width: CGFloat) -> some View {
        let locked = !clan.lockedIDs.isEmpty, count = clan.state.members.count
        let room = width - 2 * Self.end - Self.add.width - Self.handle - Self.more - (locked ? Self.allow : 0)
        let name = clan.state.name, label = name.map { GroupLabel.width($0) + Self.end } ?? 0
        let named = name != nil && TabRow.hasRoom(for: label, count: count, in: room)
        let metrics = TabRow(count: count, room: named ? room - label : room)
        return HStack(spacing: 0) {
            if named, let name {
                GroupLabel(clan: clan, name: name, size: GroupLabel.tabSize, inset: GroupLabel.tabInset)
                    .frame(width: GroupLabel.width(name)).padding(.trailing, Self.end)
            }
            ScrollViewReader { list in
                ScrollView(.horizontal, showsIndicators: false) { tabs(metrics) }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .modifier(Reveal(clan: clan, reorder: reorder, list: list))
            }
            .frame(width: metrics.visible)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.visible = $0 }
            // Next to the last tab, as in a browser.
            AddMenu(clan: clan, groups: groups, icon: 26, size: Self.add)
            if count == 0 {
                Text("or drag apps here").font(.system(size: 11)).lineLimit(1).foregroundStyle(.secondary).allowsHitTesting(false)
            }
            Spacer(minLength: 0)
            if locked {
                AllowButton(clan: clan) {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 13))
                        Text("Allow").font(.system(size: 11)).lineLimit(1)
                    }.frame(maxWidth: Self.allow, maxHeight: .infinity)
                }
            }
            MoreMenu(clan: clan, groups: groups)
        }
        .padding(.horizontal, Self.end)
        .onChange(of: metrics.width, initial: true) { reorder.tab = metrics.width }
    }

    private func tabs(_ metrics: TabRow) -> some View {
        HStack(spacing: TabRow.spacing) {
            blocks { block in
                HStack(spacing: TabRow.spacing) {
                    ForEach(block.numbered, id: \.member.id) {
                        TabButton(clan: clan, member: $0.member, index: $0.index, width: metrics.width, showsTitle: metrics.showsTitles)
                    }
                }
                .background { PairFrame(block: block, radius: 8).frame(height: 28) }
            }
        }
        .overlay(alignment: .bottomLeading) {
            markers(CGSize(width: metrics.showsTitles ? 28 : 18, height: 3), step: metrics.width + TabRow.spacing, item: metrics.width)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { reorder.list = $0 }
    }

    /// Sit on the edge shared with the member window, point at the active member and at the one shown
    /// beside it, and slide from one to the next.
    private func markers(_ size: CGSize, step: CGFloat, item: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            marker(clan.mateID, size, step: step, item: item).opacity(0.4)
            marker(clan.activeID, size, step: step, item: item)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func marker(_ id: String?, _ size: CGSize, step: CGFloat, item: CGFloat) -> some View {
        if let id, let i = clan.state.members.firstIndex(where: { $0.id == id }), let b = clan.state.blocks.firstIndex(where: { $0.contains(id) }) {
            let left = reorder.side == .left, start = CGFloat(i) * step + (item - (left ? size.height : size.width)) / 2
            Capsule().fill(clan.state.accent(of: id)).frame(width: size.width, height: size.height)
                .offset(x: left ? 0 : start, y: left ? start : 0)
                .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: id)
                .modifier(Shift(by: reorder.shift(b, id: clan.state.blocks[b].id), side: reorder.side, instant: reorder.held && reorder.id == clan.state.blocks[b].id))
        }
    }
}

/// The name the user gave the group, before its first icon or tab, as browsers show it. A click changes it; a
/// drag moves the group, as from any other spot that is not an icon, see `ShellPanel`.
private struct GroupLabel: View {
    let clan: Clan
    let name: String
    let size: CGFloat, inset: CGFloat
    var lines = 1
    @State private var pointer = PointerWatch.State()
    static let tabSize: CGFloat = 11, tabInset: CGFloat = 8
    private static let widest: CGFloat = 120

    /// In a row of tabs. A longer name is cut.
    static func width(_ name: String) -> CGFloat {
        let text = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: tabSize, weight: .semibold)]).width
        return min(text.rounded(.up) + 2 * tabInset + 1, widest)
    }

    var body: some View {
        Button { RunLoop.main.soon(clan.askForName) } label: {
            Text(verbatim: name).font(.system(size: size, weight: .semibold)).lineLimit(lines).truncationMode(.tail).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.primary.opacity(pointer.inside ? 0.95 : 0.7))
                .padding(.horizontal, inset).padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(.primary.opacity(pointer.inside ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { PointerWatch { pointer = $0 } }
        .help([name, String(localized: "Click to rename the group, drag to move it")].joined(separator: "\n"))
        .accessibilityLabel(Text("Group \(name)"))
        .accessibilityHint(Text("Rename Group…"))
    }
}

/// Apps dropped on the list are added. Anything else held over an icon brings its app to the front, to
/// be dropped there, as with the icons in the Dock.
private struct ListDrop: DropDelegate {
    let clan: Clan, reorder: Reorder, spring: Spring
    @Binding var dropping: Bool

    /// Read as soon as the drag arrives, unlike what `DropInfo` offers.
    private var apps: [URL] {
        let urls = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension == "app" }
    }

    func dropEntered(info: DropInfo) {
        spring.adds = !apps.isEmpty
        dropping = spring.adds
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        if !spring.adds { spring.hold(over: reorder.member(at: info.location), clan) }
        return DropProposal(operation: spring.adds ? .copy : .cancel)
    }
    func dropExited(info: DropInfo) { end() }
    func performDrop(info: DropInfo) -> Bool {
        defer { end() }
        let apps = apps
        guard spring.adds, !apps.isEmpty else { return false }
        DispatchQueue.main.async { apps.forEach(clan.add) }
        return true
    }
    private func end() { dropping = false; spring.hold(over: nil, clan) }
}

/// Counts how long something has been held over the same icon.
private final class Spring {
    static let time: TimeInterval = 0.6
    var adds = false
    private var id: String?
    private var timer: Timer?

    func hold(over id: String?, _ clan: Clan) {
        guard id != self.id else { return }
        self.id = id
        timer?.invalidate()
        guard let id else { return }
        let t = Timer(timeInterval: Self.time, repeats: false) { [weak clan] _ in clan?.spring(to: id) }
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }
}

/// Scrolls to what the user should see.
private struct Reveal: ViewModifier {
    @ObservedObject var clan: Clan
    let reorder: Reorder, list: ScrollViewProxy
    func body(content: Content) -> some View {
        content
            // A new app is as a rule the last one: show it next to the add button.
            .onChange(of: clan.state.members.map(\.id)) { old, new in
                if let added = new.first(where: { !old.contains($0) }) { list.scrollTo(added) }
            }
            // It may have been chosen with a shortcut.
            .onChange(of: clan.activeID) { _, id in
                if let id, !reorder.held { withAnimation(Reorder.animation) { list.scrollTo(id) } }
            }
            .onReceive(reorder.reveal) { i in
                guard clan.state.members.indices.contains(i) else { return }
                withAnimation(Reorder.animation) { list.scrollTo(clan.state.members[i].id) }
            }
    }
}

private extension Block {
    /// With their places in the whole list.
    var numbered: [(index: Int, member: Member)] { members.enumerated().map { (start + $0, $1) } }
}

/// Holds the icons or tabs of a pair together.
private struct PairFrame: View {
    let block: Block, radius: CGFloat
    var body: some View {
        if block.members.count > 1 { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.primary.opacity(0.12)) }
    }
}

/// An icon or tab, or a pair of them, that follows the mouse, or makes room for the one that does.
private struct Movable: ViewModifier {
    @ObservedObject var reorder: Reorder
    let index: Int, id: String
    func body(content: Content) -> some View {
        let lifted = reorder.held && reorder.id == id
        content
            .scaleEffect(lifted ? (reorder.side == .left ? 1.12 : 1.04) : 1)
            .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: reorder.side == .left ? 5 : 3, y: reorder.side == .left ? 2 : 1)
            .modifier(Shift(by: reorder.shift(index, id: id), side: reorder.side, instant: lifted))
            .zIndex(reorder.id == id ? 1 : 0)
    }
}

/// `instant`: under the mouse, which no animation may lag behind.
private struct Shift: ViewModifier {
    let by: CGFloat, side: ListSide, instant: Bool
    func body(content: Content) -> some View {
        content.offset(x: side == .top ? by : 0, y: side == .left ? by : 0).transaction(value: by) { if instant { $0.animation = nil } }
    }
}

private struct AllowButton<Label: View>: View {
    @ObservedObject var clan: Clan
    @ViewBuilder let label: Label
    var body: some View {
        Button { AX.canControl(clan.lockedApps, ask: true) } label: { label.foregroundStyle(.orange).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help("Let App Clan arrange the windows of the apps with a lock")
    }
}

private extension Member {
    /// Where to shorten a name there is no room for: of "Terminal 2" the end counts.
    func cut(_ label: String) -> Text.TruncationMode { number != nil && label == numberedName ? .middle : .tail }
}

struct MemberButton: View {
    @ObservedObject var clan: Clan
    let member: Member
    let index: Int
    static let height: CGFloat = 50, spacing: CGFloat = 4, icon: CGFloat = 34

    var body: some View {
        Button { clan.select(member.id) } label: {
            let caption = clan.caption(member)
            VStack(spacing: 1) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: member.path))
                    .resizable().frame(width: Self.icon, height: Self.icon)
                    .background {
                        if let tint = member.tint {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(nsColor: tint.color).opacity(0.45)).padding(-1)
                        }
                    }
                if let caption {
                    let cut = member.cut(caption)
                    Text(caption).font(.system(size: 10)).lineLimit(1).minimumScaleFactor(cut == .middle ? 0.85 : 1).truncationMode(cut)
                        .foregroundStyle([clan.activeID, clan.mateID].contains(member.id) ? .primary : .secondary)
                        .padding(.horizontal, 4)
                }
            }
                .frame(width: Layout.barWidth)
                .frame(height: Self.height)
                .overlay(alignment: .topTrailing) {
                    if let badge = clan.badges[member.id] { Badge(text: badge, size: 10).padding(.trailing, 3) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if clan.lockedIDs.contains(member.id) { Lock(size: 9).padding(.trailing, 5) }
                }
                .opacity(clan.runningIDs.contains(member.id) ? 1 : 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(MemberActions(clan: clan, member: member, index: index))
    }
}

/// Like a browser's tab: icon, title and unread count, and × while the pointer is over it.
private struct TabButton: View {
    @ObservedObject var clan: Clan
    let member: Member
    let index: Int
    let width: CGFloat, showsTitle: Bool
    @State private var pointer = PointerWatch.State()
    private static let close: CGFloat = 16

    var body: some View {
        let active = member.id == clan.activeID, shown = active || member.id == clan.mateID, badge = clan.badges[member.id]
        Button { clan.select(member.id) } label: {
            HStack(spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: member.path))
                    .resizable().frame(width: 18, height: 18)
                    .overlay(alignment: .bottomTrailing) { if clan.lockedIDs.contains(member.id) { Lock(size: 6).offset(x: 4, y: 3) } }
                if showsTitle {
                    let title = clan.tabTitle(member)
                    Text(verbatim: title).font(.system(size: 12)).lineLimit(1).truncationMode(member.cut(title))
                        .foregroundStyle(shown ? .primary : .secondary)
                    Spacer(minLength: 0)
                    if pointer.inside { Color.clear.frame(width: Self.close, height: 1) } else if let badge { Badge(text: badge, size: 10) }
                }
            }
            .padding(.leading, showsTitle ? 8 : 0).padding(.trailing, showsTitle ? 6 : 0)
            .frame(width: width, height: 28)
            .overlay(alignment: .topTrailing) { if !showsTitle, let badge { Badge(text: badge, size: 8) } }
            .background(.primary.opacity(active ? 0.1 : shown || pointer.inside ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .background {
                if let tint = member.tint { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: tint.color).opacity(0.28)) }
            }
            .opacity(clan.runningIDs.contains(member.id) ? 1 : 0.5)
            .frame(height: ListSide.top.thickness)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { PointerWatch { pointer = $0 } }
        .overlay(alignment: .trailing) {
            if showsTitle, pointer.inside {
                Button { clan.remove(member.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: Self.close, height: Self.close).background(.primary.opacity(0.08), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).padding(.trailing, 6)
                .help("Remove from Group").accessibilityLabel("Remove from Group")
            }
        }
        .modifier(MemberActions(clan: clan, member: member, index: index))
    }
}

private struct Badge: View {
    let text: String, size: CGFloat
    var body: some View {
        Text(verbatim: text).font(.system(size: size, weight: .bold)).foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, size / 2).padding(.vertical, 1).background(.red, in: Capsule())
    }
}

private struct Lock: View {
    let size: CGFloat
    var body: some View {
        Image(systemName: "lock.fill").font(.system(size: size)).foregroundStyle(.white)
            .padding(size * 0.45).background(.orange, in: Circle())
    }
}

/// What an icon and a tab have in common besides showing their app. Its menu holds everything about this one
/// app or window; what is about the group or App Clan itself is in `MoreMenu`.
private struct MemberActions: ViewModifier {
    @ObservedObject var clan: Clan
    let member: Member
    let index: Int
    @ObservedObject private var hotKeys = HotKeys.shared
    private var fullName: String {
        let window = (clan.titles[member.id] ?? member.title).flatMap { $0.isEmpty || $0 == member.name ? nil : $0 }
        let own = member.customName.map { "\($0) – \(member.name)" } ?? member.numberedName
        return window.map { "\(own): \($0)" } ?? own
    }

    /// Names the one it is paired with.
    private var beside: String? {
        let id = clan.state.pair(of: member.id)?.other(than: member.id)
        return clan.state.members.first { $0.id == id }.map { String(localized: "Side by side with \(clan.caption($0) ?? $0.name)") }
    }

    func body(content: Content) -> some View {
        let left = clan.state.side == .left
        content
        .help([[fullName, hotKeys.keys[.app(index)]?.label].compactMap { $0 }.joined(separator: "  "), beside].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityLabel(fullName)
        .accessibilityValue(beside ?? "")
        // Dragging is out of reach for VoiceOver.
        .accessibilityAction(named: left ? Text("Move Up") : Text("Move Left")) { clan.move(member.id, by: -1) }
        .accessibilityAction(named: left ? Text("Move Down") : Text("Move Right")) { clan.move(member.id, by: 1) }
        .contextMenu {
            if clan.lockedIDs.contains(member.id) {
                Button("Allow App Clan to Arrange Its Windows…") { AX.canControl([member.bundleID], ask: true) }
                Divider()
            }
            Button("Rename…") { RunLoop.main.soon(rename) }
            Picker("Icon Color", selection: Binding(get: { member.tint }, set: { clan.setTint($0, of: member.id) })) {
                Text("None").tag(IconColor?.none)
                ForEach(IconColor.allCases) { c in
                    Label { Text(verbatim: c.title) } icon: { Image(nsImage: c.dot) }.tag(IconColor?.some(c))
                }
            }
            .pickerStyle(.menu)
            Divider()
            sideBySide
            let more = clan.freeWindows.filter { $0.bundleID == member.bundleID }
            if !more.isEmpty {
                Menu("Add Another Window") {
                    ForEach(more) { w in Button(w.label) { clan.add(window: w) } }
                }
            }
            Toggle("Add New Windows Automatically", isOn: Binding(get: { clan.addsWindows(member) }, set: { clan.setAddsWindows($0, member) }))
            Divider()
            Button("Remove from Group") { clan.remove(member.id) }
            Button("Close Window") { clan.closeWindow(of: member.id) }
                .disabled(!clan.runningIDs.contains(member.id) || clan.lockedIDs.contains(member.id))
        }
    }
}

private extension MemberActions {
    @ViewBuilder var sideBySide: some View {
        let pair = clan.state.pair(of: member.id), others = clan.state.members.filter { $0.id != member.id && pair?.other(than: $0.id) == nil }
        if let pair {
            Button("Show Alone") { clan.endPair(keeping: member.id) }
            Button("Swap Places") { clan.swapPair(of: member.id) }
            Toggle("One Above the Other", isOn: Binding(get: { pair.isStacked }, set: { clan.stackPair(of: member.id, $0) }))
        } else if let active = others.first(where: { $0.id == clan.activeID }), clan.state.pair(of: active.id) == nil {
            Button("Show Beside \(clan.caption(active) ?? active.name)") { clan.show(member.id, beside: active.id) }
        }
        if !others.isEmpty {
            let paired = others.filter { clan.state.pair(of: $0.id) != nil }
            Menu("Show Side by Side With") {
                choices(others.filter { clan.state.pair(of: $0.id) == nil })
                // Theirs ends then.
                if !paired.isEmpty { Section("In Another Pair") { choices(paired) } }
            }
            Divider()
        } else if pair != nil { Divider() }
    }

    func choices(_ members: [Member]) -> some View {
        ForEach(members) { m in Button(clan.caption(m) ?? m.name) { clan.show(m.id, beside: member.id) } }
    }

    func rename() {
        var unnamed = clan.state
        unnamed.rename(member.id, to: "")
        let instead = unnamed.members.first { $0.id == member.id }?.label(title: clan.titles[member.id] ?? member.title) ?? member.name
        let name = askName(member.customName, instead: instead,
                           title: String(localized: "Name for \(clan.caption(member) ?? member.name)"),
                           info: String(localized: "The name appears in the list. Leave it empty to use the automatic name again."),
                           icon: NSWorkspace.shared.icon(forFile: member.path))
        if let name { clan.rename(member.id, to: name) }
    }
}

private extension Clan {
    /// Lets the user name the group.
    func askForName() {
        var unnamed = state
        unnamed.rename(to: "")
        let name = askName(state.name, instead: unnamed.title, title: String(localized: "Name for this group"),
                           info: String(localized: "The name appears at the start of the list, in menus and in Mission Control. Leave it empty to use the names of the apps again."),
                           icon: nil)
        if let name { renameGroup(to: name) }
    }
}

/// nil when the user cancels, or has not answered another dialog yet. `instead`: what is used when the name is left empty.
private func askName(_ name: String?, instead: String, title: String, info: String, icon: NSImage?) -> String? {
    guard !Dialog.showOpenOne() else { return nil }
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
    field.stringValue = name ?? ""
    field.placeholderString = instead
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = info
    alert.icon = icon
    alert.accessoryView = field
    alert.addButton(withTitle: String(localized: "Save"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    alert.window.initialFirstResponder = field
    return Dialog.run(alert) == .alertFirstButtonReturn ? field.stringValue : nil
}

extension ClanState {
    /// Marks the app in use, in the colour of its icon if it has one.
    func accent(of id: String?) -> Color {
        members.first { $0.id == id }?.tint.map { Color(nsColor: $0.color) } ?? .accentColor
    }
}

extension IconColor {
    var color: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .gray: .systemGray
        }
    }

    var title: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .blue: String(localized: "Blue")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .gray: String(localized: "Gray")
        }
    }

    /// For menus, which draw symbols in the text's colour only.
    var dot: NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
            self.color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }
}

/// Adds apps, or further windows of them, to the list. As large as a member, so that a new app
/// appears where this was and this moves down one place.
private struct AddMenu: View {
    @ObservedObject var clan: Clan
    @ObservedObject var groups: Groups
    let icon: CGFloat, size: CGSize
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
            .menuStyle(.button).buttonStyle(AddButtonStyle(icon: icon, size: size)).menuIndicator(.hidden).fixedSize()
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

/// Everything about the group itself, and then about App Clan as a whole. Nothing about a single app: that is
/// in the menu of its icon, see `MemberActions`.
private struct MoreMenu: View {
    @ObservedObject var clan: Clan
    @ObservedObject var groups: Groups
    var body: some View {
        Menu {
            Section(clan.state.name ?? String(localized: "This Group")) {
                Button("Rename Group…") { later(clan.askForName) }
                Picker("List Position", selection: Binding(get: { clan.state.side }, set: { side in later { clan.setSide(side) } })) {
                    ForEach(ListSide.allCases) { Text(verbatim: $0.title).tag($0) }
                }
                Button("Open All Apps", action: clan.openAll).disabled(!clan.canOpenMore)
                if let g = groups.group(of: clan) {
                    Button("Close This Group Window") { later { groups.close(g) } }
                    Button("Delete This Group…") { later { confirmDelete(g) } }
                }
            }
            Section("App Clan") {
                Button("New Group Window") { later { groups.new() } }
                let closed = groups.all.filter { !$0.isOpen }
                if !closed.isEmpty {
                    Menu("Reopen Group") {
                        ForEach(closed) { g in Button(g.clan.state.title) { later { groups.show(g) } } }
                    }
                }
                Button("Find App or Window…") { later { SearchPanel.show(groups) } }
                if !clan.canReadDock {
                    Button("Show Unread Counts (needs permission for the Dock)") { AX.canControl([AX.dockID], ask: true) }
                }
                Button("Settings…") { later(SettingsWindow.show) }
            }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(BarButtonStyle()).menuIndicator(.hidden).fixedSize()
            .help("This group, other groups and settings")
            .accessibilityLabel("More group actions")
    }

    /// After the menu is done: closing takes away the view the menu belongs to.
    private func later(_ action: @escaping () -> Void) { RunLoop.main.soon(action) }

    private func confirmDelete(_ g: Group) {
        guard !Dialog.showOpenOne() else { return }
        if !g.clan.state.members.isEmpty {
            let alert = NSAlert()
            alert.messageText = String(localized: "Delete the group “\(g.clan.state.title)”?")
            alert.informativeText = String(localized: "The apps stay on your Mac and are shown again. Only this group’s list is deleted. This cannot be undone.")
            alert.addButton(withTitle: String(localized: "Delete Group")).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard Dialog.run(alert) == .alertFirstButtonReturn else { return }
        }
        groups.delete(g)
    }
}

private struct DragArea: NSViewRepresentable {
    let clan: Clan
    func makeNSView(context: Context) -> ShellDragView { ShellDragView(clan: clan) }
    func updateNSView(_ v: ShellDragView, context: Context) {}
}
