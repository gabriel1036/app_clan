import AppClanCore
import AppKit
import Carbon.HIToolbox

/// App Clan's global shortcuts: they work whichever app is in front.
final class HotKeys: ObservableObject {
    static let shared = HotKeys()
    private static let stored = "shortcuts"

    @Published private(set) var keys = Shortcuts(changes: UserDefaults.standard.dictionary(forKey: stored) as? [String: [Int]] ?? [:])
    /// Actions whose shortcut macOS did not accept.
    @Published private(set) var refused: Set<Shortcuts.Action> = []
    /// While a new shortcut is typed, the old ones must not be carried out.
    var paused = false { didSet { if paused != oldValue { register() } } }

    private var action: ((Shortcuts.Action) -> Void)?
    private var refs: [EventHotKeyRef] = []

    func start(_ handler: @escaping (Shortcuts.Action) -> Void) {
        action = handler
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let all = Shortcuts.Action.allCases
            if all.indices.contains(Int(id.id)) { HotKeys.shared.action?(all[Int(id.id)]) }
            return noErr
        }, 1, &type, nil, nil)
        register()
    }

    func set(_ shortcut: Shortcut?, for action: Shortcuts.Action) {
        keys[action] = shortcut
        save()
    }

    func restoreDefaults() {
        keys = Shortcuts()
        save()
    }

    private func save() {
        UserDefaults.standard.set(keys.changes, forKey: Self.stored)
        register()
    }

    private func register() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        guard action != nil, !paused else { return }
        var failed: Set<Shortcuts.Action> = []
        for (i, action) in Shortcuts.Action.allCases.enumerated() {
            guard let k = keys[action] else { continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(k.key), UInt32(k.modifiers), EventHotKeyID(signature: 0x434C_414E, id: UInt32(i)),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.insert(action) }
        }
        if failed != refused { refused = failed }
    }
}

extension Shortcut {
    init(_ e: NSEvent) {
        let flags: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        self.init(key: Int(e.keyCode), modifiers: flags.reduce(0) { e.modifierFlags.contains($1.0) ? $0 | $1.1 : $0 })
    }

    /// As in menus: ⌃⌥⇧⌘ and the key.
    var label: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1).joined() + keyName
    }

    private var keyName: String {
        if let i = Self.functionKeys.firstIndex(of: key) { return "F\(i + 1)" }
        let special = [kVK_Tab: "⇥", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Escape: "⎋", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                       kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟"]
        if key == kVK_Space { return String(localized: "Space") }
        return special[key] ?? typed ?? "#\(key)"
    }

    /// What the key types on the user's keyboard; with a Vietnamese or Japanese one, on the Latin one beside it.
    private var typed: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0, chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw in
            UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
        }
        let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        return status == noErr && !text.isEmpty ? text.uppercased() : nil
    }
}
