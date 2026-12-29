import AppClanCore
import AppKit
import SwiftUI

/// Experiment: while Mission Control is open, shows the group's icons beside the member window's
/// thumbnail, because the hidden members and the app list are not there.
///
/// macOS does not announce Mission Control. It is recognised by what it does to our windows: the
/// app list (a transient panel) goes off screen while the member window stays, scaled down.
/// Only window positions are read, which needs no permission.
final class MissionStrip {
    private let panel: NSPanel
    private let host: NSHostingView<StripView>
    private let clan: Clan
    private let bar: NSWindow
    private var timer: Timer?
    /// Picked in the strip; shown once Mission Control has closed.
    private var chosen: String?
    var isShown: Bool { panel.isVisible }

    /// `member`: the member window's number and its real frame.
    init(clan: Clan, bar: NSWindow, member: @escaping () -> (CGWindowID, CGRect)?) {
        (self.clan, self.bar, self.member) = (clan, bar, member)
        host = NSHostingView(rootView: StripView(members: [], activeID: nil, accent: .accentColor, icon: 0, pick: { _ in }))
        host.sizingOptions = []
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver // above Mission Control
        panel.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.animationBehavior = .none
        panel.contentView = host
        schedule(0.2)
    }
    private let member: () -> (CGWindowID, CGRect)?

    func close() { timer?.invalidate(); timer = nil; panel.orderOut(nil) }

    private func schedule(_ interval: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = interval / 4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func check() {
        guard let (number, frame) = member(), let thumb = Self.look(number), thumb.onScreen,
              Layout.isScaledDown(thumb.frame, from: frame),
              Self.look(CGWindowID(bar.windowNumber))?.onScreen != true else { return hide() }
        if !isShown {
            guard !clan.state.members.isEmpty else { return }
            schedule(0.05) // follow the thumbnail, and leave together with Mission Control
        }
        let screen = Clan.screen(containing: thumb.frame)
        let count = clan.state.members.count
        let place = Layout.strip(beside: thumb.frame, count: count, in: screen)
        let view = StripView(members: clan.state.members, activeID: clan.activeID, accent: clan.state.accent(of: clan.activeID), icon: place.icon) { [weak self] in self?.pick($0) }
        if view != host.rootView { host.rootView = view }
        let f = Layout.flip(place.frame, primaryHeight: Clan.primaryHeight)
        if panel.frame != f { panel.setFrame(f, display: true) }
        if !isShown { panel.orderFrontRegardless() }
    }

    private func hide() {
        guard isShown else { return }
        panel.orderOut(nil)
        schedule(0.2)
        if let id = chosen { chosen = nil; clan.select(id, covered: false) }
    }

    /// Windows cannot be put in place while Mission Control shows them, so it is closed first.
    func pick(_ id: String) {
        guard isShown, chosen == nil else { return }
        chosen = id
        // Opening Mission Control while it is open closes it.
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.chosen = nil } // it did not close
    }

    private static func look(_ number: CGWindowID) -> (frame: CGRect, onScreen: Bool)? {
        var id = UnsafeRawPointer(bitPattern: UInt(number))
        guard let ids = CFArrayCreate(nil, &id, 1, nil),
              let w = (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first,
              let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return nil }
        return (b, w[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
}

private struct StripView: View, Equatable {
    let members: [Member]
    let activeID: String?
    let accent: Color
    let icon: CGFloat
    let pick: (String) -> Void
    static func == (a: Self, b: Self) -> Bool { a.members == b.members && a.activeID == b.activeID && a.accent == b.accent && a.icon == b.icon }

    var body: some View {
        VStack(spacing: Layout.stripGap) {
            ForEach(members) { m in
                Button { pick(m.id) } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: m.path)).resizable().frame(width: icon, height: icon)
                        .background { if m.id == activeID { RoundedRectangle(cornerRadius: 6).fill(accent.opacity(0.6)).padding(-2) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.customName ?? m.numberedName)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: ShellStyle.color), in: RoundedRectangle(cornerRadius: 10))
    }
}
