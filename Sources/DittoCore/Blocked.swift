import Foundation

/// macOS refused a command something that only the user can allow, in System Settings.
public enum Blocked: Equatable, Sendable {
    /// "Ditto wants to control Notes" was answered with a no.
    case app(String?)
    /// Desktop, Documents, Downloads or an external disk.
    case folder
    /// What only Full Disk Access opens: Messages, Mail, Safari's history, the Trash.
    case fullDisk
    /// Changing another app, which is what App Management opens.
    case otherApps

    public init?(_ out: Shell.Output) {
        let lines = out.text.split(separator: "\n").map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }
        // Ditto's own sandbox says it with the same words. No setting opens that.
        if Sandbox.stopped(out.text) { return nil }
        let found = lines.compactMap(Self.init(line:))
        // A search that worked may still have skipped a folder. `sqlite3 … | head` "works" with nothing but the error.
        guard let first = found.first, !out.ok || found.count == lines.count else { return nil }
        self = first
    }

    private init?(line: String) {
        let small = line.lowercased()
        if let match = line.firstMatch(of: /[Nn]ot authori[sz]ed to send Apple events to ([^.\n]+)/) {
            self = .app(String(match.1))
        } else if line.contains("-1743") {
            self = .app(nil)
        } else if small.contains("authorization denied") {  // how SQLite says it
            self = .fullDisk
        } else if line.contains("App Management") || small.contains("operation not permitted") && line.contains(".app/Contents/") {
            self = .otherApps
        } else if small.contains("operation not permitted") {
            self = line.contains("/Library/") || line.contains("/.Trash") ? .fullDisk : .folder
        } else { return nil }
    }
}
