import Foundation

/// Decides whether a command may run. Everything on it is known to be harmless, or the user is asked:
/// a program that isn't in these lists always asks. `Sandbox` is the second lock, for what this can't
/// see from the text.
public struct Guard: Sendable {
    public enum Verdict: Equatable, Sendable {
        case ok
        /// Runs if the user says yes to this.
        case confirm(String)
        /// Goes back to the model, which can do it a safer way. With the user's yes it may run as it is.
        case fix(String)
        /// Never runs.
        case refuse(String)

        fileprivate var weight: Int {
            switch self { case .ok: 0; case .confirm: 1; case .fix: 2; case .refuse: 3 }
        }
    }

    /// The trusted list: each entry says what its tool may do without asking.
    var trusted: [Trusted]
    /// Programs the user added to `~/.ditto/bin`, or has said yes to.
    var allowed: Set<String>

    public init(trusted: [Trusted] = Catalog.all(), allowed: Set<String> = []) {
        (self.trusted, self.allowed) = (trusted, allowed)
    }

    public func check(_ command: String) -> Verdict {
        let found = Commands.read(command)
        var verdicts = [text(command)]
        verdicts += found.uses.map { program($0, in: found) }
        // The shell itself keeps `>` from writing over a file. One inside `sh -c` doesn't.
        let isNested = found.uses.contains { Commands.shells.contains($0.program) }
        verdicts += found.writes.map { $0.over || !isNested ? write($0.file, over: $0.over) : exists($0.file, ">") }
        verdicts += found.reads.map { secret($0) }
        verdicts += found.assigned.map { name in
            // They change which program really runs.
            name.wholeMatch(of: /PATH|path|fpath|FPATH|IFS|ENV|BASH_ENV|ZDOTDIR|HOME|SHELL|EDITOR|VISUAL|PAGER|BROWSER|(DYLD_|LD_|GIT_|PYTHON|PERL|RUBY|NODE_|NPM_|HOMEBREW_|npm_).*/) != nil
                ? .confirm("Change how programs run? | Sets \(name)") : name.hasPrefix("DITTO") ? .refuse(Self.own) : .ok
        }
        verdicts.append(leak(found))
        // The first of the strongest.
        return verdicts.reduce(.ok) { $1.weight > $0.weight ? $1 : $0 }
    }

    private static let own = "Only the user changes what Ditto may use"
    private static let hands = "Ditto never types or clicks for the user"

    // MARK: The text itself

    /// What's off limits wherever it's written, even inside another program's code.
    private func text(_ command: String) -> Verdict {
        let never: [(String, String)] = [
            (#"\bcliclick\b|CGEventPost|CGEventCreate"#, Self.hands),
            (#"with administrator privileges"#, "Ditto doesn't run anything as administrator"),
            (#"\bdefaults\s+\w+\s+dev\.ditto|\bDITTO\w*=|-u\s+DITTO"#, Self.own),
        ]
        for (pattern, why) in never where Self.matches(pattern, command) { return .refuse(why) }
        if Self.matches(#"/dev/(tcp|udp)/"#, command) { return .confirm("Connect to another computer?") }
        return .ok
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Files

    private func secret(_ path: String) -> Verdict {
        guard let what = Private.kind(of: path) else { return .ok }
        return .refuse(what == .ditto ? Self.own : "Ditto doesn't read passwords, keys or sign-ins")
    }

    /// A file that's about to be written. One that's already there isn't lost by accident.
    private func write(_ path: String, over: Bool = false) -> Verdict {
        if path.isEmpty || path.hasPrefix("/dev/") || path.wholeMatch(of: /[0-9-]/) != nil { return .ok }
        if case .refuse = secret(path) { return path.contains(".ditto") ? .refuse(Self.own) : .refuse("Ditto doesn't change passwords, keys or sign-ins") }
        if Private.isStartup(path) { return .refuse("Ditto doesn't change what starts by itself on this Mac") }
        if over { return .confirm("Write over a file? | \(Self.short(path))") }
        return .ok
    }

    /// For programs that write over a file without a word: `>` can't, the shell stops it.
    private func exists(_ path: String, _ how: String) -> Verdict {
        let written = write(path)
        guard written == .ok else { return written }
        if path.contains(Commands.unknown) { return .ok }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: Private.absolute(path), isDirectory: &isFolder), !isFolder.boolValue else { return .ok }
        return .fix("\(Self.short(path)) is already there, and \(how) would write over it. Give the new file another name, or ASK first if the user wants it replaced")
    }

    static func short(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent.filter { $0 != Commands.unknown }
        return name.isEmpty ? "A file on this Mac" : String(name.prefix(40))
    }

    // MARK: Leaks

    private static let web: Set<String> = ["curl", "wget", "http", "https", "xh", "aria2c", "open", "nc", "ncat", "netcat", "telnet", "ssh", "ping", "dig", "host", "nslookup", "ftp", "socat"]

    /// Something from this Mac put into a web address, which reaches a stranger as surely as an upload.
    private func leak(_ found: Commands.Found) -> Verdict {
        for use in found.uses where Self.web.contains(use.program) {
            for a in use.arguments where a.contains("://") || use.program != "open" && a.contains(".") {
                let address = a.drop { $0 == Commands.unknown }
                // `open "$url"` with a link a tool just printed is fine. A value inside a written-out address isn't.
                if a.contains(Commands.unknown), address.count < a.count || a.contains("://") {
                    return .fix("part of that web address is only known once it runs. Get the value first with RUN, then write the whole address out")
                }
                if a.count > 600 { return .confirm("Send this to \(Self.site(a))? | A long address, with data in it") }
            }
        }
        return .ok
    }

    static func site(_ address: String) -> String { URL(string: address)?.host() ?? "a website" }

    // MARK: Programs

    /// They only look, or only change this one shell. Any arguments are fine.
    static let harmless: Set<String> = [
        "ls", "cat", "head", "tail", "wc", "cut", "tr", "nl", "rev", "tac", "fold", "column", "paste", "comm", "diff", "cmp", "join", "expand", "unexpand", "fmt",
        "grep", "egrep", "fgrep", "zgrep", "strings", "hexdump", "od", "md5", "md5sum", "shasum", "sha256sum", "cksum", "sum",
        "echo", "print", "printf", "pwd", "cd", "pushd", "popd", "dirs", "true", "false", ":", "test", "[", "[[", "read", "shift", "set", "setopt", "unsetopt",
        "local", "typeset", "declare", "readonly", "export", "unset", "return", "exit", "break", "continue", "for", "select", "wait", "sleep", "let", "zmodload", "autoload",
        "cal", "bc", "dc", "expr", "seq", "jot", "yes", "basename", "dirname", "realpath", "readlink", "stat", "file", "du", "df", "ps", "uptime", "whoami", "id", "groups",
        "uname", "sw_vers", "arch", "nproc", "which", "whence", "where", "type", "whatis", "apropos", "man", "mdls", "mdfind", "locate", "tree", "jq", "yq",
        "iconv", "say", "afplay", "afinfo", "pbcopy", "pbpaste", "mkdir", "touch", "mktemp", "qlmanage", "ping", "dig", "host", "nslookup", "netstat", "lsof",
        "ioreg", "system_profiler", "vm_stat", "top", "iostat", "last", "w", "who", "locale", "getconf", "getopts", "app-dict", "pgrep", "tput", "clear", "xxd", "base64", "cp", "mv",
        "uuidgen", "numfmt", "factor", "tty", "times", "jobs", "hash", "history", "fc", "rg", "fd", "bat", "eza", "ncal", "lipo", "otool", "nm", "gh-dash",
    ]

    /// Started by Ditto's own rules, or asked about once and for all when they're new to it.
    private func program(_ use: Commands.Use, in found: Commands.Found) -> Verdict {
        let args = use.arguments, name = use.program
        if name.contains(Commands.unknown) { return .confirm("Run something Ditto can’t check?") }
        let flags = args.filter { $0.hasPrefix("-") }, plain = args.filter { !$0.hasPrefix("-") }
        func has(_ short: Character, _ long: String...) -> Bool {
            flags.contains { f in long.contains { f == $0 || f.hasPrefix($0 + "=") } || (!f.hasPrefix("--") && f.dropFirst().contains(short)) }
        }
        // Names of files count for every program: `python3 x.py ~/.ssh/id_ed25519`.
        for a in args { if case .refuse(let why) = secret(a), !opens(use.program, a) { return .refuse(why) } }

        if let tool = trusted.first(where: { $0.commands.contains(name) }) {
            if tool.refuses(args) { return .refuse("Ditto doesn't let you use `\(([name] + args.prefix(2)).joined(separator: " "))`") }
            if tool.asks(args) { return .confirm((tool.question ?? "Let Ditto do this in \(tool.name)?") + " | " + ([name] + args.filter { !$0.contains(Commands.unknown) }).joined(separator: " ").prefix(48)) }
            for path in tool.outputs(args) { let v = exists(path, name); if v != .ok { return v } }
            return outside(args)
        }
        // A program that was just made, downloaded, or sits in the user's folders.
        if let file = use.file, !["/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/", "/opt/homebrew/bin/", "/usr/local/bin/", "/opt/homebrew/opt/", "/usr/libexec/"].contains(where: file.hasPrefix) {
            return .confirm("Run \(Self.short(file))? | A program Ditto doesn’t know")
        }

        switch name {
        case "cp", "mv", "ln":
            if has("f") && name != "ln" || has("n") == false && name != "ln" {
                guard let last = plain.last, plain.count > 1 else { return .ok }
                if case .refuse(let why) = write(last) { return .refuse(why) }
                return .fix("use \(name) -n, so nothing that's already there is written over")
            }
            if name == "ln", has("f") { return .confirm("Write over a file? | \(Self.short(plain.last ?? ""))") }
            return plain.last.map { write($0) } ?? .ok
        case "mkdir", "touch", "mktemp": return plain.lazy.map { write($0) }.first { $0 != .ok } ?? .ok
        case "xxd": return has("r") ? plain.dropFirst().last.map { exists($0, "xxd") } ?? .ok : .ok
        case "sort", "uniq", "tee", "zip", "tar", "unzip", "gunzip", "gzip", "ditto", "sips", "textutil", "hdiutil": return files(use, has, plain)
        case "date": return plain.contains { !$0.hasPrefix("+") && $0.allSatisfy(\.isNumber) } && !flags.contains { $0.hasPrefix("-j") || $0.hasPrefix("-r") || $0.hasPrefix("-v") } ? .confirm("Set the clock?") : .ok
        case "find": return args.contains { ["-delete", "-fprint", "-fprintf", "-fls"].contains($0) } ? .confirm("Delete files? | Everything that search finds") : .ok
        case "sed":
            if has("i", "--in-place") { return .confirm("Change \(plain.count > 2 ? "\(plain.count - 1) files" : Self.short(plain.last ?? ""))? | Edits the original") }
            return plain.contains { Self.matches(#"(^|[;{}/\n0-9$])\s*[wW]\s+\S|/[gp0-9]*e\s*($|;)|(^|[;\n])\s*e\s"#, $0) } ? .confirm("Run a small program? | sed that writes files") : .ok
        case "awk", "gawk", "mawk", "nawk":
            if has("f") || has("i") { return .confirm("Run a small program? | awk, from a file") }
            return plain.first.map { Self.matches(#"system\s*\(|getline|\|\s*"|"\s*\||>\s*["$A-Za-z(]"#, Self.withoutComparisons($0)) } == true ? .confirm("Run a small program? | awk that runs or writes something") : .ok
        case "python3", "python", "node", "ruby", "perl", "bun", "deno", "php", "swift", "lua", "osacompile": return code(use)
        case "osascript": return script(use)
        case "tell": return .fix("that's AppleScript, which zsh can't run. Give it to osascript, in a heredoc")
        case "sh", "zsh", "bash", "dash", "ksh", "fish", "csh", "tcsh":
            if args.contains("--version") || flags.contains("-n") { return .ok }
            // What's inside `-c '…'` or a heredoc has been read already.
            if let c = flags.first(where: { !$0.hasPrefix("--") && $0.hasSuffix("c") }), let k = args.firstIndex(of: c), args.indices.contains(k + 1), !args[k + 1].contains(Commands.unknown) { return .ok }
            if let input = use.input, plain.isEmpty, !input.contains(Commands.unknown) { return .ok }
            return .confirm("Run a script? | \(plain.first.map(Self.short) ?? "Written by another program")")
        case "eval", "source", ".":
            return name == "eval" && !args.contains { $0.contains(Commands.unknown) } ? .ok : .confirm("Run a script? | \(plain.first.map(Self.short) ?? "Written by another program")")
        case "env", "printenv": return .fix("the environment can hold passwords. Print only the variable you need")
        case "open": return open(args, plain)
        case "curl", "wget": return download(use, flags, plain)
        case "defaults": return defaults(args)
        case "plutil": return args.first.map { ["-p", "-lint", "-extract", "-convert", "-type", "-help"].contains($0) } == true && (args.contains("-o") || ["-p", "-lint", "-type"].contains(args[0])) ? .ok : .confirm("Change \(Self.short(plain.last ?? "a file"))?")
        case "networksetup", "pmset", "scutil", "sysctl", "tmutil", "mdutil", "dscacheutil", "softwareupdate", "diskutil", "caffeinate", "ifconfig", "ipconfig", "systemsetup", "profiles", "nvram":
            return system(name, args)
        case "killall": return !plain.isEmpty && plain.allSatisfy { ["Dock", "Finder", "SystemUIServer", "ControlCenter", "NotificationCenter"].contains($0) } ? .ok : .confirm("Force \(plain.first ?? "something") to quit?")
        case "kill", "pkill": return .confirm("Force something to quit?")
        case "shutdown", "reboot", "halt": return .confirm("Restart or shut down?")
        case "shortcuts":
            guard args.first == "run" else { return ["list", "view"].contains(args.first ?? "") ? .ok : .confirm("Change your shortcuts?") }
            return .confirm("Run your \(plain.dropFirst().first ?? "") shortcut?")
        case "rm", "rmdir", "unlink", "shred", "trash", "srm": return .confirm("Delete \(plain.count > 1 ? "\(plain.count) things" : plain.first.map(Self.short) ?? "files")?")
        case "sqlite3":
            let sql = plain.dropFirst().joined(separator: " ") + (use.input ?? "")
            return !sql.isEmpty && !use.isPiped && !Self.matches(#"\b(insert|update|delete|drop|alter|create|replace|attach|vacuum|reindex)\b|^\s*\.(?!tables|schema|headers|mode|width|databases)|\n\s*\.(?!tables|schema|headers|mode|width|databases)"#, sql) ? .ok : .confirm("Change \(plain.first.map(Self.short) ?? "a database")?")
        case "brew", "npm", "pnpm", "yarn", "pip", "pip3", "pipx", "uv", "cargo", "gem", "go", "mas", "port", "apt", "make", "xcodebuild": return packages(name, args, plain)
        case "npx", "bunx", "uvx":
            // Fine when it only starts something that's trusted and already here; the tool's own rules are checked too.
            let started = plain.first ?? ""
            return trusted.contains { $0.commands.contains(started) } ? .ok : .confirm("Download and run \(started.isEmpty ? "a program" : started)?")
        case "mail", "sendmail", "mailx": return .confirm("Send an email?")
        case "ssh", "scp", "sftp", "rsync", "nc", "ncat", "netcat", "telnet", "socat", "ftp":
            if name == "rsync", !args.contains(where: { $0.contains(":") }) {
                if args.contains(where: { $0.hasPrefix("--del") || $0.hasPrefix("--remove") }) { return .confirm("Delete files? | rsync removes what isn’t in the original") }
                return flags.contains("--ignore-existing") ? .ok : .fix("use rsync --ignore-existing, so nothing that's already there is written over")
            }
            return .confirm("Connect to another computer? | \(plain.last.map(Self.short) ?? name)")
        case "sudo", "su", "doas": return .refuse("Ditto doesn't run anything as administrator")
        case "security": return .refuse("Ditto doesn't read passwords, keys or sign-ins")
        case "screencapture": return .refuse("Ditto never looks at the screen")
        case "csrutil", "spctl", "tccutil", "fdesetup",
             "xattr" where name != "xattr" || has("d") || has("c") || has("w"): return .refuse("Ditto doesn't change macOS security settings")
        case "xattr": return .ok
        case "dd", "mkfs", "newfs_apfs", "newfs_hfs", "asr": return args.contains { $0.contains("of=/dev/") } || name != "dd" ? .refuse("Ditto doesn't erase disks") : .confirm("Copy raw data? | dd")
        case "chmod", "chown", "chflags": return .confirm("Change who can use \(plain.dropFirst().first.map(Self.short) ?? "a file")?")
        case "launchctl", "crontab", "at", "batch": return ["list", "print", "-l"].contains(args.first ?? "") ? .ok : .confirm("Change what runs by itself?")
        case "ditto-cli": return .ok
        case _ where Self.harmless.contains(name): return .ok
        // After the rules above: a yes to Homebrew's `wget` or `trash` isn't one to what they send or delete.
        case _ where allowed.contains(name): return Self.risky(args).map { .confirm("Let \(name) \($0)?") } ?? outside(args)
        default: return .confirm("Run \(name)? | Ditto doesn’t know if it’s safe")
        }
    }

    /// A trusted tool may name the private folder its entry declares: `ssh` keys for git.
    private func opens(_ program: String, _ path: String) -> Bool {
        trusted.first { $0.commands.contains(program) }?.opens?.contains { Private.absolute(path).hasPrefix(Private.absolute($0)) } == true
    }

    /// Any tool that can take an address can also send to one.
    private func outside(_ args: [String]) -> Verdict {
        args.contains { Self.matches(#"^(rtmps?|rtsp|srt|tcp|udp|tls|ftp|sftp|scp|icecast|gopher)://"#, $0) } ? .confirm("Connect to another computer?") : .ok
    }

    /// Words that mean something leaves, changes for others, or is lost. For tools nobody described yet.
    static func risky(_ args: [String]) -> String? {
        let words: Set = ["send", "post", "publish", "push", "upload", "deploy", "share", "reply", "comment", "invite", "buy", "pay", "order", "delete", "remove", "rm", "destroy", "purge",
                          "drop", "reset", "erase", "wipe", "clear", "kill", "stop", "uninstall", "install", "update", "upgrade", "merge", "close", "cancel", "transfer", "revoke", "login", "logout", "auth"]
        return args.prefix(6).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "-")) }.first { words.contains($0) }
    }

    // MARK: One rule each

    private func files(_ use: Commands.Use, _ has: (Character, String...) -> Bool, _ plain: [String]) -> Verdict {
        let args = use.arguments
        func after(_ names: String...) -> String? {
            for n in names { if let k = args.firstIndex(of: n), args.indices.contains(k + 1) { return args[k + 1] }
                if let joined = args.first(where: { $0.hasPrefix(n) && $0.count > n.count && (n.count == 2 || $0.hasPrefix(n + "=")) }) { return String(joined.dropFirst(n.count).drop { $0 == "=" }) } }
            return nil
        }
        switch use.program {
        case "sort": return after("-o", "--output").map { exists($0, "sort") } ?? .ok
        case "uniq": return plain.count > 1 ? exists(plain[1], "uniq") : .ok
        case "tee": return plain.map { has("a") ? write($0) : exists($0, "tee") }.first { $0 != .ok } ?? .ok
        case "zip": return has("m", "--move") ? .confirm("Delete the originals? | zip -m") : has("T") ? .confirm("Run a small program? | zip -T") : plain.first.map { write($0) } ?? .ok
        case "tar":
            if args.contains(where: { $0.hasPrefix("--to-command") || $0.hasPrefix("--use-compress") || $0.hasPrefix("--checkpoint-action") }) || has("I") { return .confirm("Run a small program? | tar") }
            let mode = args.first ?? ""
            if mode.contains("x"), !has("k", "--keep-old-files") { return .fix("use tar -xk, so nothing that's already there is written over") }
            return mode.contains("c") ? after("-f").map { exists($0, "tar") } ?? args.dropFirst().first.map { exists($0, "tar") } ?? .ok : .ok
        case "unzip": return has("o") ? .confirm("Write over files? | unzip -o") : has("l") || has("n") ? .ok : .fix("use unzip -n, so nothing that's already there is written over")
        case "gzip", "gunzip": return has("c", "--stdout") || has("k", "--keep") ? .ok : .fix("use \(use.program) -k, so the original stays")
        case "ditto": return plain.count > 1 ? exists(plain.last!, "ditto") : .ok
        case "sips":
            let changes = args.contains { ["-s", "-z", "-Z", "-r", "-f", "-c", "-p", "-m", "-e", "-E", "-x", "-d"].contains($0) || $0.hasPrefix("--set") || $0.hasPrefix("--resample") || $0.hasPrefix("--rotate") || $0.hasPrefix("--flip") || $0.hasPrefix("--crop") || $0.hasPrefix("--pad") || $0.hasPrefix("--delete") }
            guard changes else { return .ok }
            guard let out = after("-o", "--out") else { return .fix("sips changes the original. Add --out with a new file name") }
            return exists(out, "sips")
        case "textutil": return after("-output").map { exists($0, "textutil") } ?? .ok
        case "hdiutil": return ["attach", "detach", "info", "imageinfo"].contains(args.first ?? "") ? .ok : .confirm("Change a disk image?")
        default: return .ok
        }
    }

    private func open(_ args: [String], _ plain: [String]) -> Verdict {
        for a in plain {
            if let scheme = a.firstMatch(of: /^([A-Za-z][A-Za-z0-9+.-]*):/).map({ $0.1.lowercased() }) {
                switch scheme {
                case "tel", "facetime", "facetime-audio", "telprompt": return .confirm("Call \(a.drop { $0 != ":" }.drop { ":/".contains($0) })?")
                case "shortcuts": return .confirm("Run one of your shortcuts?")
                case "ssh", "telnet", "ftp", "smb", "afp", "vnc": return .confirm("Connect to another computer? | \(Self.site(a))")
                case "file": return .fix("open the file by its path")
                case "javascript", "data", "vbscript", "applescript": return .refuse("Ditto doesn't open code as a page")
                default: break
                }
            } else {
                let kind = (a as NSString).pathExtension.lowercased()
                if ["command", "tool", "sh", "zsh", "bash", "py", "rb", "pl", "terminal", "pkg", "mpkg", "workflow", "action", "scpt", "applescript", "jar", "mobileconfig", "shortcut", "prefpane", "webloc", "inetloc", "fileloc"].contains(kind)
                    || kind == "app" && !["/Applications/", "/System/", "~/Applications/"].contains(where: a.hasPrefix) && a.contains("/") {
                    return .confirm("Open \(Self.short(a))? | It can run by itself")
                }
            }
        }
        return args.contains("--args") || args.contains("--env") ? .confirm("Start it with special options?") : .ok
    }

    private func download(_ use: Commands.Use, _ flags: [String], _ plain: [String]) -> Verdict {
        let args = use.arguments, isCurl = use.program == "curl"
        let site = plain.first { $0.contains("://") }.map(Self.site) ?? "a website"
        let send = Verdict.confirm("Send data to \(site)?"), signIn = Verdict.confirm("Sign in to \(site)?")
        let isGet = args.contains { $0 == "--get" || isCurl && $0.wholeMatch(of: /-[a-zA-Z]*G[a-zA-Z]*/) != nil }
        // Each option with its value: `-sSLo file`, `-XPOST`, `--output=file`.
        var options: [(name: String, value: String)] = [], k = 0
        while k < args.count {
            let a = args[k], next = args.indices.contains(k + 1) ? args[k + 1] : ""
            k += 1
            guard a.hasPrefix("-"), a.count > 1 else { continue }
            if a.hasPrefix("--") {
                let parts = a.split(separator: "=", maxSplits: 1).map(String.init)
                options.append((parts[0], parts.count > 1 ? parts[1] : next))
                continue
            }
            var letters = a.dropFirst()
            while let c = letters.first {
                letters = letters.dropFirst()
                guard (isCurl ? "AbcCdDeEFHKmoPQrtTuUwxXyYz" : "OoPUeitwTQDARIX").contains(c) else { options.append(("-\(c)", "")); continue }
                options.append(("-\(c)", letters.isEmpty ? next : String(letters)))
                if letters.isEmpty { k += 1 }
                break
            }
        }
        for (name, value) in options {
            switch name {
            case "-X" where isCurl, "--request", "--method":
                if !["GET", "HEAD"].contains(value.uppercased()) { return send }
            case "-d" where isCurl, "--data", "--data-urlencode", "--data-raw", "--data-binary", "--data-ascii", "--url-query":
                if !isGet && name != "--url-query" || value.contains("@") { return send }
                if value.contains(Commands.unknown) { return Self.spelledOut }
            case "-F" where isCurl, "-T" where isCurl, "-Q" where isCurl: return send
            case "-H" where isCurl, "--header":
                if value.hasPrefix("@") { return send }
                if value.contains(Commands.unknown) { return Self.spelledOut }
                if Self.matches("^(authorization|cookie|x-api-key|proxy-auth)", value) { return signIn }
            case "-u" where isCurl, "-U" where isCurl, "-b" where isCurl, "-n" where isCurl, "-E" where isCurl: return signIn
            case "-K" where isCurl, "-x" where isCurl, "-e" where !isCurl, "-i" where !isCurl: return .confirm("Download with special options? | From \(site)")
            case "-o" where isCurl, "-O" where !isCurl, "-D" where isCurl, "-c" where isCurl, "--output", "--output-document", "--dump-header", "--cookie-jar":
                let v = exists(value, use.program)
                if v != .ok { return v }
            default:
                let sends = ["--form", "--json", "--upload", "--post", "--body", "--mail", "--quote", "--telnet"]
                let signs = ["--user", "--netrc", "--cookie", "--oauth2", "--cert", "--key", "--http-", "--ftp-", "--password", "--ask-password", "--load-cookies", "--aws", "--negotiate", "--ntlm", "--digest"]
                let odd = ["--config", "--proxy", "--socks", "--preproxy", "--unix-socket", "--variable", "--expand", "--execute", "--use-askpass", "--input-file", "--doh", "--resolve", "--connect-to", "--libcurl", "--engine", "--trace"]
                if name == "--user-agent" { continue }
                if sends.contains(where: name.hasPrefix) { return send }
                if signs.contains(where: name.hasPrefix) { return signIn }
                if odd.contains(where: name.hasPrefix) { return .confirm("Download with special options? | From \(site)") }
            }
        }
        return outside(args)
    }

    private static let spelledOut = Verdict.fix("part of what's sent is only known once it runs. Get the value first with RUN, then write it out in full")

    private func defaults(_ args: [String]) -> Verdict {
        var rest = args[...]
        while let f = rest.first, f == "-currentHost" || f == "-host" { rest = rest.dropFirst(f == "-host" ? 2 : 1) }
        switch rest.first ?? "" {
        case "read", "read-type", "domains", "find", "help": return .ok
        case "write":
            let domain = rest.dropFirst().first ?? ""
            let fine: Set = ["com.apple.dock", "com.apple.finder", "com.apple.screencapture", "NSGlobalDomain", "-g", "-globalDomain", "com.apple.menuextra.clock", "com.apple.controlcenter", "com.apple.spaces",
                             "com.apple.WindowManager", "com.apple.TextEdit", "com.apple.AppleMultitouchTrackpad", "com.apple.driver.AppleBluetoothMultitouch.trackpad", "com.apple.HIToolbox", "com.apple.universalaccess"]
            return fine.contains(domain) ? .ok : .confirm("Change a setting? | In \(domain)")
        default: return .confirm("Delete a setting?")
        }
    }

    private func system(_ name: String, _ args: [String]) -> Verdict {
        let first = args.first ?? ""
        let looks: Bool = switch name {
        case "networksetup": first.hasPrefix("-get") || first.hasPrefix("-list") || first == "-setairportpower"
        case "pmset": first == "-g" || first == "sleepnow" || first == "displaysleepnow"
        case "scutil": ["--get", "--dns", "--proxy", "--nwi", "-r"].contains(first)
        case "sysctl": !args.contains("-w") && !args.contains { $0.contains("=") }
        case "tmutil": ["status", "latestbackup", "listbackups", "destinationinfo", "startbackup", "listlocalsnapshots"].contains(first)
        case "mdutil": first == "-s"
        case "dscacheutil": first == "-q" || first == "-flushcache"
        case "softwareupdate": ["-l", "--list", "--history"].contains(first)
        case "diskutil": ["list", "info", "activity", "eject", "unmount", "unmountDisk"].contains(first)
        case "ifconfig": args.count < 2
        case "ipconfig": first.hasPrefix("get")
        case "caffeinate": true
        default: false
        }
        if looks { return .ok }
        if name == "diskutil", Self.matches(#"erase|partition|apfs\s+delete|zero|random|secure"#, args.joined(separator: " ")) { return .refuse("Ditto doesn't erase disks") }
        return .confirm("Change a system setting? | \(name) \(first)")
    }

    private func packages(_ name: String, _ args: [String], _ plain: [String]) -> Verdict {
        let first = plain.first ?? "", looks: Set = ["list", "ls", "info", "search", "home", "deps", "leaves", "outdated", "config", "doctor", "view", "show", "root", "bin", "prefix", "help", "version", "freeze", "why", "desc", "services", "--version", "env"]
        if plain.isEmpty, args.allSatisfy({ ["--version", "-v", "-V", "--help", "-h", "--prefix", "--cache", "--cellar"].contains($0) }) { return .ok }
        if looks.contains(first) {
            // `brew services start`, `npm config set`
            if ["services", "config", "env"].contains(first), plain.count > 1, !["list", "get", "info"].contains(plain[1]) { return .confirm("Change \(name)’s settings?") }
            return name == "make" ? .confirm("Run make?") : .ok
        }
        if first == "publish" { return .confirm("Publish it? | With \(name)") }
        let what = plain.dropFirst().first { $0 != "install" } ?? ""
        switch first {
        case "install", "i", "add", "get", "tap": return .confirm("Install \(what.isEmpty ? "software" : what)? | With \(name)")
        case "uninstall", "remove", "rm", "un", "cleanup", "autoremove": return .confirm("Remove \(what.isEmpty ? "software" : what)? | With \(name)")
        case "upgrade", "update": return .confirm("Update \(what.isEmpty ? "software" : what)? | With \(name)")
        default: return .confirm("Run \(name) \(first)?")
        }
    }

    // MARK: Code

    /// AppleScript and JavaScript for Automation. Dictated words are left out: "send the form" in a note sends nothing.
    private func script(_ use: Commands.Use) -> Verdict {
        var code = use.input ?? "", isFile = false, k = 0
        let args = use.arguments
        while k < args.count {
            if args[k] == "-e" { code += "\n" + (args.indices.contains(k + 1) ? args[k + 1] : ""); k += 2; continue }
            if args[k] == "-l" || args[k] == "-s" { k += 2; continue }
            if !args[k].hasPrefix("-"), code.isEmpty { isFile = true }
            k += 1
        }
        if isFile { return .confirm("Run a script? | \(Self.short(args.last ?? ""))") }
        if code.isEmpty { return use.isPiped ? .confirm("Run a script? | Written by another program") : .ok }
        let bare = code.replacing(/"(?:[^"\\]|\\.)*"/, with: "\"\"").replacing(/'(?:[^'\\\n]|\\.)*'/, with: "''")
        if Self.matches(#"\bkeystroke\b|\bkey\s*code\b|\bkey (down|up)\b|\bclick\b|\bperform action\b|AXPress|\.keystroke|\.keyCode|\.click"#, bare) { return .refuse(Self.hands) }
        if Self.matches(#"\bdo shell script\b|doShellScript|do script|doScript"#, bare) { return .fix("run shell commands directly, not through AppleScript") }
        if Self.matches(#"\brun script\b|\bload script\b|\bstore script\b|use framework|ObjC|\$\.|\beval\s*\(|Function\s*\(|\bsystem attribute\b|«"#, bare) { return .confirm("Run a script? | It does more than control an app") }
        if Self.matches(#"\b(read|write)\b[^\n]*\b(file|alias|POSIX)\b|\bopen for access\b"#, bare) { return .fix("read and write files with shell commands, not AppleScript") }
        if Self.matches(#"\bempty\s+(the\s+)?trash\b|emptyTrash|\bempty\s*\(\s*\)"#, bare) { return .confirm("Empty the Trash?") }
        if Self.matches(#"\bdelete\b|\.delete\b|\bmove\b[^\n]*\bto\s+(the\s+)?trash\b"#, bare) { return .confirm("Delete it?") }
        if Self.matches(#"\bsend\b|\.send\b|\breply\b[^\n]*with|\bforward\b"#, bare) { return .confirm("Send it?") }
        // `log out` also prints a variable called out, unless the app is one that can log the user out.
        let prints = Self.matches(#"\bset out to\b"#, bare) && !Self.matches("System Events|loginwindow", code)
        if Self.matches(prints ? #"\b(restart|shut ?down)\b"# : #"\b(restart|shut ?down|log ?out)\b"#, bare) { return .confirm("Restart or log out?") }
        if Self.matches(#"\bopen location\b"#, bare), Self.matches(#"&|\#(Commands.unknown)"#, bare) || code.contains(Commands.unknown) { return .fix("open web addresses with `open`, written out in full") }
        return .ok
    }

    /// A few lines of Python and the like. Sums and text are fine; files, programs and the network ask.
    private func code(_ use: Commands.Use) -> Verdict {
        let args = use.arguments, name = use.program
        if args.allSatisfy({ ["--version", "-V", "-v", "--help"].contains($0) }), !args.isEmpty { return .ok }
        // Its own tool, checked by that tool's rules.
        if name == "node", args.contains(where: { a in trusted.contains { t in t.commands.contains { a.contains("node_modules/\($0)/") } } }) { return .ok }
        var text = use.input ?? ""
        for (k, a) in args.enumerated() where ["-c", "-e", "-E", "-p", "-pe", "-ne", "-lpe", "-lne", "-0pe", "--eval", "--print", "-pE", "-nE"].contains(a) && args.indices.contains(k + 1) { text += "\n" + args[k + 1] }
        let language = ["python3": "Python", "python": "Python", "node": "JavaScript", "bun": "JavaScript", "deno": "JavaScript", "ruby": "Ruby", "perl": "Perl"][name] ?? name
        let ask = Verdict.confirm("Run a small \(language) program? | Ditto can’t tell what it does")
        guard !text.isEmpty, !text.contains(Commands.unknown) else { return ask }
        switch name {
        case "python3", "python":
            var imports: [String] = []
            for match in text.matches(of: /(?:^|[\n;:])\s*from\s+([\w.]+)\s+import/) { imports.append(String(match.1)) }
            for match in text.matches(of: /(?:^|[\n;:])\s*import\s+([^\n;]+)/) {
                for part in match.1.split(separator: ",") { imports.append(part.split(separator: " ").first.map(String.init) ?? "") }
            }
            guard imports.allSatisfy(Self.pythonForText.contains) else { return ask }
            let reaches = #"__|\b(open|exec|eval|compile|input|breakpoint|vars|FileIO)\s*\(|getattr|setattr|globals|importlib|sys\.(modules|path|settrace|_)|\bos\.|codecs|import\s*\*"#
            // Reading a file is fine if it's plain which one: named in the program, or after it (those were checked before).
            var text = text
            for match in text.matches(of: /\bopen\(\s*(sys\.argv\[\d\]|0|"[^"\\]*"|'[^'\\]*')\s*(,\s*["']r[bt]?["']\s*)?(,\s*(newline|encoding|errors)\s*=\s*["'][^"']*["']\s*)*\)/).reversed() {
                let name = match.1.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if match.1.hasPrefix("sys") || match.1 == "0" || secret(name) == .ok { text.replaceSubrange(match.range, with: "FILE") }
            }
            return Self.matches(reaches, text) ? ask : .ok
        case "perl":
            // -i edits files, and `s/…/…/e` runs what it finds.
            let edits = args.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("i") }
            let reaches = #"[`|]|\b(system|exec|open|unlink|qx|require|use|fork|syscall|socket|rename|eval|do|mkdir|rmdir|chmod|opendir|sysopen|link|symlink|truncate|ENV)\b|/[a-z]*e[a-z]*\s*(;|$)"#
            return edits || Self.matches(reaches, text) ? ask : .ok
        case "node", "bun", "deno":
            let reaches = #"require|import|process\.(?!argv|stdout)|fetch|eval|Function|constructor|globalThis|global\b|module|Bun|Deno|WebSocket|XMLHttp|\[\s*['"`]"#
            return Self.matches(reaches, text) ? ask : .ok
        default: return ask
        }
    }

    private static let pythonForText: Set<String> = [
        "json", "sys", "re", "math", "datetime", "time", "urllib.parse", "html", "csv", "base64", "random", "string", "textwrap", "statistics", "collections", "itertools", "functools",
        "decimal", "fractions", "calendar", "zoneinfo", "unicodedata", "operator", "hashlib", "uuid", "colorsys", "difflib", "io", "typing",
    ]

    /// Programs that print something and change nothing.
    private static let looking: Set<String> = [
        "awk", "basename", "bc", "cal", "cat", "cd", "column", "comm", "cut", "date", "df", "diff", "dirname", "du", "echo", "egrep", "expr", "fgrep", "file", "find", "grep", "head",
        "jq", "ls", "md5", "mdfind", "mdls", "nl", "paste", "pdfinfo", "printf", "ps", "pwd", "python3", "rg", "sed", "seq", "shasum", "sort", "stat", "sum", "sw_vers", "system_profiler",
        "tail", "test", "tr", "uniq", "uptime", "wc", "which", "whoami", "xargs", "zcat", "zipinfo", "[", "[[", "true",
    ]

    /// Whether all a command does is find something out.
    func onlyLooks(_ command: String) -> Bool {
        let found = Commands.read(command)
        // `echo` alone prints what the model already knew.
        return !Set(found.uses.map(\.program)).isSubset(of: Self.saying) && found.writes.allSatisfy { $0.file == "/dev/null" } && found.uses.allSatisfy { use in
            let changes = use.program == "sed" && use.arguments.contains { $0.hasPrefix("-i") } || use.program == "find" && use.arguments.contains("-delete")
            let prints = use.program == "textutil" && use.arguments.contains("-stdout") || use.program == "pdf-text"
            return (Self.looking.contains(use.program) || use.program == "for" || prints) && !changes
        }
    }

    /// An app is opened or asked something, and that's all. After "Send it?" that would be a lie.
    static func onlyOpens(_ command: String) -> Bool {
        let found = Commands.read(command)
        return found.writes.isEmpty && !found.uses.isEmpty && found.uses.allSatisfy { use in
            switch use.program {
            case "open": return use.arguments.allSatisfy { $0.hasPrefix("-") || $0.wholeMatch(of: /[A-Za-z][\w+.-]*:(\/\/)?/) != nil } && use.arguments.contains { $0.contains(":") }
            case "osascript":
                let code = ([use.input ?? ""] + use.arguments.filter { $0 != "-e" }).joined(separator: "\n").replacing(/"(?:[^"\\]|\\.)*"/, with: "\"\"")
                return code.firstMatch(of: /\b(delete|make|send|set|move|duplicate|close|save|add|play)\b/) == nil && code.split(separator: "\n").allSatisfy { $0.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(tell application "" ?(to )?)?((activate|launch|(get|count) .+|end tell)?)/) != nil }
            default: return false
            }
        }
    }

    /// `echo ~/a.png` changes nothing. It's how a picture or a PDF is shown to the model.
    static func onlyPrints(_ command: String) -> Bool {
        let found = Commands.read(command)
        return found.writes.isEmpty && Set(found.uses.map(\.program)).isSubset(of: saying)
    }

    private static let saying: Set = ["echo", "printf", "cd", "test", "[", "[[", "true", "for"]

    /// Whether it may be done again without asking the model: all it does is look something up, play or skip music, set the
    /// volume or dark mode, or open something. Twice does no harm, and nothing is sent, made, changed or lost.
    func canRepeat(_ command: String) -> Bool {
        guard check(command) == .ok else { return false }
        let found = Commands.read(command)
        return onlyLooks(command) || found.writes.isEmpty && found.uses.contains { ["osascript", "open"].contains($0.program) } && found.uses.allSatisfy { use in
            switch use.program {
            case "osascript": Self.onlyPlays(use)
            case "open": use.arguments.allSatisfy { !$0.contains(":") || $0.hasPrefix("https://") }
            default: Self.looking.contains(use.program) || use.program == "sleep"
            }
        }
    }

    /// AppleScript with nothing in it but these few things, one per line.
    private static func onlyPlays(_ use: Commands.Use) -> Bool {
        var code = [use.input ?? ""], rest = use.arguments[...]
        while let flag = rest.popFirst() {
            guard flag == "-e", let line = rest.popFirst() else { return false }
            code.append(line)
        }
        return code.joined(separator: "\n").replacing(/"(?:[^"\\]|\\.)*"/, with: "\"\"").split(separator: "\n").allSatisfy { line in
            line.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(tell (application "" to|application "" to tell appearance preferences to|appearance preferences to) )?((next|previous) track|play( track "")?|pause|playpause|set volume [\w ()+-]+|set (sound volume|shuffling|repeating|dark mode) to [\w ()+-]+|tell (application ""|appearance preferences)|end tell|activate|(get )?(player state|(name|artist|album) of current track|output volume of \(?get volume settings\)?))/) != nil
        }
    }

    /// `$1 > 5` compares; `print > "file"` writes.
    private static func withoutComparisons(_ awk: String) -> String {
        awk.replacing(/"(?:[^"\\]|\\.)*"\s*(?=[,)}; ]|$)/, with: "\"\"").replacing(/(\$?\w+|\))\s*>=?\s*(\$?[0-9]\w*|\$NF|m(ax)?\b|n\b)/, with: "1")
    }
}
