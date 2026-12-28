import AppClanCore
import AppKit

/// Reads a window's frame several times per display refresh, so that it is recent when the screen is
/// drawn, while the mouse button is down. The frame comes
/// from the window server, which moves the window during a drag; asking the app would be slower and
/// would disturb the drag.
final class WindowFollower {
    private var timer: Timer?
    private let number: CGWindowID
    private let changed: (CGRect) -> Void
    private let ended: () -> Void

    init(_ number: CGWindowID, changed: @escaping (CGRect) -> Void, ended: @escaping () -> Void) {
        (self.number, self.changed, self.ended) = (number, changed, ended)
        let t = Timer(timeInterval: 1 / 240, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let held = NSEvent.pressedMouseButtons & 1 != 0
        let frame = Self.frame(of: number)
        if let frame { changed(frame) }
        guard !held || frame == nil, timer != nil else { return }
        stop()
        ended()
    }

    /// Calls `act` once macOS has let go of a window the user has just released. One released at the edge of a
    /// display is tiled, which begins only after a moment and takes another one.
    static func whenAtRest(_ number: CGWindowID, _ act: @escaping () -> Void) {
        let mouse = NSEvent.mouseLocation
        let atEdge = NSScreen.screens.contains { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) && !$0.frame.insetBy(dx: 24, dy: 24).contains(mouse) }
        let ticks = atEdge ? 3 : 1 // tenths of a second it has to lie still
        var last = frame(of: number), still = 0, all = 0
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
            let now = frame(of: number)
            still = now == last ? still + 1 : 0
            (last, all) = (now, all + 1)
            guard still >= ticks || all > 15 else { return }
            t.invalidate()
            act()
        }
    }

    static func info(of number: CGWindowID) -> [String: Any]? {
        var id = UnsafeRawPointer(bitPattern: UInt(number))
        guard let ids = CFArrayCreate(nil, &id, 1, nil) else { return nil }
        return (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first
    }

    static func frame(of number: CGWindowID) -> CGRect? {
        (info(of: number)?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }
}

/// Stands for the group while the user drags it by the list: a picture of the list on a plain
/// frame with the icon of each member shown, or with what an empty group shows there.
///
/// Moving the group's own windows would not do. macOS shows a window on one display only and hands
/// it over once the larger part is on the other, so between two displays the group would be cut off
/// and flicker. And a window macOS drags itself is tiled when it is released at the top of a display.
/// So a see-through window lies still on every display, and only the picture in it moves.
final class DragFrame {
    private final class Sheet: NSPanel {
        override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
        override var canBecomeKey: Bool { false }
    }
    private var sheets: [(window: NSPanel, picture: CALayer)] = []

    /// `frame` holds the whole group, in AppKit coordinates; `list` and `content` are placed within it.
    init(_ frame: NSRect, list: (image: CGImage?, frame: NSRect), content: [(image: Any?, frame: NSRect)], level: NSWindow.Level) {
        var color = CGColor.clear
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance { color = ShellStyle.color.cgColor }
        for screen in NSScreen.screens {
            let w = Sheet(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.level = level
            w.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.hidesOnDeactivate = false
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.animationBehavior = .none
            w.setFrame(screen.frame, display: false)
            let picture = Self.picture(frame.size, color: color, list: list, content: content)
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.layer = CALayer()
            view.wantsLayer = true
            view.layer?.addSublayer(picture)
            w.contentView = view
            sheets.append((w, picture))
        }
        move(to: frame.origin)
        for s in sheets { s.window.orderFrontRegardless() }
        CATransaction.flush() // on screen with the next refresh, before the group itself goes
    }

    private static func picture(_ size: CGSize, color: CGColor, list: (image: CGImage?, frame: NSRect), content: [(image: Any?, frame: NSRect)]) -> CALayer {
        let all = CALayer(), bar = CALayer()
        all.anchorPoint = .zero
        all.bounds = CGRect(origin: .zero, size: size)
        all.backgroundColor = color
        all.cornerRadius = ShellStyle.outerRadius
        all.shadowPath = CGPath(roundedRect: all.bounds, cornerWidth: ShellStyle.outerRadius, cornerHeight: ShellStyle.outerRadius, transform: nil)
        all.shadowOpacity = 0.35
        all.shadowRadius = 16
        all.shadowOffset = CGSize(width: 0, height: -8)
        bar.frame = list.frame
        bar.contents = list.image
        bar.minificationFilter = .trilinear // sharp enough on a display with fewer pixels
        all.addSublayer(bar)
        for c in content {
            let image = CALayer()
            image.frame = c.frame
            image.contents = c.image
            image.minificationFilter = .trilinear
            all.addSublayer(image)
        }
        return all
    }

    /// `origin`: the lower left corner of the group, in AppKit coordinates.
    func move(to origin: NSPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (w, picture) in sheets {
            let scale = w.backingScaleFactor // whole pixels stay sharp
            picture.position = CGPoint(x: ((origin.x - w.frame.minX) * scale).rounded() / scale,
                                       y: ((origin.y - w.frame.minY) * scale).rounded() / scale)
        }
        CATransaction.commit()
    }

    /// Uncovers what is beneath.
    func fade(over time: TimeInterval) {
        let windows = sheets.map(\.window)
        sheets = []
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = time
            for w in windows { w.animator().alphaValue = 0 }
        }, completionHandler: { for w in windows { w.orderOut(nil) } })
    }
}
