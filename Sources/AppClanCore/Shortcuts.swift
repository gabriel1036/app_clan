import Carbon.HIToolbox

/// A key with its modifiers, both as Carbon numbers them.
public struct Shortcut: Hashable {
    public let key: Int, modifiers: Int
    public init(key: Int, modifiers: Int) { (self.key, self.modifiers) = (key, modifiers) }

    /// Keys that nobody types text with may stand alone. For any other key ⇧ is not enough, or the
    /// letter could no longer be typed.
    public var isAllowed: Bool { modifiers & (controlKey | optionKey | cmdKey) != 0 || Self.functionKeys.contains(key) }

    public static let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                      kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
}

/// The keys of App Clan's actions. Only what differs from the standard keys is stored.
public struct Shortcuts: Equatable {
    public enum Action: Hashable, CaseIterable {
        case next, previous, search
        /// The icon at this place in the list, from 0.
        case app(Int)

        public static let allCases: [Action] = [.next, .previous, .search] + (0..<9).map(app)
        var name: String {
            switch self {
            case .next: "next"
            case .previous: "previous"
            case .search: "search"
            case .app(let i): "app\(i + 1)"
            }
        }
    }

    /// ⌃⌥, as ⌘1…⌘9 and ⌃Tab are used by many apps themselves, and ⌃⌥← and ⌃⌥→ by window managers.
    static let standard: [Action: Shortcut] = {
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        var all: [Action: Shortcut] = [.next: Shortcut(key: kVK_Tab, modifiers: controlKey | optionKey),
                                       .previous: Shortcut(key: kVK_Tab, modifiers: controlKey | optionKey | shiftKey),
                                       .search: Shortcut(key: kVK_ANSI_F, modifiers: controlKey | optionKey)]
        for (i, key) in digits.enumerated() { all[.app(i)] = Shortcut(key: key, modifiers: controlKey | optionKey) }
        return all
    }()

    /// By the name of the action: key and modifiers, or nothing for an action without a shortcut.
    /// A property list, as it is kept in the user defaults.
    public private(set) var changes: [String: [Int]]
    public init(changes: [String: [Int]] = [:]) { self.changes = changes }

    public subscript(_ action: Action) -> Shortcut? {
        get {
            guard let own = changes[action.name] else { return Self.standard[action] }
            return own.count == 2 ? Shortcut(key: own[0], modifiers: own[1]) : nil
        }
        set { changes[action.name] = newValue == Self.standard[action] ? nil : newValue.map { [$0.key, $0.modifiers] } ?? [] }
    }

    public func action(for shortcut: Shortcut) -> Action? { Action.allCases.first { self[$0] == shortcut } }
}
