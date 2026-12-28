import AppClanCore
import AppKit

/// Between two member windows. Dragging it divides the room anew. Only a line follows the mouse, because many
/// apps are slow to take on a new size; the windows get theirs on release.
final class DividerView: NSView {
    private let clan: Clan
    var isStacked = false { didSet { if isStacked != oldValue { needsDisplay = true } } }
    /// Shows where the divider would go; nil when it was let go. In Accessibility coordinates.
    var showLine: ((CGRect?) -> Void)?
    private var isUsed = false { didSet { if isUsed != oldValue { needsDisplay = true } } }
    private var pressed: NSPoint?
    private var share: CGFloat?

    init(clan: Clan) {
        self.clan = clan
        super.init(frame: .zero)
        // Goes on in the background: the member app is the active one.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel(String(localized: "Divider"))
        toolTip = String(localized: "Drag to change how the two share the room, double-click for equal halves")
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirty: NSRect) {
        ShellStyle.color.setFill()
        bounds.fill()
        // Something to take hold of.
        let length: CGFloat = 36, width: CGFloat = 4
        let size = isStacked ? NSSize(width: length, height: width) : NSSize(width: width, height: length)
        let grip = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
        NSColor.labelColor.withAlphaComponent(isUsed ? 0.55 : 0.22).setFill()
        NSBezierPath(roundedRect: grip, xRadius: width / 2, yRadius: width / 2).fill()
    }

    private func setCursor() { (isStacked ? NSCursor.resizeUpDown : .resizeLeftRight).set() }
    override func mouseEntered(with e: NSEvent) { isUsed = true; Desktop.allowCursor(); setCursor() }
    override func mouseMoved(with e: NSEvent) { setCursor() }
    override func mouseExited(with e: NSEvent) {
        guard pressed == nil else { return }
        isUsed = false
        NSCursor.arrow.set()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) {
        clan.focusMember()
        (pressed, share) = (NSEvent.mouseLocation, nil)
        if e.clickCount == 2 { clan.divide(0.5) }
    }
    override func mouseDragged(with e: NSEvent) {
        let p = NSEvent.mouseLocation
        guard let pressed, share != nil || hypot(p.x - pressed.x, p.y - pressed.y) > 3,
              let there = clan.divider(at: CGPoint(x: p.x, y: Clan.primaryHeight - p.y)) else { return }
        setCursor()
        share = there.share
        showLine?(there.frame)
    }
    override func mouseUp(with e: NSEvent) {
        pressed = nil
        if let share { clan.divide(share) }
        share = nil
        showLine?(nil)
        if !bounds.contains(convert(e.locationInWindow, from: nil)) { mouseExited(with: e) }
    }
}

/// Fills the gaps outside the rounded corners of both windows beside the divider, and what the shorter one of
/// them leaves empty. In front of the windows like the list, so that their shadows do not fall on it.
final class JointView: NSView {
    /// Seen from the view's upper left corner.
    struct Shape: Equatable {
        /// The left or upper window, the other one, and the whole group.
        var first = CGRect.zero, second = CGRect.zero, group = CGRect.zero
        var isStacked = false
    }
    var shape = Shape() { didSet { if shape != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }

    override func draw(_ dirty: NSRect) {
        let r = ShellStyle.innerRadius, a = shape.first, b = shape.second
        ShellStyle.color.setFill()
        // Each square lies in a corner, the middle of its circle further inside the window.
        func fill(_ x: CGFloat, _ y: CGFloat, _ right: CGFloat, _ down: CGFloat) {
            let square = NSRect(x: min(x, x + right * r), y: min(y, y + down * r), width: r, height: r)
            let path = NSBezierPath(rect: square)
            path.append(NSBezierPath(ovalIn: NSRect(x: x + (right - 1) * r, y: y + (down - 1) * r, width: 2 * r, height: 2 * r)))
            path.windingRule = .evenOdd
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: square).addClip()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        if shape.isStacked {
            for (x, way) in [(a.minX, 1.0), (a.maxX, -1.0)] { fill(x, a.maxY, way, -1) }
            for (x, way) in [(b.minX, 1.0), (b.maxX, -1.0)] { fill(x, b.minY, way, 1) }
        } else {
            for (y, way) in [(a.minY, 1.0), (a.maxY, -1.0)] { fill(a.maxX, y, -1, way) }
            for (y, way) in [(b.minY, 1.0), (b.maxY, -1.0)] { fill(b.minX, y, 1, way) }
        }
        guard let rest = Split.rest(a, b, stacked: shape.isStacked) else { return }
        // The group's outline goes on along it.
        NSBezierPath(roundedRect: shape.group, xRadius: ShellStyle.outerRadius, yRadius: ShellStyle.outerRadius).addClip()
        NSBezierPath(rect: rest).fill()
        if shape.isStacked {
            for (y, way) in [(rest.minY, 1.0), (rest.maxY, -1.0)] { fill(rest.minX, y, -1, way) }
        } else {
            for (x, way) in [(rest.minX, 1.0), (rest.maxX, -1.0)] { fill(x, rest.minY, way, -1) }
        }
    }
}

/// Follows the mouse while the divider is dragged.
final class LineView: NSView {
    var color = NSColor.controlAccentColor
    override func draw(_ dirty: NSRect) {
        color.setFill()
        let r = min(bounds.width, bounds.height) / 2
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
    }
}
