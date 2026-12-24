import AppClanCore
import AppKit
import os
import SwiftUI

/// Dragging this moves the whole group. The shell is moved here rather than by the system, so
/// that its panels and the member window are updated together.
class ShellDragView: NSView {
    let clan: Clan
    private var start: (mouse: NSPoint, window: CGPoint)?

    init(clan: Clan) {
        self.clan = clan
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        start = (NSEvent.mouseLocation, clan.currentFrame.origin)
        clan.focusMember() // like pressing a title bar: the group comes to the front at once
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let now = NSEvent.mouseLocation // y grows up here, down in Accessibility coordinates
        clan.shellDragged(to: CGPoint(x: start.window.x + now.x - start.mouse.x,
                                      y: start.window.y - (now.y - start.mouse.y)))
    }
    override func mouseUp(with event: NSEvent) {
        start = nil
        clan.fixStacking()
    }
}

/// One opaque colour for every part of the shell, close to what most apps use for title bars.
/// Opaque matters: it hides the member window's own shadow and outline along the shared edge.
enum ShellStyle {
    static let color = NSColor.windowBackgroundColor
    static let outerRadius: CGFloat = 16
    /// How far the shell reaches around the member's rounded left corners. At least as large as
    /// the usual window corner, so no notch shows; small enough to stay clear of the traffic lights.
    static let innerRadius: CGFloat = 22
    /// How far the backdrop continues under the member window. Kept short so that the two
    /// windows' shadows meet instead of adding up to a dark spot.
    static let overlap: CGFloat = 10
}

/// Behind the app list and the member window: casts the group's shadow on the left and fills the
/// empty place while no member is shown.
final class BackdropView: ShellDragView {
    private let label = NSTextField(labelWithString: "App bạn chọn sẽ hiện ở đây")
    var occupied = false { didSet { label.isHidden = occupied; needsDisplay = true } }

    override init(clan: Clan) {
        super.init(clan: clan)
        label.font = .systemFont(ofSize: 15)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor, constant: Layout.barWidth / 2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirty: NSRect) {
        ShellStyle.color.setFill()
        var shape = bounds
        if occupied { shape.size.width += ShellStyle.outerRadius } // square where it meets the member
        NSBezierPath(rect: bounds).addClip()
        NSBezierPath(roundedRect: shape, xRadius: ShellStyle.outerRadius, yRadius: ShellStyle.outerRadius).fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        urls.forEach(clan.add)
        return !urls.isEmpty
    }
}

/// Fills the gap outside one of the member window's rounded left corners.
final class CornerView: NSView {
    private let top: Bool
    init(top: Bool) {
        self.top = top
        super.init(frame: NSRect(x: 0, y: 0, width: ShellStyle.innerRadius, height: ShellStyle.innerRadius))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirty: NSRect) {
        let r = bounds.width
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(ovalIn: NSRect(x: 0, y: top ? -r : 0, width: 2 * r, height: 2 * r)))
        path.windingRule = .evenOdd
        NSBezierPath(rect: bounds).addClip()
        ShellStyle.color.setFill()
        path.fill()
    }
}

/// Shown in the member's place for a moment while one member is exchanged for another.
final class CoverView: NSView {
    let icon = NSImageView()
    init() {
        super.init(frame: .zero)
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: centerXAnchor), icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 72), icon.heightAnchor.constraint(equalToConstant: 72),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirty: NSRect) {
        // Square on the left, where it continues the app list.
        var shape = bounds
        shape.origin.x -= ShellStyle.outerRadius
        shape.size.width += ShellStyle.outerRadius
        ShellStyle.color.setFill()
        NSBezierPath(roundedRect: shape, xRadius: ShellStyle.outerRadius, yRadius: ShellStyle.outerRadius).fill()
    }
}

final class BarHost: NSHostingView<BarView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Takes clicks without becoming the active app, so the member app keeps the focus. The backdrop is
/// the exception, see `activating`.
private final class ShellPanel: NSPanel {
    enum Role {
        /// Part of the frame around a member window, which represents the group to macOS.
        case frame
        /// The group's own window while its place is empty, and what lies on top of it.
        case window, onWindow
    }
    var role = Role.frame { didSet { if role != oldValue { updateBehavior() } } }
    /// Keeps macOS from going to this window's desktop, see `Shell.stayBehind`.
    var staysBehind = false { didSet { if staysBehind != oldValue { updateBehavior() } } }
    var becameKey: (() -> Void)?

    override var canBecomeKey: Bool { role == .window }
    override var canBecomeMain: Bool { role == .window }
    override func becomeKey() { super.becomeKey(); becameKey?() }

    private func updateBehavior() { collectionBehavior = Self.behavior(staysBehind ? .frame : role) }

    private static func behavior(_ role: Role) -> NSWindow.CollectionBehavior {
        switch role {
        // Stage Manager: stay with whichever app is on stage instead of becoming a stage of our own.
        // Mission Control: stay out of it. It would spread our panels apart as separate windows;
        // the member window represents the group there.
        case .frame: [.canJoinAllApplications, .fullScreenNone, .transient, .ignoresCycle]
        case .window: [.managed, .fullScreenNone, .participatesInCycle]
        case .onWindow: [.managed, .fullScreenNone, .ignoresCycle]
        }
    }

    /// `activating`: an ordinary window to macOS. When the user goes to another desktop, macOS
    /// activates the app of the frontmost window there but passes over non-activating panels; the
    /// app it picks instead then comes up over an empty group. Has to be decided here: taking
    /// `.nonactivatingPanel` away later does not reach the window server.
    init(content: NSView, shadow: Bool = false, clickThrough: Bool = false, activating: Bool = false) {
        super.init(contentRect: content.frame, styleMask: activating ? .borderless : [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = false
        level = .normal
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = shadow
        if clickThrough { ignoresMouseEvents = true }
        animationBehavior = .none
        collectionBehavior = Self.behavior(role)
        contentView = content
    }
}

/// From front to back: corner fillers and app list, member window, backdrop.
///
/// The list is above the member window so that the member's shadow and outline do not fall on it;
/// that shadow is what makes two adjacent windows look like two windows.
final class Shell {
    let barView: BarHost
    let backdropView: BackdropView
    let corners = [CornerView(top: true), CornerView(top: false)]
    private let bar: ShellPanel
    private let backdrop: ShellPanel
    private let cornerPanels: [ShellPanel]
    private let coverView = CoverView()
    private let coverPanel: ShellPanel
    private var coverID = 0
    /// Window frame the shell is laid out around right now, and the running animation towards it.
    private var shown = CGRect.zero
    private var glide: Timer?
    /// The member window the panels are stacked around.
    private var memberNumber: CGWindowID?
    private(set) var strip: MissionStrip?
    private var raised = false
    /// No member is shown, so the shell itself is the group's window.
    private var alone = false
    /// The desktop the empty group was last seen on.
    private var desktop: Int?
    private var spaceToken: NSObjectProtocol?
    private var stayID = 0

    /// Time for the cover to become opaque.
    static var coverDelay: TimeInterval { calm ? 0 : 0.1 }
    private static let glideTime: TimeInterval = 0.2
    private static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(clan: Clan, groups: Groups) {
        barView = BarHost(rootView: BarView(clan: clan, groups: groups))
        barView.sizingOptions = [] // the size comes from the member window, not from the content
        backdropView = BackdropView(clan: clan)
        bar = ShellPanel(content: barView)
        backdrop = ShellPanel(content: backdropView, shadow: true, activating: true)
        cornerPanels = corners.map { ShellPanel(content: $0, clickThrough: true) }
        coverPanel = ShellPanel(content: coverView, clickThrough: true)
        coverPanel.level = .floating // the incoming member must appear beneath it
        coverPanel.alphaValue = 0
        // Children move and change order together with the list.
        cornerPanels.forEach { bar.addChildWindow($0, ordered: .above) }
        backdrop.title = "App Clan"
        backdrop.becameKey = { [weak self, weak clan] in clan?.used?(); self?.noteDesktop() }
        spaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.arrived() }
        strip = MissionStrip(clan: clan, bar: bar) { [weak self] in
            guard let self, let number = self.memberNumber else { return nil }
            return (number, self.shown)
        }
    }

    func place(around window: CGRect, occupied: Bool, animated: Bool = false) {
        glide?.invalidate()
        glide = nil
        let from = shown
        guard animated, !Self.calm, from != window, !from.isEmpty else { return lay(around: window, occupied: occupied) }
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] t in
            let x = min(1, (CACurrentMediaTime() - start) / Self.glideTime)
            self?.lay(around: x < 1 ? Layout.mix(from, window, 1 - pow(1 - x, 3)) : window, occupied: occupied)
            if x >= 1 { t.invalidate() }
        }
        glide = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func close() {
        glide?.invalidate()
        glide = nil
        coverID += 1
        spaceToken.map(NSWorkspace.shared.notificationCenter.removeObserver)
        spaceToken = nil
        strip?.close()
        backdrop.removeChildWindow(bar)
        cornerPanels.forEach { bar.removeChildWindow($0) }
        ([bar, backdrop, coverPanel] + cornerPanels).forEach { $0.orderOut(nil) }
    }

    /// Fades in over the member's place; nil fades out.
    func cover(_ member: Member?) {
        guard !Self.calm else { return }
        coverID += 1
        let id = coverID
        if let member {
            coverView.icon.image = NSWorkspace.shared.icon(forFile: member.path)
            coverPanel.orderFrontRegardless()
            // Never stay in the way of an app that is slow or shows something unexpected.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                if let self, id == self.coverID { self.cover(nil) }
            }
        } else if !coverPanel.isVisible { return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = member == nil ? 0.18 : Self.coverDelay
            coverPanel.animator().alphaValue = member == nil ? 0 : 1
        }, completionHandler: { [weak self] in
            // Taken off screen, so that next time it appears on the desktop then in use.
            if let self, member == nil, id == self.coverID { self.coverPanel.orderOut(nil) }
        })
    }

    /// Without a member window nothing would stand for the group in Mission Control, Stage Manager
    /// and the window cycle, so the shell becomes an ordinary window: the backdrop, with the list
    /// attached to it so that macOS treats both as one.
    private func setAlone(_ on: Bool) {
        guard on != alone else { return }
        alone = on
        backdrop.role = on ? .window : .frame
        for p in [bar] + cornerPanels { p.role = on ? .onWindow : .frame }
        if on {
            memberNumber = nil
            raise(false, around: nil)
            joinIfAlone()
            desktop = nil // the group may have been elsewhere since it was last empty
            noteDesktop()
        } else {
            backdrop.removeChildWindow(bar)
        }
    }

    /// Attaching puts a window on screen, so this waits until the backdrop is there.
    private func joinIfAlone() {
        if alone, backdrop.isVisible, bar.parent == nil { backdrop.addChildWindow(bar, ordered: .above) }
    }

    /// The user turned to the empty group: App Clan becomes the active app, like any app whose
    /// window is clicked. With a member shown, the member is the active one instead.
    func focus() {
        guard alone else { return }
        NSApp.activate()
        backdrop.makeKeyAndOrderFront(nil)
    }

    /// App Clan is about to become the active app because of something on the desktop in use. AppKit
    /// then brings the app's ordinary windows to the front, and for an empty group on another desktop
    /// macOS would go there. It leaves transient windows alone, so the group is one until that is over.
    func stayBehind() {
        guard alone, let home = Desktop.of(backdrop.windowNumber) else { return }
        let showing = Desktop.showing
        guard !showing.isEmpty, !showing.contains(home) else { return }
        setStaysBehind(true)
        let id = stayID
        // AppKit does it within about 0.2 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            if let self, id == self.stayID { self.setStaysBehind(false) }
        }
    }

    private func setStaysBehind(_ on: Bool) {
        stayID += 1
        for p in [backdrop, bar] + cornerPanels { p.staysBehind = on }
    }

    /// Puts the panels on the member window's desktop. When App Clan is the active app on the desktop
    /// the user goes to (an empty group is there), macOS takes the transient panels of all other
    /// groups along. Hiding and showing them on the way back would be seen as a flicker.
    private func gather() {
        guard let memberNumber, let home = Desktop.of(Int(memberNumber)) else { return }
        let astray = ([backdrop, bar] + cornerPanels).filter { p in
            p.isVisible && Desktop.of(p.windowNumber).map { $0 != home } ?? false
        }
        if !astray.isEmpty { Desktop.bring(astray, to: home) }
    }

    /// Read a little later: a window that was just shown is not on a desktop yet.
    private func noteDesktop() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.alone, self.backdrop.isOnActiveSpace else { return }
            self.desktop = Desktop.of(self.backdrop.windowNumber)
        }
    }

    /// Another desktop is showing. macOS activates the app last used there, which then comes to the
    /// front. An empty group the user has just moved there (in Mission Control) was never used on
    /// that desktop and would vanish under that app, so the first time it is brought up here.
    private func arrived() {
        setStaysBehind(false)
        guard alone else { return gather() }
        guard backdrop.isOnActiveSpace, let now = Desktop.of(backdrop.windowNumber) else { return }
        defer { desktop = now }
        guard let before = desktop, before != now else { return }
        let start = Date()
        focus()
        // macOS may refuse the activation, and the other app comes up only after this.
        for delay in [0, 0.08, 0.2, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.alone, self.backdrop.isOnActiveSpace, !NSApp.isActive,
                      // The user has clicked meanwhile: what they clicked stays in front.
                      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) > Date().timeIntervalSince(start)
                else { return }
                self.backdrop.orderFrontRegardless()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            Logger(subsystem: "dev.appclan.mac", category: "shell")
                .notice("empty group moved from desktop \(before) to \(now), brought up, active: \(NSApp.isActive)")
        }
    }

    private func lay(around window: CGRect, occupied: Bool) {
        setAlone(!occupied)
        shown = window
        let h = Clan.primaryHeight, list = Layout.bar(beside: window), r = ShellStyle.innerRadius
        var back = list.union(window)
        // The member casts its own shadow on the right; ours is only needed on the left.
        if occupied { back.size.width = list.width + ShellStyle.overlap }
        func set(_ p: ShellPanel, _ f: CGRect) { p.setFrame(Layout.flip(f, primaryHeight: h), display: true) }
        backdropView.occupied = occupied
        set(backdrop, back)
        set(bar, list)
        set(coverPanel, window)
        set(cornerPanels[0], CGRect(x: window.minX, y: window.minY, width: r, height: r))
        set(cornerPanels[1], CGRect(x: window.minX, y: window.maxY - r, width: r, height: r))
    }

    /// Whether the list is in front of the member window and the backdrop behind it.
    /// `order` lists window numbers from front to back.
    func isStacked(around window: CGWindowID, order: [CGWindowID]) -> Bool {
        guard let member = order.firstIndex(of: window),
              let list = order.firstIndex(of: CGWindowID(bar.windowNumber)),
              let back = order.firstIndex(of: CGWindowID(backdrop.windowNumber)) else { return true }
        return list < member && member < back
    }

    /// While the member is in use the list and corners stay on a higher level. macOS brings a clicked
    /// window to the front of its level; on the same level the member would come up over the list
    /// and drop its shadow on it until we notice. The backdrop stays behind the member.
    func raise(_ on: Bool, around window: CGWindowID?) {
        guard on != raised else { return }
        // On a desktop that is not showing the list covers nothing. Lowered there, it would have to
        // be raised again when the user comes back, with the member's shadow on it until then.
        if !on, let memberNumber, let home = Desktop.of(Int(memberNumber)) {
            let showing = Desktop.showing
            if !showing.isEmpty, !showing.contains(home) { return gather() }
        }
        raised = on
        for p in [bar] + cornerPanels { p.level = on ? .floating : .normal }
        // Back on the normal level the list would lie over the app the user went to.
        if !on, let window { stack(around: window) }
    }

    func stack(around window: CGWindowID?) {
        memberNumber = window
        gather()
        // Windows stay on their desktop when reordered; showing them anew puts them on the current one.
        if !isShown { ([bar, backdrop] + cornerPanels).forEach { $0.orderOut(nil) } }
        if let window {
            backdrop.order(.below, relativeTo: Int(window))
            if raised { bar.orderFrontRegardless() } else { bar.order(.above, relativeTo: Int(window)) }
        } else {
            backdrop.orderFrontRegardless()
            bar.orderFrontRegardless()
            noteDesktop()
        }
        // A child that was ordered out leaves its parent.
        for p in cornerPanels where p.parent == nil { bar.addChildWindow(p, ordered: .above) }
        joinIfAlone()
    }

    /// On a desktop that is showing now, on whichever display.
    var isShown: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowNumber as String] as? Int == bar.windowNumber }
    }
}
