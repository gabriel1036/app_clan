import Carbon.HIToolbox

/// Global ⌃⌥1…⌃⌥9. ⌘1…⌘9 is left alone because many apps use it themselves.
enum HotKeys {
    private static var action: ((Int) -> Void)?
    private static var refs: [EventHotKeyRef?] = []

    static func register(_ handler: @escaping (Int) -> Void) {
        action = handler
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            HotKeys.action?(Int(id.id))
            return noErr
        }, 1, &type, nil, nil)
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, key) in keys.enumerated() {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: 0x434C_414E, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }
}
