import AppClanCore
import AppKit
import Combine
import os
import SwiftUI

/// Pressing this brings the group to the front, like a title bar. Dragging it moves the group, see
/// `ShellPanel.sendEvent`.
class ShellDragView: NSView {
    let clan: Clan

    init(clan: Clan) {
        self.clan = clan
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { clan.focusMember() }
    override func mouseUp(with event: NSEvent) { clan.fixStacking() }
}

extension NSView {
    /// The view as it looks now, sharp on every display.
    func picture() -> CGImage? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }
}

/// One opaque colour for every part of the shell, close to what most apps use for title bars.
/// Opaque matters: it hides the member window's own shadow and outline along the shared edge.
enum ShellStyle {
    static let color = NSColor.windowBackgroundColor
    static let outerRadius: CGFloat = 16
    /// How far the shell reaches around the member's rounded corners beside the list. At least as large as
    /// the usual window corner, so no notch shows; small enough to stay clear of the traffic lights.
    static let innerRadius: CGFloat = 22
    /// How far the backdrop continues under the member window. Kept short so that the two
    /// windows' shadows meet instead of adding up to a dark spot.
    static let overlap: CGFloat = 10
}

/// Behind the app list and the member window: casts the group's shadow on the list's side and fills
/// the empty place while no member is shown.
final class BackdropView: ShellDragView {
    private let label = NSTextField(labelWithString: String(localized: "The app you choose appears here"))
    var occupied = false { didSet { label.isHidden = occupied; needsDisplay = true } }
    var side = ListSide.left { didSet { center(); needsDisplay = true } }
    /// What the shorter one of two members leaves empty, and the group whose outline goes on along it.
    struct Rest: Equatable { let place: NSRect, group: NSRect }
    var rest: Rest? {
        didSet {
            guard rest != oldValue else { return }
            needsDisplay = true
            window?.displayIfNeeded()
            window?.invalidateShadow() // has this shape as well
        }
    }
    private lazy var middle = (x: label.centerXAnchor.constraint(equalTo: centerXAnchor), y: label.centerYAnchor.constraint(equalTo: centerYAnchor))
    /// What stands in the empty place.
    var hint: (image: Any?, frame: NSRect) { (label.picture(), label.frame) }

    override init(clan: Clan) {
        super.init(clan: clan)
        label.font = .systemFont(ofSize: 15)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([middle.x, middle.y])
        center()
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// In the middle of the empty place, not of the whole group.
    private func center() {
        middle.x.constant = side == .left ? side.thickness / 2 : 0
        middle.y.constant = side == .top ? side.thickness / 2 : 0
    }

    override func draw(_ dirty: NSRect) {
        let r = ShellStyle.outerRadius
        ShellStyle.color.setFill()
        func fill(_ outline: NSRect, in part: NSRect) {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: part).addClip()
            NSBezierPath(roundedRect: outline, xRadius: r, yRadius: r).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        guard occupied else { return fill(bounds, in: bounds) }
        // Along the list, and square where it meets the member.
        var part = bounds, outline: NSRect
        let deep = side.thickness + ShellStyle.overlap
        switch side {
        case .left:
            part.size.width = deep
            outline = part
            outline.size.width += r
        case .top:
            part.origin.y = bounds.maxY - deep
            part.size.height = deep
            outline = part
            outline.origin.y -= r
            outline.size.height += r
        }
        fill(outline, in: part)
        if let rest { fill(rest.group, in: rest.place) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        urls.forEach(clan.add)
        return !urls.isEmpty
    }
}

/// Fills the gap outside one of the member window's rounded corners beside the list.
final class CornerView: NSView {
    enum Corner { case topLeft, bottomLeft, topRight }
    var corner: Corner { didSet { needsDisplay = true } }
    init(_ corner: Corner) {
        self.corner = corner
        super.init(frame: NSRect(x: 0, y: 0, width: ShellStyle.innerRadius, height: ShellStyle.innerRadius))
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirty: NSRect) {
        let r = bounds.width
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(ovalIn: NSRect(x: corner == .topRight ? -r : 0, y: corner == .bottomLeft ? 0 : -r, width: 2 * r, height: 2 * r)))
        path.windingRule = .evenOdd
        NSBezierPath(rect: bounds).addClip()
        ShellStyle.color.setFill()
        path.fill()
    }
}

/// Shown in the member's place for a moment while one member is exchanged for another.
final class CoverView: NSView {
    let icon = NSImageView()
    var side = ListSide.left { didSet { needsDisplay = true } }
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
        // Square where it continues the app list.
        var shape = bounds
        switch side {
        case .left: shape.origin.x -= ShellStyle.outerRadius; shape.size.width += ShellStyle.outerRadius
        case .top: shape.size.height += ShellStyle.outerRadius
        }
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
    /// Set for the app list and the backdrop. Called with the press once the mouse moves on; true when
    /// the group is dragged from there. Not asked for a press on an icon that `reorder` can move. A
    /// press that stays in place is still a click.
    var startDrag: ((NSEvent) -> Bool)?
    /// Set for the app list: dragging an icon moves it within the list instead.
    var reorder: Reorder?
    private var hold: Timer?
    private var lifted = false
    /// Called ahead of every press there, before an icon shows it.
    var willPress: (() -> Void)?
    /// Called when macOS has moved the panel, also for a move of our own.
    var wasMoved: (() -> Void)?
    /// When App Clan last placed a panel.
    private static var placed = 0.0
    private var pressed: (event: NSEvent, at: NSPoint)?
    /// The press has become a drag; the rest of it is not for the icons.
    private var dragged = false

    /// The last press of the mouse, until its release has come through here.
    private var unreleased: NSEvent?
    private var menuToken: NSObjectProtocol?

    override func setFrame(_ r: NSRect, display: Bool) { Self.placed = CACurrentMediaTime(); super.setFrame(r, display: display) }
    override func setFrameOrigin(_ p: NSPoint) { Self.placed = CACurrentMediaTime(); super.setFrameOrigin(p) }

    override func sendEvent(_ e: NSEvent) {
        // Word of a move comes about 0.1 s after it. Between two displays AppKit may count the panel to
        // the one macOS does not show it on; it would then put it somewhere else, see `Layout.agreed`.
        // Nobody but us moves the panels, except those of an empty group in Mission Control.
        if e.type == .appKitDefined, e.subtype == .windowMoved, role == .frame || CACurrentMediaTime() < Self.placed + 0.5 {
            wasMoved?()
            return
        }
        if startDrag != nil {
            switch e.type {
            case .leftMouseDown:
                (pressed, dragged) = ((e, NSEvent.mouseLocation), false)
                willPress?()
                startHold(e)
            case .leftMouseUp:
                pressed = nil
                hold?.invalidate()
                // Not moved: still a click.
                if lifted { lifted = false; reorder?.drop(cancelled: !dragged) }
                if dragged { (dragged, unreleased) = (false, nil); return }
            case .leftMouseDragged:
                if lifted {
                    if !dragged {
                        guard let from = pressed?.event.locationInWindow,
                              hypot(e.locationInWindow.x - from.x, e.locationInWindow.y - from.y) > 4 else { return }
                        (pressed, dragged) = (nil, true)
                        releaseOutside(after: e)
                    }
                    reorder?.drag(to: inList(e))
                    return
                }
                if dragged { return }
                guard let press = pressed else { break }
                let now = NSEvent.mouseLocation
                guard hypot(now.x - press.at.x, now.y - press.at.y) > 4 else { return }
                pressed = nil
                hold?.invalidate()
                // Moved before the icon lifted by itself: the icon goes along all the same.
                if let reorder, reorder.lift(at: inList(press.event)) {
                    (lifted, dragged) = (true, true)
                    releaseOutside(after: e)
                    reorder.drag(to: inList(e))
                    return
                }
                guard startDrag?(press.event) == true else { break }
                // For the icon the press ends here, away from it, so it does not count as a click.
                dragged = true
                releaseOutside(after: e)
                return
            default: break
            }
        }
        if e.type == .leftMouseDown { unreleased = e } else if e.type == .leftMouseUp { unreleased = nil }
        super.sendEvent(e)
    }

    private func startHold(_ e: NSEvent) {
        hold?.invalidate()
        if lifted { lifted = false; reorder?.drop(cancelled: true) } // its release never came
        guard let reorder, !e.modifierFlags.contains(.control) else { return } // ⌃ click opens the menu
        let p = inList(e)
        let t = Timer(timeInterval: Reorder.holdTime, repeats: false) { [weak self] _ in
            guard let self, self.pressed != nil else { return }
            self.lifted = reorder.lift(at: p)
        }
        hold = t
        RunLoop.main.add(t, forMode: .common)
    }

    private func inList(_ e: NSEvent) -> CGPoint { CGPoint(x: e.locationInWindow.x, y: frame.height - e.locationInWindow.y) }

    /// The + and ⋯ menus take the release of the mouse for themselves. SwiftUI would go on waiting
    /// for it and open no context menu on any icon from then on, so it is told afterwards.
    private func menuClosed() {
        // Still held: the release is yet to come.
        guard let e = unreleased, NSEvent.pressedMouseButtons & 1 == 0 else { return }
        (unreleased, pressed) = (nil, nil)
        releaseOutside(after: e)
    }

    /// Ends a press for the view it began in, away from it, so that it does not count as a click.
    private func releaseOutside(after e: NSEvent) {
        if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -9999, y: -9999), modifierFlags: [],
                                       timestamp: e.timestamp, windowNumber: windowNumber, context: nil,
                                       eventNumber: e.eventNumber, clickCount: 1, pressure: 0) { super.sendEvent(up) }
    }

    override var canBecomeKey: Bool { role == .window }
    override var canBecomeMain: Bool { role == .window }
    override func becomeKey() { super.becomeKey(); becameKey?() }

    /// Goes wherever the member window goes, also above the menu bar's edge.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }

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
        worksWhenModal = true // a dialog must not hold up the list
        isOpaque = false
        backgroundColor = .clear
        hasShadow = shadow
        if clickThrough { ignoresMouseEvents = true }
        animationBehavior = .none
        collectionBehavior = Self.behavior(role)
        contentView = content
        menuToken = NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { [weak self] _ in
            RunLoop.main.soon { self?.menuClosed() } // once the menu is done
        }
    }
    deinit { menuToken.map(NotificationCenter.default.removeObserver) }
}

/// From front to back: corner fillers and app list, member window, backdrop. Two members have the divider
/// between them, which is in front of both like the list.
///
/// The list is above the member window so that the member's shadow and outline do not fall on it;
/// that shadow is what makes two adjacent windows look like two windows.
final class Shell {
    let barView: BarHost
    let backdropView: BackdropView
    let corners = [CornerView(.topLeft), CornerView(.bottomLeft)]
    private let clan: Clan
    private let reorder: Reorder
    private let bar: ShellPanel
    private let backdrop: ShellPanel
    private let cornerPanels: [ShellPanel]
    let dividerView: DividerView
    /// At the ends of the divider, and where the shorter one of the two windows leaves something empty.
    let jointViews = [JointView(), JointView()]
    private let divider: ShellPanel
    private let joints: [ShellPanel]
    /// On screen only while two members are shown.
    private var dividerPanels: [ShellPanel] { [divider] + joints }
    private let lineView = LineView()
    private let line: ShellPanel
    /// The two windows the divider is between.
    private var split: (first: CGRect, second: CGRect)?
    /// Another member is coming up over the two, see `sinkDivider`.
    private var sunk = false
    private let coverView = CoverView()
    private let coverPanel: ShellPanel
    private var coverID = 0
    /// Window frame the shell is laid out around right now, and the running animation towards it.
    private var shown = CGRect.zero
    /// Where the list is right now. Changes together with `shown`, a little after the group's own setting.
    private(set) var side = ListSide.left
    private var glide: Timer?
    private var heading: CGRect?
    /// The member window the panels are stacked around, the one in front if there are two.
    private var memberNumber: CGWindowID?
    private(set) var strip: MissionStrip?
    private var raised = false
    /// No member is shown, so the shell itself is the group's window.
    private var alone = false
    /// The desktop the empty group was last seen on.
    private var desktop: Int?
    private var spaceToken: NSObjectProtocol?
    private var title: AnyCancellable?
    private var stayID = 0
    /// Holds while the user drags the group by the list and until the member window is back in its place.
    private var dragging = false
    private var release: Timer?
    /// What the user sees of the group meanwhile.
    private var dragFrame: DragFrame?
    private var listPicture: CGImage?
    /// The panels are out of sight, until `reveal` finds them in place.
    private var veiled = false
    private var unveiling: Timer?
    /// The panels have been put in order around the member since they were last out of sight.
    private var stacked = false
    private var check: DispatchWorkItem?
    /// When the panels were last brought back to where they belong.
    private var repaired = Date.distantPast

    /// How long a switch may take before the cover is shown: seen every time, it is a flash itself.
    static let coverAfter: TimeInterval = 0.15
    /// Time for the cover to become opaque.
    static var coverDelay: TimeInterval { calm ? 0 : 0.1 }
    /// So short that a window eased away from between two displays is past the place where its app
    /// would interfere by the time that app is told of the first step, see `Layout.agreed`.
    static let glideTime: TimeInterval = 0.15
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(clan: Clan, groups: Groups) {
        self.clan = clan
        reorder = Reorder(clan: clan)
        barView = BarHost(rootView: BarView(clan: clan, groups: groups, reorder: reorder))
        barView.sizingOptions = [] // the size comes from the member window, not from the content
        backdropView = BackdropView(clan: clan)
        bar = ShellPanel(content: barView)
        bar.reorder = reorder
        backdrop = ShellPanel(content: backdropView, shadow: true, activating: true)
        cornerPanels = corners.map { ShellPanel(content: $0, clickThrough: true) }
        dividerView = DividerView(clan: clan)
        divider = ShellPanel(content: dividerView)
        joints = jointViews.map { ShellPanel(content: $0, clickThrough: true) }
        line = ShellPanel(content: lineView, clickThrough: true)
        line.level = .floating
        coverPanel = ShellPanel(content: coverView, clickThrough: true)
        coverPanel.level = .floating // the incoming member must appear beneath it
        coverPanel.alphaValue = 0
        // Children move and change order together with the list.
        cornerPanels.forEach { bar.addChildWindow($0, ordered: .above) }
        // What Mission Control calls the group while its place is empty.
        title = clan.$state.map(\.title).removeDuplicates().sink { [backdrop] in backdrop.title = $0 }
        for p in [bar, backdrop] {
            p.willPress = { [weak self] in self?.listPicture = self?.barView.picture() }
            p.startDrag = { [weak self, weak clan] in
                guard let self, let clan else { return false }
                return self.drag(clan, press: $0)
            }
        }
        backdrop.becameKey = { [weak self, weak clan] in clan?.used?(); self?.noteDesktop() }
        spaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.arrived() }
        for p in [backdrop, bar] + cornerPanels + dividerPanels { p.wasMoved = { [weak self, weak p] in if let p { self?.moved(p) } } }
        dividerView.showLine = { [weak self] in self?.showLine($0) }
        strip = MissionStrip(clan: clan, bar: bar) { [weak self] in
            guard let self, let number = self.memberNumber else { return nil }
            return (number, self.split == nil ? self.shown : self.clan.activeFrame)
        }
    }

    func place(around window: CGRect, occupied: Bool, animated: Bool = false) {
        guard !dragging else { return }
        if !occupied { divide(nil) }
        if animated, glide != nil, heading == window, alone == !occupied { return } // on its way there
        stopGlide()
        let from = shown
        guard animated, !Self.calm, !veiled, from != window, !from.isEmpty, side == clan.state.side else { return lay(around: window, occupied: occupied) }
        glide(to: window) { [weak self] x in
            self?.lay(around: x < 1 ? Layout.mix(from, window, x) : window, occupied: occupied)
        }
    }

    // MARK: The divider

    /// Puts the divider between two windows, or takes it away.
    func divide(_ windows: (first: CGRect, second: CGRect)?) {
        let had = split != nil
        (split, sunk) = (windows, false)
        if windows != nil { dividerView.isStacked = clan.pair?.isStacked ?? false }
        if !alone { layBackdrop(around: shown) }
        guard windows != nil else {
            if had { dividerPanels.forEach { $0.orderOut(nil) }; showLine(nil) }
            return
        }
        layDivider()
        guard !dragging else { return }
        if rest == nil { joints[1].orderOut(nil) }
        // In front of the two at once; `stack` follows, but not right away.
        orderDivider(above: memberNumber)
    }

    private func layDivider() {
        guard let split else { return }
        let group = Layout.group(around: split.first.union(split.second), side)
        for (panel, frame) in dividerLayout() {
            let f = Layout.flip(frame, primaryHeight: Clan.primaryHeight)
            if panel.frame != f { panel.setFrame(f, display: true) }
            func inside(_ r: CGRect) -> CGRect { r.offsetBy(dx: -frame.minX, dy: -frame.minY) }
            (panel.contentView as? JointView)?.shape = .init(first: inside(split.first), second: inside(split.second), group: inside(group), isStacked: dividerView.isStacked)
        }
    }

    /// What the shorter one of the two windows leaves empty of the group's place.
    private var rest: CGRect? { split.flatMap { Split.rest($0.first, $0.second, stacked: dividerView.isStacked) } }

    /// Continues it under the window it lies beside.
    private func extended(_ rest: CGRect, by d: CGFloat) -> CGRect {
        dividerView.isStacked ? CGRect(x: rest.minX - d, y: rest.minY, width: rest.width + d, height: rest.height)
            : CGRect(x: rest.minX, y: rest.minY - d, width: rest.width, height: rest.height + d)
    }

    /// Of the band, of the corners at its ends, and of what the shorter window leaves empty.
    func dividerLayout() -> [(panel: NSWindow, frame: CGRect)] {
        guard let split else { return [] }
        let band = Self.band(split, stacked: dividerView.isStacked), r = ShellStyle.innerRadius
        return [(divider, band), (joints[0], band.insetBy(dx: dividerView.isStacked ? 0 : -r, dy: dividerView.isStacked ? -r : 0))]
            + (rest.map { [(joints[1], extended($0, by: r))] } ?? [])
    }

    static func band(_ w: (first: CGRect, second: CGRect), stacked: Bool) -> CGRect {
        Split.divider(in: w.first.union(w.second), after: w.first, before: w.second, stacked: stacked)
    }

    /// `window`: the one of the two that is in front.
    private func orderDivider(above window: CGWindowID?) {
        guard split != nil else { return }
        let high = raised && !sunk
        for p in dividerPanels { p.level = high ? .floating : .normal }
        for (p, _) in dividerLayout() {
            if high { p.orderFrontRegardless() } else if let window { p.order(.above, relativeTo: Int(window)) }
        }
    }

    /// Another member is about to come up over the two, and is to cover the divider as well.
    func sinkDivider() {
        sunk = true
        orderDivider(above: memberNumber)
    }

    private func showLine(_ f: CGRect?) {
        guard let f else { return line.orderOut(nil) }
        lineView.color = clan.state.tint?.color ?? .controlAccentColor
        line.setFrame(Layout.flip(dividerView.isStacked ? f.insetBy(dx: 0, dy: 2) : f.insetBy(dx: 2, dy: 0), primaryHeight: Clan.primaryHeight), display: true)
        if !line.isVisible { line.orderFrontRegardless() }
    }

    func close() {
        stopGlide()
        release?.invalidate()
        unveiling?.invalidate()
        dragFrame?.fade(over: 0)
        dragFrame = nil
        dragging = false
        check?.cancel()
        coverID += 1
        spaceToken.map(NSWorkspace.shared.notificationCenter.removeObserver)
        spaceToken = nil
        strip?.close()
        backdrop.removeChildWindow(bar)
        cornerPanels.forEach { bar.removeChildWindow($0) }
        ([bar, backdrop, coverPanel, line] + cornerPanels + dividerPanels).forEach { $0.orderOut(nil) }
    }

    /// Moves the group: a picture of it follows the mouse, see `DragFrame`, while the panels and the
    /// member window wait out of sight. They are put in place on release. `press` was on the list or
    /// the backdrop.
    private func drag(_ clan: Clan, press: NSEvent) -> Bool {
        guard !dragging else { return false }
        clan.beginDrag()
        stopGlide()
        unveiling?.invalidate()
        dragFrame?.fade(over: 0)
        cover(nil)
        if !alone { raise(true, around: []) }
        dragging = true
        let h = Clan.primaryHeight, side = side
        let group = Layout.flip(Layout.group(around: shown, side), primaryHeight: h)
        let pressed = press.window?.convertPoint(toScreen: press.locationInWindow) ?? NSEvent.mouseLocation
        let held = NSPoint(x: pressed.x - group.minX, y: pressed.y - group.minY)
        // Within the picture, from its lower left corner.
        let place = Layout.window(in: CGRect(origin: .zero, size: group.size), side)
        let inside = Layout.flip(place, primaryHeight: group.height), list = Layout.flip(Layout.bar(beside: place, side), primaryHeight: group.height)
        func icon(_ id: String?, in f: CGRect) -> (image: Any?, frame: NSRect) {
            let icon = clan.state.members.first { $0.id == id }.map { NSWorkspace.shared.icon(forFile: $0.path) }
            return (icon?.layerContents(forContentsScale: 2), NSRect(x: f.midX - 36, y: f.midY - 36, width: 72, height: 72))
        }
        var content = [alone ? backdropView.hint : icon(clan.activeID, in: inside)]
        if let split, let pair = clan.pair {
            // Each where its window is.
            func inPicture(_ f: CGRect) -> CGRect { Layout.flip(f.offsetBy(dx: place.minX - shown.minX, dy: place.minY - shown.minY), primaryHeight: group.height) }
            content = [icon(pair.first, in: inPicture(split.first)), icon(pair.second, in: inPicture(split.second))]
        }
        let picture = DragFrame(group, list: (listPicture ?? barView.picture(), list), content: content, level: .floating)
        dragFrame = picture
        // Once the picture is on screen in their place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self, weak clan] in
            guard let self, self.dragging, self.dragFrame === picture else { return }
            self.veil(true, over: 0)
            clan?.parkMember()
        }
        // Several times per display refresh, so that the place is recent when the screen is drawn.
        let t = Timer(timeInterval: 1 / 240, repeats: true) { [weak self, weak clan] t in
            guard let self, let clan else { return t.invalidate() }
            let released = NSEvent.pressedMouseButtons & 1 == 0, mouse = NSEvent.mouseLocation
            let origin = NSPoint(x: mouse.x - held.x, y: mouse.y - held.y)
            picture.move(to: origin)
            guard released else { return }
            t.invalidate()
            self.release = nil
            self.veil(true, over: 0)
            self.shown.origin = Layout.window(in: Layout.flip(NSRect(origin: origin, size: group.size), primaryHeight: h), side).origin
            clan.endDrag(at: self.shown.origin, slide: { [weak self] in self?.slide(to: $0) ?? 0 }) { [weak self] in self?.endDrag() }
        }
        release = t
        RunLoop.main.add(t, forMode: .common)
        return true
    }

    /// Dropped out of reach: the picture glides to where the group will be. Returns how long it takes.
    private func slide(to window: CGRect) -> TimeInterval {
        let from = shown, side = side
        guard dragging, !Self.calm, Self.apart(from, window) else { return 0 }
        shown = window
        glide(to: nil) { [weak self] x in
            let group = Layout.group(around: Layout.mix(from, CGRect(origin: window.origin, size: from.size), x), side)
            self?.dragFrame?.move(to: Layout.flip(group, primaryHeight: Clan.primaryHeight).origin)
        }
        return Self.glideTime
    }

    /// The member window is back, if there is one. The picture stays until the panels are in place.
    private func endDrag() {
        guard dragging else { return }
        stopGlide()
        dragging = false
        reveal(over: 0)
    }

    private func veil(_ on: Bool, over time: TimeInterval) {
        if on { (veiled, stacked) = (true, false) } else { veiled = false }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = Self.calm ? 0 : time
            for p in [bar, backdrop] + cornerPanels + dividerPanels { p.animator().alphaValue = on ? 0 : 1 }
        }
    }

    /// Shows the panels again once they are in place and macOS leaves them there: it hands a panel
    /// that was moved to another display over a moment later.
    private func reveal(over time: TimeInterval) {
        unveiling?.invalidate()
        let start = CACurrentMediaTime()
        var quiet = 0
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            quiet = self.settle() ? quiet + 1 : 0
            guard (quiet > 3 && (self.stacked || self.alone)) || CACurrentMediaTime() - start > 0.5 else { return }
            t.invalidate()
            self.unveiling = nil
            self.veil(false, over: time)
            self.dragFrame?.fade(over: Self.calm ? 0 : 0.12)
            self.dragFrame = nil
        }
        unveiling = t
        RunLoop.main.add(t, forMode: .common)
    }

    /// Puts every panel where it belongs, in AppKit's books and on screen, and on the member's
    /// desktop. Returns whether they all were.
    private func settle() -> Bool {
        var fine = true
        for (p, wanted) in layout(occupied: !alone) {
            let f = Layout.flip(wanted, primaryHeight: Clan.primaryHeight)
            if p.frame.size != f.size || Self.apart(p.frame, f) { p.setFrame(f, display: true); fine = false }
            if let real = WindowFollower.frame(of: CGWindowID(p.windowNumber)), Self.apart(real, wanted) {
                Desktop.put(p, at: wanted.origin)
                fine = false
            }
        }
        return !gather() && fine
    }

    private static func apart(_ a: CGRect, _ b: CGRect) -> Bool { abs(a.minX - b.minX) > 0.5 || abs(a.minY - b.minY) > 0.5 }

    /// Calls `step` with 0...1, eased, until it has reached 1.
    private func glide(to window: CGRect?, _ step: @escaping (CGFloat) -> Void) {
        stopGlide()
        heading = window
        let start = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] t in
            let x = min(1, (CACurrentMediaTime() - start) / Self.glideTime)
            step(x < 1 ? 1 - pow(1 - x, 3) : 1)
            if x >= 1 { t.invalidate(); self?.stopGlide() }
        }
        glide = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopGlide() {
        glide?.invalidate()
        (glide, heading) = (nil, nil)
    }

    /// Where each panel belongs around `shown`, in Accessibility coordinates.
    private func layout(occupied: Bool) -> [(panel: NSWindow, frame: CGRect)] {
        Array(zip([backdrop, bar] + cornerPanels, layout(around: shown, occupied: occupied))) + dividerLayout()
    }

    /// Of the backdrop, the list and the two corners.
    func layout(around window: CGRect, occupied: Bool) -> [CGRect] {
        let list = Layout.bar(beside: window, side), r = ShellStyle.innerRadius
        var back = list.union(window)
        let other: CGPoint
        // The member casts its own shadow on the other sides; ours is only needed around the list.
        switch side {
        case .left:
            if occupied { back.size.width = list.width + ShellStyle.overlap }
            other = CGPoint(x: window.minX, y: window.maxY - r)
        case .top:
            if occupied { back.size.height = list.height + ShellStyle.overlap }
            other = CGPoint(x: window.maxX - r, y: window.minY)
        }
        if occupied, let rest = deepRest { back = back.union(rest) }
        return [back, list] + [window.origin, other].map { CGRect(origin: $0, size: CGSize(width: r, height: r)) }
    }

    /// The part of the backdrop behind what the shorter one of two windows leaves empty. A narrow strip needs none:
    /// it lies within that window's own shadow.
    private var deepRest: CGRect? {
        guard let rest, (dividerView.isStacked ? rest.width : rest.height) > ShellStyle.innerRadius else { return nil }
        return extended(rest, by: ShellStyle.overlap)
    }

    /// Puts the backdrop behind a member, or two, at `window`. Returns its frame.
    @discardableResult func layBackdrop(around window: CGRect, occupied: Bool = true) -> CGRect {
        let f = layout(around: window, occupied: occupied)[0], frame = Layout.flip(f, primaryHeight: Clan.primaryHeight)
        if backdrop.frame.size != frame.size { backdrop.setFrame(frame, display: true) }
        else if backdrop.frame != frame { backdrop.setFrameOrigin(frame.origin) } // nothing to draw, to keep up with the mouse
        func inside(_ r: CGRect) -> NSRect { Layout.flip(r.offsetBy(dx: -f.minX, dy: -f.minY), primaryHeight: f.height) }
        backdropView.rest = occupied ? deepRest.map { .init(place: inside($0), group: inside(Layout.group(around: window, side))) } : nil
        return f
    }

    /// macOS may still move a panel once it has been placed. AppKit is not told, see `ShellPanel.sendEvent`,
    /// and skips the move that would put it right. So this goes by where the panels belong.
    private func verifySoon(_ delays: ArraySlice<TimeInterval> = [0.05, 0.2, 0.6]) {
        check?.cancel()
        guard let delay = delays.first else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.verify()
            self?.verifySoon(delays.dropFirst())
        }
        check = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func verify() {
        guard !dragging, !veiled, glide == nil, !alone, isShown else { return }
        let h = Clan.primaryHeight, apart = Self.apart
        func real(_ p: NSWindow) -> CGRect? { WindowFollower.frame(of: CGWindowID(p.windowNumber)) }
        let all = layout(occupied: true).map { p, wanted -> (panel: NSWindow, real: CGRect, wanted: CGRect) in
            let known = Layout.flip(p.frame, primaryHeight: h), real = real(p) ?? known
            if apart(known, wanted) || apart(real, wanted) {
                Logger(subsystem: "dev.appclan.mac", category: "shell")
                    .notice("panel \(p.windowNumber) was at \(Int(real.minX)),\(Int(real.minY)), known at \(Int(known.minX)),\(Int(known.minY)), belongs at \(Int(wanted.minX)),\(Int(wanted.minY))")
            }
            return (p, real, wanted)
        }
        func put(_ x: CGFloat) {
            for (p, from, wanted) in all {
                let to = CGRect(origin: Layout.mix(from, wanted, x).origin, size: wanted.size), f = Layout.flip(to, primaryHeight: h)
                if p.frame != f { p.setFrame(f, display: true) }
                if x == 1, let now = real(p), apart(now, wanted) { Desktop.put(p, at: wanted.origin) }
            }
            if x == 1 { gather() }
        }
        guard all.contains(where: { apart($0.real, $0.wanted) }) else { return put(1) }
        // Eased once; whatever keeps moving the panels away is then answered at once.
        guard !Self.calm, Date() > repaired + 1 else { return put(1) }
        repaired = Date()
        glide(to: shown) { [weak self] x in
            put(x)
            if x == 1 { self?.verifySoon() }
        }
    }

    /// A panel moved. Unless it went where we put it, it is put back at once.
    private func moved(_ panel: NSWindow) {
        guard !dragging, !veiled, glide == nil, !alone, let wanted = layout(occupied: true).first(where: { $0.panel === panel })?.frame,
              let real = WindowFollower.frame(of: CGWindowID(panel.windowNumber)), Self.apart(real, wanted) else { return }
        verifySoon([0.02, 0.05, 0.2, 0.6])
    }

    /// Fades the shell out while the user drags the member window, which macOS moves ahead of anything
    /// we can do, and back in beside it.
    func conceal(_ on: Bool) {
        guard on else { return reveal(over: 0.15) }
        unveiling?.invalidate()
        veil(true, over: 0.08)
    }

    /// Fades in over the member's place; nil fades out. Not needed during a drag, see `DragFrame`.
    func cover(_ member: Member?) {
        guard !Self.calm, member == nil || !dragging else { return }
        coverID += 1
        let id = coverID
        if let member {
            coverView.icon.image = NSWorkspace.shared.icon(forFile: member.path)
            coverPanel.setFrame(Layout.flip(shown, primaryHeight: Clan.primaryHeight), display: true)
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
            raise(false, around: [])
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
        for p in [backdrop, bar] + cornerPanels + dividerPanels { p.staysBehind = on }
    }

    /// Puts the panels on the member window's desktop. When App Clan is the active app on the desktop
    /// the user goes to (an empty group is there), macOS takes the transient panels of all other
    /// groups along. Hiding and showing them on the way back would be seen as a flicker. Between two
    /// displays macOS shows each window on the one with its larger part, which may be another one for
    /// the list than for the member. Returns whether a panel was elsewhere.
    @discardableResult private func gather() -> Bool {
        guard let memberNumber, let home = Desktop.of(Int(memberNumber)) else { return false }
        let astray = ([backdrop, bar] + cornerPanels + dividerPanels).filter { p in
            p.isVisible && Desktop.of(p.windowNumber).map { $0 != home } ?? false
        }
        if !astray.isEmpty { Desktop.bring(astray, to: home) }
        return !astray.isEmpty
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
        guard alone else {
            if !dragging { gather() }
            return
        }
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
        if side != clan.state.side {
            side = clan.state.side
            (reorder.side, backdropView.side, coverView.side) = (side, side, side)
            corners[1].corner = side == .left ? .bottomLeft : .topRight
        }
        let h = Clan.primaryHeight
        func set(_ p: NSWindow, _ f: CGRect) {
            let f = Layout.flip(f, primaryHeight: h)
            if p.frame == f { return } // the corners have moved along with the list
            // Nothing to draw for a move, which has to keep up with the mouse.
            if p.frame.size == f.size { p.setFrameOrigin(f.origin) } else { p.setFrame(f, display: true) }
        }
        backdropView.occupied = occupied
        layBackdrop(around: window, occupied: occupied)
        for (panel, frame) in zip([bar] + cornerPanels, layout(around: window, occupied: occupied).dropFirst()) { set(panel, frame) }
        if coverPanel.isVisible { set(coverPanel, window) }
        verifySoon()
    }

    /// Whether the list is in front of the member windows and the backdrop right behind them.
    /// `windows` and `order` go from front to back.
    func isStacked(around windows: [CGWindowID], order: [CGWindowID]) -> Bool {
        guard !dragging, let front = windows.first.flatMap(order.firstIndex), let rear = windows.last.flatMap(order.firstIndex),
              let list = order.firstIndex(of: CGWindowID(bar.windowNumber)),
              let back = order.firstIndex(of: CGWindowID(backdrop.windowNumber)) else { return true }
        let between = split == nil ? list : order.firstIndex(of: CGWindowID(divider.windowNumber)) ?? .max
        return list < front && between < front && back == rear + 1
    }

    /// While the member is in use the list and corners stay on a higher level. macOS brings a clicked
    /// window to the front of its level; on the same level the member would come up over the list
    /// and drop its shadow on it until we notice. The backdrop stays behind the member.
    func raise(_ on: Bool, around windows: [CGWindowID]) {
        guard on != raised, !dragging else { return }
        // On a desktop that is not showing the list covers nothing. Lowered there, it would have to
        // be raised again when the user comes back, with the member's shadow on it until then.
        if !on, let memberNumber, let home = Desktop.of(Int(memberNumber)) {
            let showing = Desktop.showing
            if !showing.isEmpty, !showing.contains(home) { gather(); return }
        }
        raised = on
        for p in [bar] + cornerPanels { p.level = on ? .floating : .normal }
        if !sunk { dividerPanels.forEach { $0.level = on ? .floating : .normal } }
        // Back on the normal level the list would lie over the app the user went to.
        if !on, !windows.isEmpty { stack(around: windows) }
    }

    /// The next one on screen behind a window.
    private static func window(below window: CGWindowID) -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenBelowWindow, .excludeDesktopElements], window) as? [[String: Any]]
        return list?.first?[kCGWindowNumber as String] as? CGWindowID
    }

    /// `windows`: the member windows from front to back, none for an empty group.
    func stack(around windows: [CGWindowID]) {
        guard !dragging else { return }
        memberNumber = windows.first
        gather()
        // Windows stay on their desktop when reordered; showing them anew puts them on the current one.
        if !isShown { ([bar, backdrop] + cornerPanels + dividerPanels).forEach { $0.orderOut(nil) } }
        if let front = windows.first, let rear = windows.last {
            // Not if it is there already: macOS may just be changing the order of two windows, and it would land between them.
            if front == rear || Self.window(below: rear) != CGWindowID(backdrop.windowNumber) { backdrop.order(.below, relativeTo: Int(rear)) }
            if raised { bar.orderFrontRegardless() } else { bar.order(.above, relativeTo: Int(front)) }
            orderDivider(above: front)
        } else {
            backdrop.orderFrontRegardless()
            bar.orderFrontRegardless()
            noteDesktop()
        }
        // A child that was ordered out leaves its parent.
        for p in cornerPanels where p.parent == nil { bar.addChildWindow(p, ordered: .above) }
        joinIfAlone()
        stacked = true
    }

    /// Where the list is on screen; empty while it is out of sight.
    var listFrame: NSRect { veiled || dragging ? .zero : bar.frame }

    func owns(_ window: Int) -> Bool { ([bar, backdrop] + cornerPanels).contains { $0.windowNumber == window } }

    /// On a desktop that is showing now, on whichever display.
    var isShown: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { $0[kCGWindowNumber as String] as? Int == bar.windowNumber }
    }
}
