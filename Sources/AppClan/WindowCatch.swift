import AppClanCore
import AppKit

/// Adds a window to a group when the user drags it onto the group's list, by its title bar like any
/// other move. macOS does not tell about such drags: this watches whether the pressed window moves.
final class WindowCatch {
    private struct Press {
        let window: CGWindowID, app: NSRunningApplication, frame: CGRect
        var moves = false
    }
    private unowned let groups: Groups
    private var pressed: Press?
    private var presses: Any?
    /// Only while the mouse button is down.
    private var drags: Any?
    private var target: Group?
    private let sign = DropSign()

    init(_ groups: Groups) {
        self.groups = groups
        presses = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in self?.press() }
    }

    private func press() {
        end()
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard number > 0, let w = WindowFollower.info(of: CGWindowID(number)), w[kCGWindowLayer as String] as? Int == 0,
              let pid = w[kCGWindowOwnerPID as String] as? pid_t, let frame = WindowFollower.frame(of: CGWindowID(number)),
              let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular, let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier, app.bundleURL != nil,
              // Dragging the window a group shows moves that group.
              !groups.all.contains(where: { $0.isOpen && $0.clan.shows(id, frame) }) else { return }
        pressed = Press(window: CGWindowID(number), app: app, frame: frame)
        drags = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
            if e.type == .leftMouseUp { self?.drop() } else { self?.follow() }
        }
    }

    /// Also called for the release. Does not ask whether the button is still down: it may be up already
    /// while the last of the way is still to be reported.
    private func follow() {
        guard let p = pressed else { return }
        let g = group(at: NSEvent.mouseLocation, for: p)
        if g != nil, !p.moves {
            guard let now = WindowFollower.frame(of: p.window), Layout.isMoved(now, from: p.frame) else { return }
            pressed?.moves = true
        }
        guard g !== target else { return }
        target = g
        if let g, let list = g.shell?.listFrame { sign.show(around: list, color: g.clan.state.tint?.color ?? .controlAccentColor) } else { sign.hide() }
    }

    /// The group whose list is under the mouse, if the window can join it.
    private func group(at mouse: NSPoint, for p: Press) -> Group? {
        let id = p.app.bundleIdentifier ?? ""
        return groups.all.first { g in
            guard let shell = g.shell, shell.listFrame.contains(mouse), groups.owner(of: id, besides: g.clan) == nil else { return false }
            // The list itself, not another window lying over it. The dragged one may be on either side.
            var top = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
            if top == Int(p.window) { top = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: top) }
            return shell.owns(top)
        }
    }

    private func drop() {
        follow()
        guard let p = pressed, p.moves, let clan = target?.clan else { return end() }
        end()
        let mouse = NSEvent.mouseLocation
        let atEdge = NSScreen.screens.contains { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) && !$0.frame.insetBy(dx: 24, dy: 24).contains(mouse) }
        Self.whenAtRest(p.window, for: atEdge ? 3 : 1) { clan.add(window: p.window, of: p.app) }
    }

    /// Once macOS has let go of the window. One released at the edge of a display it tiles, which takes a
    /// moment; put in the group before that, the group would take on the size of the tile.
    /// `ticks`: how many tenths of a second it has to lie still.
    private static func whenAtRest(_ window: CGWindowID, for ticks: Int, _ act: @escaping () -> Void) {
        var last = WindowFollower.frame(of: window), still = 0, all = 0
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
            let now = WindowFollower.frame(of: window)
            still = now == last ? still + 1 : 0
            (last, all) = (now, all + 1)
            guard still >= ticks || all > 15 else { return }
            t.invalidate()
            act()
        }
    }

    private func end() {
        drags.map(NSEvent.removeMonitor)
        (drags, pressed, target) = (nil, nil, nil)
        sign.hide()
    }
}

/// Outlines a list above everything else: the window being dragged may cover the list itself.
private final class DropSign {
    private final class Outline: NSView {
        var color = NSColor.controlAccentColor { didSet { needsDisplay = true } }
        override func draw(_ dirty: NSRect) {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 12, yRadius: 12)
            color.withAlphaComponent(0.25).setFill()
            shape.fill()
            color.setStroke()
            shape.lineWidth = 3
            shape.stroke()
        }
    }
    private let outline = Outline()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .modalPanel
        p.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .transient, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.animationBehavior = .none
        p.contentView = outline
        return p
    }()
    private var isShown = false

    func show(around list: NSRect, color: NSColor) {
        outline.color = color
        panel.setFrame(list, display: true)
        panel.orderFrontRegardless()
        isShown = true
    }
    func hide() { if isShown { panel.orderOut(nil); isShown = false } }
}
