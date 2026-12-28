import AppKit

/// App Clan's questions. The group's apps come to the front by themselves again and again, and a dialog behind
/// them could not be found any more. So it stays in front until it is answered, and the app list goes on working
/// meanwhile (`worksWhenModal`).
enum Dialog {
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate()
        let window = alert.window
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
