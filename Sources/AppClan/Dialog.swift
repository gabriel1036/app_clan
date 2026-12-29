import AppKit

/// App Clan's questions. The group's apps come to the front by themselves again and again, and a dialog behind
/// them could not be found any more. So it stays in front until it is answered, and the app list goes on working
/// meanwhile (`worksWhenModal`).
enum Dialog {
    private static var open: NSWindow?

    /// For questions the user asks for: as the list goes on working, they can be asked for again and again.
    /// If a dialog is open already, brings that one to the front and returns true.
    static func showOpenOne() -> Bool {
        guard let open else { return false }
        NSApp.activate()
        open.makeKeyAndOrderFront(nil)
        return true
    }

    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        let window = alert.window, outer = open
        open = window
        defer { open = outer }
        window.preventsApplicationTerminationWhenModal = false
        // macOS puts the dialogs of an app that is not the active one among the windows of the others.
        func lift() {
            RunLoop.main.perform(inModes: [.common]) {
                guard window.isVisible, !NSApp.isActive else { return }
                window.level = .modalPanel
                window.orderFrontRegardless()
            }
        }
        let token = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { _ in lift() }
        defer { NotificationCenter.default.removeObserver(token) }
        lift() // it may not have become active at all
        return alert.runModal()
    }
}

extension RunLoop {
    /// For what may open a dialog: one inside a block of the main queue would hold that up. Also runs while
    /// another dialog is open.
    func soon(_ block: @escaping () -> Void) { perform(inModes: [.default, .modalPanel], block: block) }
}
