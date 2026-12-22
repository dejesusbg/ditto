/// The key that's held to talk. Only keys that macOS reports to every app without a permission.
public enum TalkKey: String, CaseIterable, Sendable {
    case fn, command = "right-command", option = "right-option"

    /// As it's called in a sentence: "Hold right ⌥ and speak".
    public var name: String {
        switch self {
        case .fn: "fn"
        case .command: "right ⌘"
        case .option: "right ⌥"
        }
    }

    /// Beside a button.
    public var symbol: String {
        switch self {
        case .fn: "fn"
        case .command: "⌘"
        case .option: "⌥"
        }
    }

    /// Where it is on a Mac's keyboard.
    public var place: String { self == .fn ? "bottom left" : "right side" }
}
