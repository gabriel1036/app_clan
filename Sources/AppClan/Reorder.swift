import AppClanCore
import Combine
import SwiftUI

/// Moves an icon within the app list. It lifts when held for a moment or as soon as it is dragged. A
/// drag from anywhere else in the list moves the group, see `ShellPanel`.
///
/// Points are in the list's view, from its top left corner.
final class Reorder: ObservableObject {
    static let holdTime: TimeInterval = 0.25
    /// A press this close above the first icon or below the last one still counts as on it.
    private static let margin: CGFloat = 4
    /// From one icon to the next.
    static let step = MemberButton.height + MemberButton.spacing

    /// The icon off its place: held, or on its way back into the list.
    @Published private(set) var id: String?
    /// The mouse has it.
    @Published private(set) var held = false
    /// How far it is from its place in the list.
    @Published private(set) var distance: CGFloat = 0
    /// Its place if it were dropped now. The list itself changes on release only.
    @Published private(set) var target = 0
    /// The icons, also those scrolled out of sight, and the part of the view that shows them.
    var list = CGRect.zero { didSet { if held { follow() } } }
    var visible = CGRect.zero

    /// Asks the list to scroll to the icon at this place.
    let reveal = PassthroughSubject<Int, Never>()

    private let clan: Clan
    private var scrolling: Timer?
    private var from = 0
    private var grip: CGFloat = 0
    private var pointer: CGFloat = 0
    private var drops = 0
    /// Held still so far: may yet turn out to be a click.
    private var still = true

    init(clan: Clan) { self.clan = clan }

    /// True when there is an icon to hold at `p`.
    func lift(at p: CGPoint) -> Bool {
        guard clan.state.members.count > 1, list.insetBy(dx: 0, dy: -Self.margin).contains(p), visible.contains(p) else { return false }
        let i = min(max(Int((p.y - list.minY) / Self.step), 0), clan.state.members.count - 1)
        drops += 1
        still = true
        (from, target, pointer, distance) = (i, i, p.y, 0)
        grip = p.y - list.minY - CGFloat(i) * Self.step
        id = clan.state.members[i].id
        withAnimation(Self.animation) { held = true }
        scrolling?.invalidate()
        // Time for one icon to scroll past; a new scroll during the last one gets lost.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] t in
            guard let self, self.held else { return t.invalidate() }
            self.scroll()
        }
        scrolling = t
        RunLoop.main.add(t, forMode: .common)
        return true
    }

    func drag(to p: CGPoint) {
        guard held else { return }
        still = false
        pointer = p.y
        follow()
    }

    /// Held at the upper or lower edge: brings the next icon beyond it into sight.
    private func scroll() {
        guard !still else { return }
        let top = visible.minY - list.minY, bottom = visible.maxY - list.minY, edge = MemberButton.height / 2
        if pointer > visible.maxY - edge {
            let next = Int(((bottom - MemberButton.height + 1) / Self.step).rounded(.up))
            if next < clan.state.members.count { reveal.send(next) }
        } else if pointer < visible.minY + edge {
            let next = Int(((top - 1) / Self.step).rounded(.up)) - 1
            if next >= 0 { reveal.send(next) }
        }
    }

    /// Keeps the icon under the mouse, also when the list scrolls beneath it.
    private func follow() {
        let last = CGFloat(clan.state.members.count - 1) * Self.step, start = CGFloat(from) * Self.step
        distance = min(max(pointer - grip - list.minY, 0), last) - start
        let place = Int(((start + distance) / Self.step).rounded())
        if place != target { withAnimation(Self.animation) { target = place } }
    }

    /// Puts the icon where it is now, or back where it was.
    func drop(cancelled: Bool = false) {
        guard held, let id else { return }
        scrolling?.invalidate()
        // The list may have changed meanwhile.
        let there = clan.state.members.indices.contains(from) && clan.state.members[from].id == id
        let moved = cancelled || !there ? 0 : target - from
        // Everything is drawn where it already is, now as the list's own order.
        var unanimated = Transaction()
        unanimated.disablesAnimations = true
        withTransaction(unanimated) {
            if moved != 0 { clan.move(id, by: moved) }
            distance -= CGFloat(moved) * Self.step
            from += moved
            target = from
        }
        drops += 1
        let drop = drops
        // In an update of its own, so that only the last bit of the way is animated.
        DispatchQueue.main.async {
            guard self.drops == drop else { return }
            withAnimation(Self.animation) { (self.held, self.distance) = (false, 0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if self.drops == drop { self.id = nil } }
        }
    }

    /// How far the icon at `index` is drawn from its place, to follow the mouse or to make room.
    func shift(_ index: Int, id: String) -> CGFloat {
        if id == self.id { return distance }
        guard self.id != nil, target != from else { return 0 }
        if index > from, index <= target { return -Self.step }
        if index < from, index >= target { return Self.step }
        return 0
    }

    static var animation: Animation? { Shell.calm ? nil : .snappy(duration: 0.22) }
}
