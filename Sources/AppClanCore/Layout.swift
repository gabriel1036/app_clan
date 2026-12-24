import CoreGraphics

/// Geometry in Accessibility coordinates: origin at the primary screen's top-left, y grows down.
///
/// The app list and the member window share their top, bottom and the edge between them, so the
/// group's outline is one rectangle.
public enum Layout {
    public static let barWidth: CGFloat = 72

    /// Converts between Accessibility and AppKit coordinates (the conversion is its own inverse).
    public static func flip(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    public static func bar(beside window: CGRect) -> CGRect {
        CGRect(x: window.minX - barWidth, y: window.minY, width: barWidth, height: window.height)
    }

    /// Moves, and only if needed shrinks, a window so that the whole group fits on screen.
    public static func fit(_ window: CGRect, in screen: CGRect) -> CGRect {
        var r = window
        r.size.width = min(r.width, screen.width - barWidth)
        r.size.height = min(r.height, screen.height)
        r.origin.x = min(max(r.minX, screen.minX + barWidth), screen.maxX - r.width)
        r.origin.y = min(max(r.minY, screen.minY), screen.maxY - r.height)
        return r
    }

    /// Whether a window takes up the whole screen, as after a double click on its title bar, and so
    /// leaves no room for the list. macOS may leave a small margin around it.
    public static func fills(_ window: CGRect, _ screen: CGRect) -> Bool {
        abs(window.minX - screen.minX) < 20 && abs(window.minY - screen.minY) < 20
            && window.width > screen.width - barWidth && window.height > screen.height - 20
    }

    /// The part of a window beside which the list still is on screen. Where the window reaches
    /// further left, the list covers it.
    public static func besideList(_ window: CGRect, in screen: CGRect) -> CGRect {
        let x = min(max(window.minX, screen.minX + barWidth), window.maxX)
        return CGRect(x: x, y: window.minY, width: window.maxX - x, height: window.height)
    }

    /// The frame to remember for the whole group after its visible window went from `before` to
    /// `after`. The position always follows. The size follows only where the user resized the
    /// window: a member that cannot fill the group must not shrink it for the others.
    public static func groupFrame(_ group: CGSize, before: CGSize, after: CGRect, byUser: Bool) -> CGRect {
        var size = group
        if byUser, abs(after.width - before.width) > 1 { size.width = after.width }
        if byUser, abs(after.height - before.height) > 1 { size.height = after.height }
        return CGRect(origin: after.origin, size: size)
    }

    public static func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return CGRect(x: m(a.minX, b.minX), y: m(a.minY, b.minY), width: m(a.width, b.width), height: m(a.height, b.height))
    }

    /// A place for one more group, a step down and right of `window`. At the screen's edge it
    /// starts over at the top, further right each time, and it avoids lying exactly on one of `taken`.
    public static func cascade(from window: CGRect, in screen: CGRect, avoiding taken: [CGRect]) -> CGRect {
        let step: CGFloat = 36
        var r = window, restarts: CGFloat = 0
        for _ in 0..<50 {
            let next = r.offsetBy(dx: step, dy: step)
            r = fit(next, in: screen)
            if r != next {
                let size = initialWindow(in: screen).size
                r = fit(CGRect(origin: CGPoint(x: screen.minX + barWidth + restarts * step, y: screen.minY), size: size), in: screen)
                restarts += 1
            }
            if !taken.contains(where: { abs($0.minX - r.minX) < step / 2 && abs($0.minY - r.minY) < step / 2 }) { break }
        }
        return r
    }

    public static func initialWindow(in screen: CGRect) -> CGRect {
        let w = min(1100, screen.width - barWidth - 40), h = min(760, screen.height - 40)
        return CGRect(x: screen.midX - (w - barWidth) / 2, y: screen.midY - h / 2, width: w, height: h)
    }

    // MARK: Mission Control

    public static let stripGap: CGFloat = 5
    private static let stripPadding: CGFloat = 6

    /// Whether a window is drawn smaller than it is, as in Mission Control, rather than moved or resized.
    public static func isScaledDown(_ drawn: CGRect, from real: CGRect) -> Bool {
        guard real.width > 0, real.height > 0, drawn.width > 0, drawn.height > 0 else { return false }
        let x = drawn.width / real.width, y = drawn.height / real.height
        return x < 0.97 && abs(x - y) < 0.03
    }

    /// A column of icons left of a thumbnail, no taller than it unless the icons would get too small.
    public static func strip(beside thumb: CGRect, count: Int, in screen: CGRect) -> (frame: CGRect, icon: CGFloat) {
        let n = CGFloat(max(count, 1)), extra = 2 * stripPadding + (n - 1) * stripGap
        let icon = min(max(((thumb.height - extra) / n).rounded(.down), 14), 28)
        let size = CGSize(width: icon + 2 * stripPadding, height: n * icon + extra)
        let x = min(max(thumb.minX - size.width, screen.minX), max(screen.maxX - size.width, screen.minX))
        let y = min(max(thumb.midY - size.height / 2, screen.minY), max(screen.maxY - size.height, screen.minY))
        return (CGRect(origin: CGPoint(x: x, y: y), size: size), icon)
    }
}
