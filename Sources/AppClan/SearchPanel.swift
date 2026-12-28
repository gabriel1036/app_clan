import AppClanCore
import AppKit
import SwiftUI

/// Something the search can go to, or add to a group.
struct SearchItem: Identifiable {
    let id: String
    let path: String
    let title: String, detail: String
    /// Everything it is called, and what else it is found by.
    let names: [String], more: [String]
    var adds = false, running = true
    let choose: () -> Void
}

extension Groups {
    /// First what is in a group, then what could be added to one.
    func searchItems() -> [SearchItem] {
        var items: [SearchItem] = [], free: [SearchItem] = []
        let current = current
        // The group in use first.
        for g in all.filter({ $0 === current }) + all.filter({ $0 !== current }) {
            let clan = g.clan, group = clan.state.title
            for m in clan.state.members {
                let window = clan.windowTitles[m.id] ?? m.title ?? "", short = WindowTitle.short(window, app: m.name)
                let title = m.customName ?? (short.isEmpty ? m.name : short)
                items.append(SearchItem(id: "\(clan.store.url.lastPathComponent)/\(m.id)", path: m.path, title: title,
                                        detail: (title == m.name ? [group] : [m.name, group]).joined(separator: " – "),
                                        names: [title, m.name], more: [window, group], running: clan.app(m.id) != nil) { [weak self, weak g] in
                    if let self, let g { self.show(g, member: m.id) }
                })
            }
            guard g.isOpen else { continue }
            for w in clan.freeWindows {
                guard let path = clan.state.members(of: w.bundleID).first?.path else { continue }
                free.append(SearchItem(id: "window/\(w.id)", path: path, title: WindowTitle.short(w.label, app: w.app),
                                       detail: [w.app, String(localized: "Add to “\(group)”")].joined(separator: " – "),
                                       names: [w.label, w.app], more: [], adds: true) { [weak clan] in clan?.add(window: w) })
            }
        }
        guard let clan = current?.clan else { return items + free }
        let taken = Set(all.flatMap { $0.clan.state.members.map(\.bundleID) })
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, let url = app.bundleURL,
                  id != Bundle.main.bundleIdentifier, !taken.contains(id) else { continue }
            let name = app.localizedName ?? id
            free.append(SearchItem(id: "app/\(id)", path: url.path, title: name, detail: String(localized: "Add to “\(clan.state.title)”"),
                                   names: [name], more: [], adds: true) { [weak clan] in clan?.add(url: url) })
        }
        return items + free
    }
}

private final class SearchModel: ObservableObject {
    static let rows = 8, row: CGFloat = 46, field: CGFloat = 54, width: CGFloat = 560

    @Published var query = "" { didSet { if query != oldValue { chosen = nil; update() } } }
    @Published private(set) var items: [SearchItem] = []
    /// nil: the first one.
    @Published var chosen: String?
    private var all: [SearchItem] = []
    var resized: (() -> Void)?

    var chosenItem: SearchItem? { items.first { $0.id == chosen } ?? items.first }
    var height: CGFloat { Self.field + (items.isEmpty ? (query.isEmpty ? 0 : Self.row) : CGFloat(min(items.count, Self.rows)) * Self.row + 12) }

    func fill(_ all: [SearchItem]) { self.all = all; update() }

    private func update() {
        let query = query
        items = Search.rank(all) { Search.score(query, names: $0.names, more: $0.more) }
        resized?()
    }

    func move(by n: Int) {
        guard let now = items.firstIndex(where: { $0.id == chosenItem?.id }) else { return }
        chosen = items[(now + n + items.count) % items.count].id
    }
}

/// A field in the middle of the screen that finds apps and windows in every group. Takes the keyboard
/// without making App Clan the active app, so that leaving it changes nothing.
final class SearchPanel: NSPanel {
    private static var shown: SearchPanel?
    private let model = SearchModel()
    private var top = NSPoint.zero

    static func toggle(_ groups: Groups) { if let shown { shown.close() } else { show(groups) } }

    static func show(_ groups: Groups) {
        guard shown == nil else { return }
        let p = SearchPanel()
        shown = p
        p.model.fill(groups.searchItems())
        let mouse = NSEvent.mouseLocation, screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens[0]).visibleFrame
        p.top = NSPoint(x: (screen.midX - SearchModel.width / 2).rounded(), y: (screen.maxY - screen.height * 0.2).rounded())
        p.fit()
        p.makeKeyAndOrderFront(nil)
        // What is open may have changed since the windows were last read.
        groups.all.filter(\.isOpen).forEach { $0.clan.refreshWindows() }
        for delay in [0.3, 1] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak p, weak groups] in
                if let p, let groups, shown === p { p.model.fill(groups.searchItems()) }
            }
        }
    }

    private init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .modalPanel // above a raised app list
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        let host = NSHostingView(rootView: SearchView(model: model, choose: { [weak self] in self?.choose($0) }, cancel: { [weak self] in self?.close() }))
        host.sizingOptions = []
        contentView = host
        model.resized = { [weak self] in self?.fit() }
    }

    override var canBecomeKey: Bool { true }

    /// Clicked elsewhere, or went to another app.
    override func resignKey() { super.resignKey(); close() }

    override func close() {
        if Self.shown === self { Self.shown = nil }
        super.close()
    }

    /// ⌘W is for this panel now, not for the group.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .option, .control]) == .command, e.charactersIgnoringModifiers == "w" { close(); return true }
        return super.performKeyEquivalent(with: e)
    }

    private func fit() {
        setFrame(NSRect(x: top.x, y: top.y - model.height, width: SearchModel.width, height: model.height), display: true)
        invalidateShadow()
    }

    private func choose(_ item: SearchItem?) {
        guard let item else { return NSSound.beep() }
        close()
        RunLoop.main.perform(item.choose) // once the panel has given the keyboard back
    }
}

extension SearchPanel {
    /// For `--snapshot`.
    static func writePictures(_ groups: Groups, to path: String) {
        for query in ["", "ma", "zzz"] {
            let p = SearchPanel()
            p.model.fill(groups.searchItems().filter { !$0.adds })
            p.model.query = query
            p.fit()
            p.orderFrontRegardless()
            RunLoop.main.run(until: Date() + 0.3)
            if let image = p.contentView?.picture() {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: "\(path)-search\(query.isEmpty ? "" : "-" + query).png"))
            }
            p.orderOut(nil)
        }
    }
}

private struct SearchView: View {
    @ObservedObject var model: SearchModel
    let choose: (SearchItem?) -> Void, cancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium)).foregroundStyle(.secondary)
                SearchField(text: $model.query, move: model.move, choose: { choose(model.chosenItem) }, cancel: cancel)
            }
            .padding(.horizontal, 18).frame(height: SearchModel.field)
            if !model.items.isEmpty {
                Divider()
                ScrollViewReader { list in
                    ScrollView {
                        LazyVStack(spacing: 0) { ForEach(model.items) { row($0) } }.padding(6)
                    }
                    .onChange(of: model.chosenItem?.id) { _, id in if let id { list.scrollTo(id) } }
                }
            } else if !model.query.isEmpty {
                Text("No app or window found").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: ShellStyle.color))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.12)) }
    }

    private func row(_ item: SearchItem) -> some View {
        let chosen = item.id == model.chosenItem?.id
        return Button { choose(item) } label: {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 28, height: 28).opacity(item.running ? 1 : 0.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(verbatim: item.detail).font(.system(size: 11)).lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if item.adds { Image(systemName: "plus.circle").foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 10).frame(height: SearchModel.row)
            .background(chosen ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// AppKit's field, as it leaves the arrow keys and Return to a Vietnamese or Japanese input method
/// while that is composing.
private struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let move: (Int) -> Void, choose: () -> Void, cancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let f = Field()
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 20)
        f.placeholderString = String(localized: "Find an app or window")
        f.cell?.isScrollable = true
        f.delegate = context.coordinator
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.field = self
        if f.stringValue != text { f.stringValue = text }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private final class Field: NSTextField {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.initialFirstResponder = self }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: SearchField
        init(_ field: SearchField) { self.field = field }
        func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { field.text = f.stringValue } }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)): field.move(1)
            case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): field.move(-1)
            case #selector(NSResponder.insertNewline(_:)): field.choose()
            case #selector(NSResponder.cancelOperation(_:)): field.cancel()
            default: return false
            }
            return true
        }
    }
}
