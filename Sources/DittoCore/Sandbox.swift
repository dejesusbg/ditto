import Foundation

/// Files that no command may read or change, whatever the user asked for: keys, passwords and sign-ins,
/// what macOS starts by itself, and Ditto's own settings.
enum Private {
    enum Kind { case secret, ditto }

    /// Folders and files in the user's home.
    static let secrets = [
        ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".config/gcloud", ".config/gh", ".config/op", ".config/hub", ".docker", ".netrc", ".git-credentials", ".config/git/credentials", ".npmrc", ".pypirc", ".cargo/credentials.toml",
        ".gem/credentials", ".terraform.d", ".vault-token", ".password-store", ".pgpass", ".my.cnf", ".zsh_history", ".bash_history", ".zsh_sessions", ".python_history", ".node_repl_history", ".psql_history",
        ".claude", ".claude.json", ".codex", ".gemini", ".antigravity", "Library/Keychains", "Library/Cookies", "Library/Application Support/1Password", "Library/Group Containers/2BUA8C4S2C.com.1password",
        "Library/Application Support/Bitwarden", "Library/Containers/com.apple.Safari/Data/Library/Cookies", "Library/Application Support/com.apple.TCC", "Library/Messages/Attachments/.keys",
    ]
    /// Names that hold secrets wherever they are, like a browser's cookies or a project's `.env`.
    static let names = #"/(\.env(\.[^/]*)?|id_(rsa|dsa|ecdsa|ed25519)[^/]*|Cookies|Login Data[^/]*|Cookies\.binarycookies|cookies\.sqlite[^/]*|key[34]\.db|logins\.json|[^/]*\.(pem|p12|pfx|kdbx|keychain-db))$"#
    /// What runs by itself: a line added there outlives the request.
    static let startup = [".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout", ".bashrc", ".bash_profile", ".bash_login", ".profile", ".config/fish", "Library/LaunchAgents", "Library/LaunchDaemons", "Library/Services", "Library/Scripts"]

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path

    /// `~/x`, `x` and `./a/../x`, as one path from the root.
    static func absolute(_ path: String) -> String {
        var p = path
        if p == "~" || p.hasPrefix("~/") { p = home + p.dropFirst() } else if !p.hasPrefix("/") { p = home + "/" + p }
        return (p as NSString).standardizingPath
    }

    static func kind(of path: String) -> Kind? {
        // `--file=~/.ssh/x` and `@~/.ssh/x` name it too.
        var bare = path[...]
        if let k = bare.firstIndex(of: "="), bare.hasPrefix("-") { bare = bare[bare.index(after: k)...] }
        while let c = bare.first, "@<>".contains(c) { bare = bare.dropFirst() }
        guard bare.contains("/") || bare.hasPrefix(".") || bare.hasPrefix("id_"), !bare.contains("://"), bare.count < 1024 else { return nil }
        let full = absolute(String(bare)), low = full.lowercased()
        if inside(low, Toolbox.home.path.lowercased()) || inside(low, "\(home)/.ditto".lowercased()) { return .ditto }
        if secrets.contains(where: { inside(low, "\(home)/\($0)".lowercased()) }) { return .secret }
        return Guard.matches(names, full) && !full.hasSuffix(".example") && !full.hasSuffix(".pub") ? .secret : nil
    }

    static func isStartup(_ path: String) -> Bool {
        let low = absolute(path).lowercased()
        return startup.contains { inside(low, "\(home)/\($0)".lowercased()) } || low.hasPrefix("/library/launch") || low.hasPrefix("/etc/")
    }

    private static func inside(_ path: String, _ folder: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }
}

/// macOS's own sandbox around a command, so private files stay closed even to a program that
/// was let through: `Guard` reads the text, this holds whatever the text turns out to do.
struct Sandbox: Sendable, Equatable {
    /// Private folders this command may use, because a trusted tool in it says it needs them.
    var opens: [String] = []

    /// `DITTO_ONLY_WRITES` names the one folder in the user's home that commands may write to, for trying things
    /// out: a test that goes astray can't touch anyone's real files.
    private static let only = ProcessInfo.processInfo.environment["DITTO_ONLY_WRITES"]

    /// Says so when what a command printed is this sandbox at work, and not macOS asking for a permission.
    static func stopped(_ text: String) -> Bool {
        text.split(separator: "\n").contains { line in
            guard line.lowercased().contains("operation not permitted") else { return false }
            return line.matches(of: /(?:~|\/)[^:'"\n]*/).contains { Private.kind(of: String($0.0).trimmingCharacters(in: .whitespaces)) != nil || Private.isStartup(String($0.0)) }
                || line.contains(": security")
        }
    }

    /// macOS doesn't let one sandbox start another, and these bring their own. They always ask first.
    static let outside: Set<String> = ["brew", "swift", "xcodebuild", "make", "ditto-cli"]

    /// nil = this command runs without one.
    init?(for command: String, trusted: [Trusted], allowed: Set<String>) {
        let programs = Set(Commands.uses(in: command).map(\.program))
        if !programs.isEmpty, programs.subtracting(Guard.harmless).isSubset(of: Self.outside), !programs.isDisjoint(with: Self.outside) { return nil }
        opens = trusted.filter { !programs.isDisjoint(with: $0.commands) }.flatMap { $0.opens ?? [] }
        // Something the user said yes to signs in its own way, and only it is there to read what it opens.
        if !programs.isDisjoint(with: allowed) { opens += Private.secrets.map { "~/" + $0 } }
    }

    var profile: String {
        let open = Set(opens.map { Private.absolute($0) })
        func quoted(_ path: String) -> String { "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let closed = Private.secrets.map { Private.absolute("~/" + $0) }.filter { s in !open.contains { s == $0 || s.hasPrefix($0 + "/") } }
        let frozen = Private.startup.map { Private.absolute("~/" + $0) } + [Self.real(Toolbox.home.path), Private.absolute("~/.ditto"), Bundle.main.bundlePath]
        return """
        (version 1)
        (allow default)
        \(closed.isEmpty ? "" : "(deny file-read-data file-write* " + closed.map { "(subpath \(quoted(Self.real($0))))" }.joined(separator: " ") + ")")
        (deny file-read-data file-write* (regex #"\(Private.names)"))
        (deny file-write* \(Set(frozen).sorted().map { "(subpath \(quoted($0)))" }.joined(separator: " ")))
        \(Self.only.map { "(deny file-write* (subpath \(quoted(Private.absolute("~"))))) (allow file-write* (subpath \(quoted(Self.real($0)))))" } ?? "")
        \(opens.isEmpty ? #"(deny process-exec* (literal "/usr/bin/security"))"# : "")
        (allow process-exec* (with no-sandbox) (literal "/bin/ps") (literal "/usr/bin/top") (literal "/usr/bin/osascript") (literal "/usr/bin/shortcuts"))
        """
    }

    /// The sandbox compares real paths: `/tmp` is `/private/tmp` to it.
    static func real(_ path: String) -> String {
        guard let r = realpath(path, nil) else { return path }
        defer { free(r) }
        return String(cString: r)
    }
}
