import AppClanCore
import AppKit

extension Shell {
    /// Draws the shell's real views around a stand-in member window, in their real stacking order.
    func composedPreview(dark: Bool) -> NSImage {
        let size = NSSize(width: 700, height: 460), win = NSRect(x: 130, y: 40, width: 530, height: 380)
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
        let w = Layout.barWidth, r = ShellStyle.innerRadius
        backdropView.occupied = true
        shadowed { paint(backdropView, NSRect(x: win.minX - w, y: win.minY, width: w + ShellStyle.overlap, height: win.height)) }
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
        paint(barView, NSRect(x: win.minX - w, y: win.minY, width: w, height: win.height))
        paint(corners[0], NSRect(x: win.minX, y: win.maxY - r, width: r, height: r))
        paint(corners[1], NSRect(x: win.minX, y: win.minY, width: r, height: r))
        image.unlockFocus()
        return image
    }
}
