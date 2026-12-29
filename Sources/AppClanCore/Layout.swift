import CoreGraphics

/// Which side of the member window the app list is on: a column of icons, or a row of tabs.
public enum ListSide: String, CaseIterable, Identifiable {
    case left, top
    public var id: Self { self }
    public var thickness: CGFloat { self == .left ? 52 : 36 }
    /// How far the member window is from the upper left corner of the group.
    var offset: CGSize { self == .left ? CGSize(width: thickness, height: 0) : CGSize(width: 0, height: thickness) }
}

/// How a row of tabs shares the room it has.
public struct TabRow: Equatable {
    /// Of each tab.
    public let width: CGFloat
    /// Of the part that shows them. The tabs together may be wider and are scrolled then.
    public let visible: CGFloat
    /// Whether there is room for more than the icon.
    public var showsTitles: Bool { width >= 72 }
    public static let spacing: CGFloat = 2, widest: CGFloat = 200, narrowest: CGFloat = 34

    /// All tabs are equally wide: first they shrink, then only their icons are left, then they scroll.
    public init(count: Int, room: CGFloat) {
        let n = CGFloat(max(count, 1)), gaps = (n - 1) * Self.spacing
        width = min(max(((room - gaps) / n).rounded(.down), Self.narrowest), Self.widest)
        visible = count == 0 ? 0 : min(n * width + gaps, max(room, Self.narrowest))
    }

    /// Whether something as wide as `label` can go before the tabs without costing them their titles.
    public static func hasRoom(for label: CGFloat, count: Int, in room: CGFloat) -> Bool {
        count == 0 ? label <= room : TabRow(count: count, room: room - label).showsTitles
    }
}

/// One of several blocks of icons on its way to another place among them. Lengths and starts count icons.
public struct Rearrangement {
    public let lengths: [Int], moved: Int
    public init(_ lengths: [Int], moving i: Int) { (self.lengths, moved) = (lengths, i) }

    /// Where each block, in the order they had so far, starts once the moved one is at place `to`.
    public func starts(to: Int) -> [Int] {
        var order = Array(lengths.indices), starts = lengths, next = 0
        order.insert(order.remove(at: moved), at: to)
        for i in order { starts[i] = next; next += lengths[i] }
        return starts
    }

    /// The place nearest to where the moved block is when it starts at `x`.
    public func place(at x: CGFloat) -> Int {
        func distance(_ to: Int) -> CGFloat { abs(CGFloat(starts(to: to)[moved]) - x) }
        return lengths.indices.min { distance($0) < distance($1) } ?? moved
    }
}

/// Geometry in Accessibility coordinates: origin at the primary screen's top-left, y grows down.
///
/// The app list lies along one side of the member window and is as long as that side, so the group's
/// outline is one rectangle.
public enum Layout {
    public typealias Side = ListSide
    public static let barWidth = Side.left.thickness

    /// Converts between Accessibility and AppKit coordinates (the conversion is its own inverse).
    public static func flip(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    public static func bar(beside window: CGRect, _ side: Side = .left) -> CGRect {
        switch side {
        case .left: CGRect(x: window.minX - side.thickness, y: window.minY, width: side.thickness, height: window.height)
        case .top: CGRect(x: window.minX, y: window.minY - side.thickness, width: window.width, height: side.thickness)
        }
    }

    /// Whether a window was moved rather than resized, which leaves an edge on either axis in place. One
    /// that leaves a tiled place may change its size on the way.
    public static func isMoved(_ now: CGRect, from old: CGRect) -> Bool {
        guard abs(now.minX - old.minX) > 3 || abs(now.minY - old.minY) > 3 else { return false }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
        if near(now.width, old.width), near(now.height, old.height) { return true }
        return !((near(now.minX, old.minX) || near(now.maxX, old.maxX)) && (near(now.minY, old.minY) || near(now.maxY, old.maxY)))
    }

    /// The whole group around a member window.
    public static func group(around window: CGRect, _ side: Side = .left) -> CGRect { bar(beside: window, side).union(window) }

    /// The member window's place in a group, or in a screen that the group fills.
    public static func window(in group: CGRect, _ side: Side = .left) -> CGRect {
        CGRect(x: group.minX + side.offset.width, y: group.minY + side.offset.height,
               width: group.width - side.offset.width, height: group.height - side.offset.height)
    }

    /// Moves, and only if needed shrinks, a window so that the whole group fits on screen.
    public static func fit(_ window: CGRect, in screen: CGRect, _ side: Side = .left) -> CGRect {
        let room = Self.window(in: screen, side)
        var r = window
        r.size.width = min(r.width, room.width)
        r.size.height = min(r.height, room.height)
        r.origin.x = min(max(r.minX, room.minX), room.maxX - r.width)
        r.origin.y = min(max(r.minY, room.minY), room.maxY - r.height)
        return r
    }

    /// How much of the group stays on screen to take hold of.
    public static let grip: CGFloat = 80

    /// Where a window dropped at `window` may stay: partly off screen like any other, as long as the
    /// group can be dragged back. Its top stays below the menu bar, where the title bar is in reach.
    /// On whole points: macOS has no other places for windows, and the mouse has.
    public static func reachable(_ window: CGRect, in screen: CGRect, _ side: Side = .left) -> CGRect {
        let room = Self.window(in: screen, side)
        var r = window
        r.size.width = min(r.width, room.width)
        r.size.height = min(r.height, room.height)
        r.origin.x = min(max(r.minX, screen.minX + grip - r.width), screen.maxX - grip + side.offset.width).rounded()
        r.origin.y = min(max(r.minY, room.minY), screen.maxY - grip + side.offset.height).rounded()
        return r
    }

    /// Between two displays macOS shows a window on the one with its larger part. The window's own app
    /// counts pixels, of which a Retina display has four to a point. Where it comes to the other
    /// display, it takes a window that was placed there for one sent away, and puts it where it once
    /// was on the display showing it. So the window goes on towards that display until both agree.
    public static func agreed(_ window: CGRect, screens: [(frame: CGRect, scale: CGFloat)]) -> CGRect {
        func most(_ r: CGRect, pixels: Bool) -> Int? {
            let parts = screens.map { s -> CGFloat in
                let i = s.frame.intersection(r)
                return i.isNull ? 0 : i.width * i.height * (pixels ? s.scale * s.scale : 1)
            }
            return parts.indices.max { parts[$0] < parts[$1] }
        }
        guard let home = most(window, pixels: false), let other = most(window, pixels: true), home != other else { return window }
        let to = screens[home].frame, from = screens[other].frame
        let x: CGFloat = to.minX >= from.maxX ? 1 : to.maxX <= from.minX ? -1 : 0
        let y: CGFloat = x != 0 ? 0 : to.minY >= from.maxY ? 1 : -1
        func moved(_ d: Int) -> CGRect { window.offsetBy(dx: x * CGFloat(d), dy: y * CGFloat(d)) }
        let all = Int(x != 0 ? window.width : window.height)
        // Some to spare, as an app may round the size it is given.
        return moved(((0...all).first { most(moved($0), pixels: true) == home } ?? all) + 16)
    }

    /// Whether macOS or the user gave the window a new size inside the screen (zoomed, tiled to a
    /// side), as opposed to moving it. Then the list has to find room as well.
    public static func needsRoom(_ window: CGRect, before: CGSize, in screen: CGRect, _ side: Side = .left) -> Bool {
        fills(window, screen, side) || (window.size != before && screen.insetBy(dx: -1, dy: -1).contains(window))
    }

    /// Whether a window takes up the whole screen, as after a double click on its title bar, and so
    /// leaves no room for the list. macOS may leave a small margin around it.
    public static func fills(_ window: CGRect, _ screen: CGRect, _ side: Side = .left) -> Bool {
        let margin: CGFloat = 20
        return abs(window.minX - screen.minX) < margin && abs(window.minY - screen.minY) < margin
            && window.width > screen.width - max(side.offset.width, margin)
            && window.height > screen.height - max(side.offset.height, margin)
    }

    /// The part of a window beside which the list still is on screen. Where the window reaches
    /// further towards the list, the list covers it.
    public static func besideList(_ window: CGRect, in screen: CGRect, _ side: Side = .left) -> CGRect {
        let room = Self.window(in: screen, side)
        let x = side == .left ? min(max(window.minX, room.minX), window.maxX) : window.minX
        let y = side == .top ? min(max(window.minY, room.minY), window.maxY) : window.minY
        return CGRect(x: x, y: y, width: window.maxX - x, height: window.maxY - y)
    }

    /// What a change of the group's only visible window means for zooming. `group`: its place so far, `before`: the one
    /// before it was zoomed, if it is. `clicked`: after a double click on the title bar, which leads `back` if the group
    /// is zoomed. The app would only zoom once more, as its window had to make room for the list. Without a click the
    /// app may just have restored its window, and the group stays zoomed.
    public static func zoom(_ group: CGRect, before: CGRect?, to now: CGRect, resized: Bool, clicked: Bool,
                            in screen: CGRect, _ side: ListSide = .left) -> (back: CGRect?, before: CGRect?) {
        if resized, clicked, let before { return (before, nil) }
        return (nil, resized && fills(now, screen, side) ? before ?? group : nil)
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

    /// Where a window is out of sight but for a point in a corner: below a screen, where it does not
    /// reach into another one. Preferably its own screen, or macOS makes another one the active one.
    public static func parking(_ window: CGRect, screens: [CGRect]) -> CGPoint {
        let size = window.size
        func shared(_ s: CGRect) -> CGFloat { let i = s.intersection(window); return i.isNull ? 0 : i.width * i.height }
        let spots = screens.sorted { (shared($0), $0.maxY) > (shared($1), $1.maxY) }.flatMap { s in
            [CGPoint(x: s.maxX - 1, y: s.maxY - 1), CGPoint(x: s.minX + 1 - size.width, y: s.maxY - 1)].map { (s, $0) }
        }
        let free = spots.first { s, p in !screens.contains { $0 != s && $0.intersects(CGRect(origin: p, size: size)) } }
        return (free ?? spots.first)?.1 ?? .zero
    }

    /// Whether no more of a window can be seen than `parking` leaves.
    public static func isParked(_ window: CGRect, screens: [CGRect]) -> Bool {
        !screens.contains { let i = $0.intersection(window); return !i.isNull && i.width > 2 && i.height > 2 }
    }

    public static func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return CGRect(x: m(a.minX, b.minX), y: m(a.minY, b.minY), width: m(a.width, b.width), height: m(a.height, b.height))
    }

    /// A place for one more group, a step down and right of `window`. At the screen's edge it
    /// starts over at the top, further right each time, and it avoids lying exactly on one of `taken`.
    public static func cascade(from window: CGRect, in screen: CGRect, avoiding taken: [CGRect], _ side: Side = .left) -> CGRect {
        let step: CGFloat = 36, room = Self.window(in: screen, side)
        var r = window, restarts: CGFloat = 0
        for _ in 0..<50 {
            let next = r.offsetBy(dx: step, dy: step)
            r = fit(next, in: screen, side)
            if r != next {
                let size = initialWindow(in: screen, side).size
                r = fit(CGRect(origin: CGPoint(x: room.minX + restarts * step, y: room.minY), size: size), in: screen, side)
                restarts += 1
            }
            if !taken.contains(where: { abs($0.minX - r.minX) < step / 2 && abs($0.minY - r.minY) < step / 2 }) { break }
        }
        return r
    }

    public static func initialWindow(in screen: CGRect, _ side: Side = .left) -> CGRect {
        let room = Self.window(in: screen, side), w = min(1100, room.width - 40), h = min(760, room.height - 40)
        return CGRect(x: room.midX - w / 2, y: room.midY - h / 2, width: w, height: h)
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
