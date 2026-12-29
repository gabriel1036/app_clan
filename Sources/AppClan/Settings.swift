import AppClanCore
import AppKit
import ServiceManagement
import SwiftUI

/// Names in the user defaults.
enum Preference {
    static let opensApps = "opensAppsWithGroup"
    static let side = "newGroupListPosition"

    /// Where a new group has its list.
    static var newSide: ListSide { UserDefaults.standard.string(forKey: side).flatMap(ListSide.init) ?? .left }
}

extension ListSide {
    var title: String { self == .left ? String(localized: "Left") : String(localized: "Top") }
}

/// App Clan's settings (⌘,). What belongs to one group is in that group's ⋯ menu instead,
/// and what belongs to one app in the menu of its icon.
final class SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        let w = window ?? make()
        window = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        w.orderFrontRegardless() // should macOS not let App Clan become the active app
    }

    private static func make() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(item(String(localized: "General"), "gearshape", GeneralSettings()))
        tabs.addTabViewItem(item(String(localized: "Shortcuts"), "keyboard", ShortcutSettings()))
        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        w.center()
        return w
    }

    private static func item(_ title: String, _ symbol: String, _ view: some View) -> NSTabViewItem {
        let host = NSHostingController(rootView: view.frame(width: 480).fixedSize())
        host.sizingOptions = .preferredContentSize
        host.title = title
        let item = NSTabViewItem(viewController: host)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}

extension SettingsWindow {
    /// For `--snapshot`.
    static func writePictures(to path: String) {
        let w = make()
        guard let tabs = w.contentViewController as? NSTabViewController else { return }
        for i in tabs.tabViewItems.indices {
            tabs.selectedTabViewItemIndex = i
            w.layoutIfNeeded()
            RunLoop.main.run(until: Date() + 0.5)
            guard let image = w.contentView?.superview?.picture() else { continue }
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-settings\(i + 1).png"))
        }
    }
}

/// macOS keeps this, and the user can change it in System Settings too. So it is read, never stored.
private final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var problem: String?

    var isOn: Bool {
        get { status == .enabled || status == .requiresApproval }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                problem = nil
            } catch { problem = error.localizedDescription }
            refresh()
        }
    }

    func refresh() { status = SMAppService.mainApp.status }
}

struct GeneralSettings: View {
    @StateObject private var login = LoginItem()
    @AppStorage(Preference.opensApps) private var opensApps = false
    @AppStorage(Preference.side) private var side = ListSide.left

    var body: some View {
        Form {
            Section {
                Toggle("Open App Clan at login", isOn: $login.isOn)
                if login.status == .requiresApproval {
                    HStack {
                        Note("Allow App Clan in System Settings → General → Login Items.")
                        Spacer()
                        Button("Open Settings") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let problem = login.problem { Note(verbatim: problem, warning: true) }
            }
            Section {
                Toggle(isOn: $opensApps) {
                    Text("Open all apps together with their group")
                    Text("Also when App Clan starts. They open in the background and stay hidden until you choose them.")
                }
            }
            Section {
                Picker(selection: $side) {
                    ForEach(ListSide.allCases) { Text(verbatim: $0.title).tag($0) }
                } label: {
                    Text("List position in new groups")
                    Text("Left is a column of icons, top a row of tabs. Change it for one group in its ⋯ menu.")
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
    }
}

struct ShortcutSettings: View {
    @ObservedObject private var hotKeys = HotKeys.shared
    @StateObject private var recorder = Recorder()

    var body: some View {
        Form {
            Section { row(.next); row(.previous); row(.search) }
            Section { ForEach(0..<9, id: \.self) { row(.app($0)) } }
            HStack {
                Note("Shortcuts go to the group used last, on the desktop you are looking at.")
                Spacer()
                Button("Restore Defaults") { recorder.stop(); hotKeys.restoreDefaults() }.disabled(hotKeys.keys.changes.isEmpty)
            }
        }
        .formStyle(.grouped)
        .onDisappear { recorder.stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in recorder.stop() }
    }

    private func row(_ action: Shortcuts.Action) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(action.title)
                Spacer()
                let shortcut = hotKeys.keys[action], recording = recorder.action == action
                Button { recording ? recorder.stop() : recorder.start(action) } label: {
                    let label = recording ? Text("Type a shortcut…") : shortcut.map { Text(verbatim: $0.label) } ?? Text("None")
                    label.foregroundStyle(recording || shortcut == nil ? .secondary : .primary).frame(minWidth: 120)
                }
                .accessibilityLabel(Text("Shortcut for \(action.title)"))
                .accessibilityValue(Text(verbatim: shortcut?.label ?? ""))
                Button { recorder.stop(); hotKeys.set(nil, for: action) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Remove shortcut").accessibilityLabel("Remove shortcut")
                    .opacity(shortcut == nil ? 0 : 1).disabled(shortcut == nil)
            }
            if let p = recorder.problem, p.action == action {
                Note(verbatim: p.text, warning: true)
            } else if hotKeys.refused.contains(action) {
                Note("macOS did not accept this shortcut. Another app may be using it.", warning: true)
            }
        }
    }
}

private struct Note: View {
    let text: Text, warning: Bool
    init(_ key: LocalizedStringKey, warning: Bool = false) { (text, self.warning) = (Text(key), warning) }
    init(verbatim: String, warning: Bool = false) { (text, self.warning) = (Text(verbatim: verbatim), warning) }
    var body: some View {
        text.font(.callout).foregroundStyle(warning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
    }
}

private extension Shortcuts.Action {
    var title: String {
        switch self {
        case .next: String(localized: "Next app")
        case .previous: String(localized: "Previous app")
        case .search: String(localized: "Find app or window")
        case .app(let i): String(localized: "App \(i + 1) in the list")
        }
    }
}

/// Takes the next key pressed in the settings window as the shortcut of an action.
private final class Recorder: ObservableObject {
    @Published private(set) var action: Shortcuts.Action?
    /// Why the last key was not taken.
    @Published private(set) var problem: (action: Shortcuts.Action, text: String)?
    private var monitor: Any?

    func start(_ action: Shortcuts.Action) {
        stop()
        self.action = action
        HotKeys.shared.paused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.typed(e)
            return nil
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        HotKeys.shared.paused = false
        if action != nil { action = nil }
        if problem != nil { problem = nil }
    }

    private func typed(_ e: NSEvent) {
        guard let action, !e.isARepeat else { return }
        let new = Shortcut(e)
        if new.modifiers == 0, e.keyCode == 53 { return stop() } // Esc
        guard new.isAllowed else {
            problem = (action, String(localized: "Use ⌃, ⌥ or ⌘ together with another key."))
            return
        }
        if let other = HotKeys.shared.keys.action(for: new), other != action {
            problem = (action, String(localized: "\(new.label) is already used for “\(other.title)”."))
            return
        }
        stop()
        HotKeys.shared.set(new, for: action)
    }
}
