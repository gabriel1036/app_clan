import CoreGraphics

/// Two members that are shown together.
public struct Pair: Codable, Equatable {
    /// The left or upper one, and the other.
    public private(set) var first: String, second: String
    /// How much of the room the first one gets.
    public var share: CGFloat = 0.5
    private var stacked: Bool?
    /// One above the other instead of side by side.
    public var isStacked: Bool {
        get { stacked ?? false }
        set { stacked = newValue ? true : nil }
    }

    public init(_ first: String, _ second: String) { (self.first, self.second) = (first, second) }

    public func other(than id: String) -> String? { id == first ? second : id == second ? first : nil }

    /// They change places; each keeps its size.
    public mutating func swap() { (first, second, share) = (second, first, 1 - share) }
}

/// How two windows share the group's place, the area. Lengths are measured along the line on which the
/// windows follow each other.
public enum Split {
    /// Between the windows. The divider is there.
    public static let gap: CGFloat = 8
    /// The divider leaves each window at least this much.
    public static let least: CGFloat = 180

    static func length(_ s: CGSize, _ stacked: Bool) -> CGFloat { stacked ? s.height : s.width }
    static func across(_ s: CGSize, _ stacked: Bool) -> CGFloat { stacked ? s.width : s.height }

    /// Length of the first window, on whole points.
    static func first(_ share: CGFloat, of area: CGRect, _ stacked: Bool) -> CGFloat {
        let room = length(area.size, stacked) - gap, least = min(Self.least, (room / 2).rounded(.down))
        return min(max((room * share).rounded(), least), room - least)
    }

    /// Cuts an area in two.
    static func cut(_ area: CGRect, first: CGFloat, second: CGFloat, _ stacked: Bool) -> (first: CGRect, second: CGRect) {
        if stacked {
            return (CGRect(x: area.minX, y: area.minY, width: area.width, height: first),
                    CGRect(x: area.minX, y: area.minY + first + gap, width: area.width, height: second))
        }
        return (CGRect(x: area.minX, y: area.minY, width: first, height: area.height),
                CGRect(x: area.minX + first + gap, y: area.minY, width: second, height: area.height))
    }

    /// The place of the divider when it is let go at `p`: how much the first window gets.
    /// `least`: what each window is known to need, as far as there is room for both.
    public static func share(at p: CGPoint, in area: CGRect, stacked: Bool, least: (first: CGFloat, second: CGFloat) = (0, 0)) -> CGFloat {
        let room = length(area.size, stacked) - gap
        guard room > 0 else { return 0.5 }
        let wanted = first(((stacked ? p.y - area.minY : p.x - area.minX) - gap / 2) / room, of: area, stacked)
        guard least.first + least.second <= room else { return wanted / room }
        return min(max(wanted, least.first), room - least.second) / room
    }

    /// Between two windows, all the way across the area.
    public static func divider(in area: CGRect, after first: CGRect, before second: CGRect, stacked: Bool) -> CGRect {
        if stacked {
            let y = min(first.maxY, second.minY - gap)
            return CGRect(x: area.minX, y: y, width: area.width, height: max(second.minY - y, gap))
        }
        let x = min(first.maxX, second.minX - gap)
        return CGRect(x: x, y: area.minY, width: max(second.minX - x, gap), height: area.height)
    }

    /// What the shorter one of the two leaves empty beside the longer one.
    public static func rest(_ first: CGRect, _ second: CGRect, stacked: Bool) -> CGRect? {
        let all = first.union(second)
        return [first, second].map { w in
            stacked ? CGRect(x: w.maxX, y: w.minY, width: all.maxX - w.maxX, height: w.height)
                : CGRect(x: w.minX, y: w.maxY, width: w.width, height: all.maxY - w.maxY)
        }.first { across($0.size, stacked) > 0.5 }
    }

    /// The area and the first window's share after the user pulled at one of the windows, which went from
    /// `old` to `now`. Its outer edges are the group's; the inner one divides the two.
    public static func pulled(_ area: CGRect, first: Bool, from old: CGRect, to now: CGRect, stacked: Bool) -> (area: CGRect, share: CGFloat) {
        var (minX, maxX, minY, maxY) = (area.minX, area.maxX, area.minY, area.maxY)
        if stacked || first { minX += now.minX - old.minX }
        if stacked || !first { maxX += now.maxX - old.maxX }
        if !stacked || first { minY += now.minY - old.minY }
        if !stacked || !first { maxY += now.maxY - old.maxY }
        let area = CGRect(x: minX, y: minY, width: max(maxX - minX, 2 * least + gap), height: max(maxY - minY, least))
        let line = first ? (stacked ? now.maxY : now.maxX) + gap / 2 : (stacked ? now.minY : now.minX) - gap / 2
        return (area, share(at: CGPoint(x: line, y: line), in: area, stacked: stacked))
    }

    /// Where a pair goes.
    public struct Place: Equatable {
        public var area: CGRect, share: CGFloat
        /// Where it was before it was zoomed, to go back there.
        public var beforeZoom: CGRect?
        public init(area: CGRect, share: CGFloat, beforeZoom: CGRect? = nil) { (self.area, self.share, self.beforeZoom) = (area, share, beforeZoom) }
    }

    /// Where the pair goes when one of its windows went from `old` to `now` by other hands than ours: what happens
    /// to one window happens to the whole group. nil: the app has changed its window by itself, so it goes back.
    /// `zooming`: after a double click on a title bar.
    public static func follow(_ now: CGRect, from old: CGRect, first: Bool, stacked: Bool, _ place: Place,
                              in screen: CGRect, _ side: ListSide, byUser: Bool, zooming: Bool = false) -> Place? {
        let resized = abs(now.width - old.width) > 1 || abs(now.height - old.height) > 1
        // Some apps zoom a window to the size of its content only.
        if resized, zooming || Layout.fills(now, screen, side) {
            if let before = place.beforeZoom, Layout.fills(Layout.group(around: place.area, side), screen, side) { return Place(area: before, share: place.share) }
            return Place(area: Layout.window(in: screen, side), share: place.share, beforeZoom: place.area)
        }
        let moved = !resized || Layout.isMoved(now, from: old)
        if resized, isTiled(now, screen), moved || !byUser { return Place(area: Layout.fit(now, in: screen, side), share: place.share) }
        if moved, byUser || !resized { return Place(area: place.area.offsetBy(dx: now.minX - old.minX, dy: now.minY - old.minY), share: place.share) }
        guard byUser else { return nil }
        let r = pulled(place.area, first: first, from: old, to: now, stacked: stacked)
        return Place(area: r.area, share: r.share)
    }

    /// Whether macOS has put a window in one of its own places: the whole screen, a half or a quarter of it.
    /// It may leave a small margin.
    public static func isTiled(_ w: CGRect, _ screen: CGRect) -> Bool {
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 20 }
        func fits(_ a: CGFloat, _ b: CGFloat, _ start: CGFloat, _ end: CGFloat) -> Bool {
            let middle = (start + end) / 2
            return (near(a, start) && (near(b, end) || near(b, middle))) || (near(a, middle) && near(b, end))
        }
        return fits(w.minX, w.maxX, screen.minX, screen.maxX) && fits(w.minY, w.maxY, screen.minY, screen.maxY)
    }
}

/// Finds places for two windows whose apps may not make them as small, or as large, as they are asked to.
/// Ask both windows for `first` and `second`, tell what they took, and go on while there is something new
/// to ask for.
public struct Fitting {
    /// What both take up together. Larger than wanted if they cannot get small enough, and smaller if
    /// neither can fill it.
    public private(set) var area: CGRect
    public private(set) var first = CGRect.zero, second = CGRect.zero
    private var wanted: CGRect, share: CGFloat, stacked: Bool, room: CGRect
    private var limits = (Limits(), Limits()), across: CGFloat = 0

    /// How small and how large one window gets.
    private struct Limits {
        /// A terminal's window goes by whole lines of text, so it may take a little more than it is asked to.
        static let step: CGFloat = 30
        /// How much less to ask for then, until it stays within its room. Half a line will do where it takes
        /// the nearest one, a whole one where it always rounds up.
        static let spares: [CGFloat] = [8, 16, step]
        var least: CGFloat = 0, most = CGFloat.infinity
        /// `least` may be no more than such a line.
        private(set) var isDoubtful = false
        /// It is asked for this much less than there is room for.
        private(set) var spare: CGFloat = 0
        private var retrying = false

        mutating func note(_ asked: CGFloat, _ taken: CGFloat) {
            let over = taken - asked - spare
            if over > 1 {
                if retrying, over <= Self.step, let next = Self.spares.first(where: { $0 > spare }) { spare = next } else if taken > least {
                    // Asked for less and less it still took too much: that is as small as it gets.
                    (least, isDoubtful, retrying, spare) = (taken, over <= Self.step && !retrying, false, 0)
                }
            }
            // Not for a few points, see `step`.
            if taken < asked - Self.step { most = min(most, max(taken, least)) }
        }

        /// There is not enough room for what it took: to be asked for less.
        mutating func retry() { (least, isDoubtful, retrying, spare) = (0, false, true, Self.spares[0]) }

        func limited(_ x: CGFloat) -> CGFloat { max(min(x, most), least) }
    }
    /// How small the windows get, as far as it was found out, also with places of another size.
    public private(set) var least: (first: CGFloat, second: CGFloat) = (0, 0)
    public var isStacked: Bool { stacked }
    /// How often to ask at most.
    public static let tries = 12
    /// Where both end if one of them falls a little short of the area, as a terminal does, whose window goes
    /// by whole lines of text. nil once the other one has not taken that.
    private var end: CGFloat? = .infinity

    /// `room`: where the area has to stay, as far as it fits there. `known`: found out about the same two
    /// windows before; it holds for an area of the same size, divided alike.
    public init(in area: CGRect, share: CGFloat, stacked: Bool, room: CGRect, known: Fitting? = nil) {
        if let known, known.wanted.size == area.size, known.share == share, known.stacked == stacked, known.room.size == room.size {
            self = known
            (wanted, self.room) = (area, room)
        } else {
            (self.area, wanted, self.share, self.stacked, self.room) = (area, area, share, stacked, room)
            if let known, known.stacked == stacked { least = known.least }
        }
        place()
    }

    /// `one` and `two`: the sizes the windows have taken. Returns whether they are to be asked for other places.
    public mutating func learn(_ one: CGSize, _ two: CGSize) -> Bool {
        let before = (first, second)
        limits.0.note(Split.length(first.size, stacked), Split.length(one, stacked))
        limits.1.note(Split.length(second.size, stacked), Split.length(two, stacked))
        func known(_ l: Limits, _ taken: CGSize, _ before: CGFloat) -> CGFloat {
            if l.least > 0, !l.isDoubtful { return l.least }
            return Split.length(taken, stacked) < before - 1 ? 0 : before // it was wrong, then
        }
        least = (known(limits.0, one, least.first), known(limits.1, two, least.second))
        let asked = Split.across(first.size, stacked), whole = Split.across(area.size, stacked)
        for taken in [one, two].map({ Split.across($0, stacked) }) {
            across = max(across, taken)
            if asked < whole {
                if abs(taken - asked) > 1 { end = nil }
            } else if taken < whole - 1, taken > whole - 50 { end = end.map { min($0, taken) } }
        }
        place()
        return before != (first, second)
    }

    private mutating func place() {
        let total = Split.length(wanted.size, stacked) - Split.gap
        if limits.0.least + limits.1.least > total {
            if limits.1.isDoubtful { limits.1.retry() } else if limits.0.isDoubtful { limits.0.retry() }
        }
        var a = limits.0.limited(Split.first(share, of: wanted, stacked))
        let b = limits.1.limited(total - a)
        a = limits.0.limited(total - b)
        let long = a + Split.gap + b, wide = max(Split.across(wanted.size, stacked), min(across, Split.across(room.size, stacked)))
        if wide != Split.across(area.size, stacked) { end = .infinity } // to be found out anew
        area.size = stacked ? CGSize(width: wide, height: long) : CGSize(width: long, height: wide)
        area.origin.x = max(min(wanted.minX, room.maxX - area.width), room.minX)
        area.origin.y = max(min(wanted.minY, room.maxY - area.height), room.minY)
        var both = area
        if let end { both.size = stacked ? CGSize(width: min(wide, end), height: long) : CGSize(width: long, height: min(wide, end)) }
        (first, second) = Split.cut(both, first: a - limits.0.spare, second: b - limits.1.spare, stacked)
    }
}

/// What follows when the app of the active one of two members turns to another of its windows, or loses the one shown.
public enum Turn: Equatable {
    /// The user went to this other icon's window.
    case select(String)
    /// The user went to the other one of the two.
    case toMate
    /// The window is about to go; not decided yet.
    case wait
    /// The active one is gone, the other one has the whole place.
    case goOn
    /// Nothing about another icon.
    case none

    /// `owner`: whose window the app has turned to. `closed`: the icon whose window was closed from the list. Its app
    /// then turns to its next window by itself, which is not the user's choice. `isClosing`: it has been told to, and
    /// has not answered. It may ask something first and stay.
    public init(to owner: String?, active: String, mate: String, isGone: Bool, closed: String?, isClosing: Bool) {
        guard let owner, owner != active else { self = .none; return }
        if owner == mate { self = isGone ? .goOn : .toMate }
        else if closed == active, isGone || isClosing { self = isGone ? .goOn : .wait }
        else { self = .select(owner) }
    }
}
