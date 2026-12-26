import AppClanCore
import AppKit
import SwiftUI

/// A round menu button, lit while the pointer is over it and more so while its
/// menu is open.
///
/// SwiftUI's own `isPressed` stays true after the menu closes, and the pointer leaving while a menu
/// is open is not reported, so both states come from `PointerWatch`.
struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label) }

    private struct Face<Label: View>: View {
        let label: Label
        @State private var state = PointerWatch.State()
        private let size: CGFloat = 28

        var body: some View {
            label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary.opacity(state.inside || state.menuOpen ? 0.95 : 0.7))
                .frame(width: size, height: size)
                .background(.primary.opacity(state.menuOpen ? 0.16 : state.inside ? 0.09 : 0), in: Circle())
                .contentShape(Circle())
                .background { PointerWatch { state = $0 } }
                .animation(.easeOut(duration: 0.12), value: state)
        }
    }
}

/// An empty place in the app list, with the outline of an app icon. Lit like `BarButtonStyle`.
struct AddButtonStyle: ButtonStyle {
    let icon: CGFloat, size: CGSize
    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, icon: icon, size: size)
    }

    private struct Face<Label: View>: View {
        let label: Label
        let icon: CGFloat, size: CGSize
        @State private var state = PointerWatch.State()

        var body: some View {
            // App icons leave about a tenth of their image empty on each side.
            let shape = RoundedRectangle(cornerRadius: icon * 0.28, style: .continuous).inset(by: icon * 0.09)
            label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary.opacity(state.inside || state.menuOpen ? 0.95 : 0.6))
                .frame(width: icon, height: icon)
                .background(.primary.opacity(state.menuOpen ? 0.2 : state.inside ? 0.14 : 0.07), in: shape)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .background { PointerWatch { state = $0 } }
                .animation(.easeOut(duration: 0.12), value: state)
        }
    }
}

/// Reports whether the pointer is over this view and whether a menu opened from it is showing.
struct PointerWatch: NSViewRepresentable {
    struct State: Equatable { var inside = false, menuOpen = false }
    let changed: (State) -> Void

    func makeNSView(context: Context) -> WatchView { WatchView() }
    func updateNSView(_ v: WatchView, context: Context) { v.changed = changed }
    static func dismantleNSView(_ v: WatchView, coordinator: ()) { v.stop() }

    final class WatchView: NSView {
        var changed: ((State) -> Void)?
        private var state = State() { didSet { if state != oldValue { changed?(state) } } }
        private var timer: Timer?
        private var tokens: [NSObjectProtocol] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            let nc = NotificationCenter.default
            tokens = [
                nc.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                    guard let self else { return }
                    self.check()
                    self.state.menuOpen = self.state.inside
                },
                nc.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { [weak self] _ in
                    self?.state.menuOpen = false
                    self?.check()
                },
            ]
        }

        func stop() {
            timer?.invalidate()
            timer = nil
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            state = State()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            // Always: the shell's panels are never key and App Clan is seldom the active app.
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { check() }
        override func mouseExited(with event: NSEvent) { check() }

        /// Goes by where the pointer really is. While it is inside, looks again now and then, as the
        /// exit may go unreported: a menu is open, or the panel moved or went away beneath it.
        private func check() {
            state.inside = isPointerInside
            if !state.inside {
                timer?.invalidate()
                timer = nil
            } else if timer == nil {
                let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
                RunLoop.main.add(t, forMode: .common) // also while a menu is open
                timer = t
            }
        }

        private var isPointerInside: Bool {
            guard let window, window.isVisible else { return false }
            // Not what a scrolling list hides. Where nothing clips it, the visible part is larger than the view.
            return bounds.intersection(visibleRect).contains(convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil))
        }
    }
}
