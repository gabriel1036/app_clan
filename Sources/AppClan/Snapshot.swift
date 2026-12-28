import AppClanCore
import AppKit

extension Shell {
    /// Draws the shell's real views around a stand-in member window, in their real stacking order.
    /// `stacked`: with two members, one above the other or side by side. `shorter`: how much less than its place
    /// one of them takes up, the first one if above zero.
    func composedPreview(dark: Bool, windowWidth: CGFloat = 530, stacked: Bool? = nil, shorter: CGFloat = 0) -> NSImage {
        let size = NSSize(width: 700, height: 460), win = NSRect(x: 130, y: 40, width: windowWidth, height: side == .left ? 380 : 344)
        // Where the panels go around it, turned upside down like the screen's own coordinates.
        let place = Layout.flip(win, primaryHeight: size.height)
        var two = stacked.map { Fitting(in: place, share: 0.5, stacked: $0, room: place) }.map { ($0.first, $0.second) }
        func shorten(_ r: inout CGRect, by d: CGFloat) { if stacked == true { r.size.width -= d } else { r.size.height -= d } }
        if var (a, b) = two { shorten(&a, by: max(shorter, 0)); shorten(&b, by: max(-shorter, 0)); two = (a, b) }
        divide(two)
        layBackdrop(around: place)
        let places = layout(around: place, occupied: true).map { Layout.flip($0, primaryHeight: size.height) }
        let windows = two.map { [$0.0, $0.1].map { Layout.flip($0, primaryHeight: size.height) } } ?? [win]
        func paint(_ v: NSView, _ f: NSRect) {
            v.setFrameSize(f.size)
            v.layoutSubtreeIfNeeded()
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            rep.draw(in: f, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        func shadowed(_ draw: () -> Void) {
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow()
            s.shadowBlurRadius = 24; s.shadowOffset = NSSize(width: 0, height: -10); s.shadowColor = .black.withAlphaComponent(0.45)
            s.set()
            draw()
            NSGraphicsContext.restoreGraphicsState()
        }
        let image = NSImage(size: size)
        image.lockFocusFlipped(false)
        (dark ? NSColor(white: 0.25, alpha: 1) : NSColor(calibratedRed: 0.45, green: 0.6, blue: 0.75, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        backdropView.occupied = true
        shadowed { paint(backdropView, places[0]) }
        for win in windows {
            let body = NSBezierPath(roundedRect: win, xRadius: 14, yRadius: 14)
            shadowed { (dark ? NSColor(white: 0.12, alpha: 1) : .white).setFill(); body.fill() }
            NSGraphicsContext.saveGraphicsState()
            body.addClip()
            (dark ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 0.94, alpha: 1)).setFill()
            NSRect(x: win.minX, y: win.maxY - 60, width: win.width, height: 60).fill()
            for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                c.setFill()
                NSBezierPath(ovalIn: NSRect(x: win.minX + 9 + CGFloat(i) * 20, y: win.maxY - 21, width: 12, height: 12)).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        for (panel, place) in dividerLayout() { panel.contentView.map { paint($0, Layout.flip(place, primaryHeight: size.height)) } }
        for (view, place) in zip([barView] + corners as [NSView], places.dropFirst()) { paint(view, place) }
        image.unlockFocus()
        return image
    }
}
