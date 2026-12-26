import Foundation

/// Runs one command in zsh and returns what it printed.
public struct Shell: Sendable {
    public struct Output: Sendable, Equatable {
        public var code: Int32
        public var text: String
        public var timedOut = false
        public var ok: Bool { code == 0 && !timedOut }
    }

    /// The user's own PATH, so Ditto finds the same tools their terminal does.
    public var path: String
    public var folder: URL
    public var timeout: TimeInterval

    /// What trusted tools want set while they run.
    var settings: [String: String] = [:]

    public init(path: String, folder: URL = FileManager.default.homeDirectoryForCurrentUser, timeout: TimeInterval = 1800) {
        self.path = path
        self.folder = folder
        self.timeout = timeout
    }

    /// `sandbox` keeps private files closed. `replaces` lets `>` write over a file that's already there.
    func run(_ command: String, limit: Int = 6000, sandbox: Sandbox?, replaces: Bool) async throws -> Output {
        // `*.pdf` is also `HOTEL.PDF`, as in Finder.
        var zsh = ["-f", "-o", "nocaseglob"]
        if !replaces { zsh += ["-C", "-o", "appendcreate"] }
        zsh = Self.zsh(zsh, command)
        return try await start(sandbox == nil ? "/bin/zsh" : "/usr/bin/sandbox-exec", sandbox.map { ["-p", $0.profile, "/bin/zsh"] + zsh } ?? zsh, limit: limit)
    }

    /// `Process` takes accented letters apart in what it hands over ("í" arrives as "i" and an accent), and then `grep categoría`
    /// finds nothing. So a first zsh gets them spelled out in bytes, and starts the real one.
    private static func zsh(_ options: [String], _ command: String) -> [String] {
        guard command.utf8.contains(where: { $0 > 127 }) else { return options + ["-c", command] }
        let bytes = command.utf8.map { b in
            b > 127 ? "\\x" + String(b, radix: 16) : b == UInt8(ascii: "'") || b == UInt8(ascii: "\\") ? "\\" + String(UnicodeScalar(b)) : String(UnicodeScalar(b))
        }
        return ["-f", "-c", "exec /bin/zsh \(options.joined(separator: " ")) -c $'\(bytes.joined())'"]
    }

    /// Ditto's own commands and the ones in a tool's setup: as they are.
    public func run(_ command: String, limit: Int = 6000) async throws -> Output {
        try await start("/bin/zsh", Self.zsh(["-f"], command), limit: limit)
    }

    private func start(_ program: String, _ arguments: [String], limit: Int) async throws -> Output {
        // Output goes to a file, not a pipe: a command that leaves something running in the
        // background would otherwise keep the pipe open and never "end".
        let file = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }

        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = Self.environment(path: path, settings)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle

        let box = ProcessBox(process)
        let timer = Task { [timeout] in
            try await Task.sleep(for: .seconds(timeout))
            box.stop(timedOut: true)
        }
        defer { timer.cancel() }
        let code = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int32, Error>) in
                process.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try process.run(); box.started() } catch {
                    process.terminationHandler = nil
                    c.resume(throwing: error)
                }
            }
        } onCancel: { box.stop(timedOut: false) }
        try Task.checkCancellation()
        let data = (try? Data(contentsOf: file)) ?? Data()
        return Output(code: code, text: Self.clip(String(decoding: data, as: UTF8.self), limit), timedOut: box.timedOut)
    }

    /// What zsh says about a command it can't read, like a quote that's never closed. Runs nothing.
    func syntaxError(in command: String) async -> String? {
        var quick = self
        quick.timeout = 5
        guard let out = try? await quick.run("/bin/zsh -f -n -c " + Self.quote(command), limit: 200), out.code == 1 else { return nil }
        return out.text.replacingOccurrences(of: "zsh:1: ", with: "")
    }

    /// The first of these that isn't a program, or anything else zsh knows.
    func unknown(_ uses: [Commands.Use]) async -> String? {
        let names = uses.filter { $0.file == nil && !$0.program.contains(Commands.unknown) }.map { Self.quote($0.program) }
        guard !names.isEmpty, let out = try? await run("whence -w -- " + names.joined(separator: " ")), out.code == 1 else { return nil }
        return out.text.split(separator: "\n").first { $0.hasSuffix(": none") }.map { String($0.dropLast(6)) }
    }

    /// The files a command deletes by name, as they are right now, and what's in the folders among them. nil = that's only decided as it runs, like in a loop.
    func deletes(_ command: String) async -> [String]? {
        let uses = Commands.uses(in: command)
        guard let k = uses.firstIndex(where: { ["rm", "trash", "rmdir", "unlink"].contains($0.program) }) else { return [] }
        let words = uses[k...].filter { ["rm", "trash", "rmdir", "unlink"].contains($0.program) }.flatMap { $0.isFed ? [String(Commands.unknown)] : $0.arguments.filter { !$0.hasPrefix("-") } }
        let into = uses[..<k].last { $0.program == "cd" }?.arguments.last
        guard !words.isEmpty, !(words + [into ?? ""]).contains(where: { $0.contains(Commands.unknown) }) else { return nil }
        // Only `*`, `?`, `[a]`, `{a,b}` and `~` still mean something: every other sign is just a letter.
        func plain(_ word: String) -> String {
            word.map { $0.isLetter || $0.isNumber || "*?[]{},~/._-".contains($0) ? String($0) : $0 == "\n" ? "$'\\n'" : "\\\($0)" }.joined()
        }
        var quick = self
        quick.timeout = 3
        // Each with what's in it, when it's a folder: `name/how many/first/second/third`.
        let list = ##"print -rn -- "${${f%/}:t}"; [[ -d $f && ! -L $f && $f != *.app ]] && { in=($f/**/*(ND.Y1000)); print -rn -- "/${#in}"; for i in ${in[1,3]}; do print -rn -- "/${i:t}"; done }; print -rn -- $'\0'"##
        guard let out = try? await quick.run("setopt nullglob; \(into.map { "cd -- \(plain($0)) && " } ?? "")for f in \(words.map(plain).joined(separator: " ")); do \(list); done", limit: 200_000), out.ok else { return nil }
        return out.text.split(separator: "\0").map {
            let parts = $0.split(separator: "/").map(String.init), count = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
            guard count > 0 else { return parts.first ?? "" }
            return parts[0] + " (" + (count > 3 ? "\(count == 1000 ? "1,000 or more" : "\(count)") files inside" : "with " + parts.dropFirst(2).sorted().joined(separator: ", ")) + ")"
        }
    }

    /// The same for AppleScript, and only when every app in it is one of `apps`: macOS asks the user where the others are.
    func scriptError(in command: String, apps: [String]) async -> String? {
        for use in Commands.uses(in: command) where use.program == "osascript" && use.file == nil {
            let words = use.arguments + [use.input ?? ""]
            guard use.input != nil || use.arguments.contains("-e"), !words.contains(where: { $0.contains(Commands.unknown) }),
                  words.flatMap({ $0.matches(of: /(?i)\bapp(?:lication)?\s*\(?"([^"]*)"/).map { String($0.1) } }).allSatisfy(apps.contains) else { continue }
            var quick = self
            quick.timeout = 5
            let compiled = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).scpt")
            defer { try? FileManager.default.removeItem(at: compiled) }
            // Only the script and its language: `-o` or a file's name after them would be for `osascript`, and `osacompile` writes there.
            var script: [String] = [], rest = use.arguments[...]
            while let flag = rest.first, ["-e", "-l"].contains(flag), rest.count > 1 {
                script += rest.prefix(2)
                rest = rest.dropFirst(2)
            }
            let check = (["/usr/bin/osacompile", "-o", compiled.path] + script).map(Self.quote).joined(separator: " ")
            if let out = try? await quick.run(check + " <<< " + Self.quote(use.input ?? ""), limit: 300), out.code == 1 { return out.text }
        }
        return nil
    }

    public static func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func environment(path: String, _ more: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment.merging(more) { $1 }
        env["PATH"] = path
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["NO_COLOR"] = "1"
        env["DITTO"] = "1"  // so `ditto-cli` knows when a request runs it
        // Set when Ditto is started from inside a Claude Code session; the child must not inherit it.
        for key in env.keys where key.hasPrefix("CLAUDE") { env[key] = nil }
        return env
    }

    /// Where a command is, if this Mac has it.
    public static func find(_ command: String, in path: String) -> String? {
        path.split(separator: ":").map { "\($0)/\(command)" }.first(where: FileManager.default.isExecutableFile)
    }

    /// Runs a command where the user can see it and type: a small script, opened in Terminal.
    @discardableResult
    public static func openInTerminal(_ command: String, named name: String) -> Bool {
        guard let file = terminalScript(command, named: name) else { return false }
        let open = Process()
        open.executableURL = URL(filePath: "/usr/bin/open")
        open.arguments = [file.path]
        return (try? open.run()) != nil
    }

    static func terminalScript(_ command: String, named name: String) -> URL? {
        let file = Toolbox.home.appending(path: "session/\(name).command")
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/zsh -li\nexport PATH=\"$PATH:$HOME/.local/bin\"\n\(command)\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            return file
        } catch { return nil }
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > limit else { return t }
        return t.prefix(limit * 2 / 3) + "\n[… \(t.count - limit) characters cut …]\n" + t.suffix(limit / 3)
    }

    /// PATH as a login shell sets it (an app started from Finder gets almost nothing).
    public static func loginPath() async -> String {
        let fallback = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let probe = Shell(path: fallback, timeout: 8)
        let out = try? await probe.run("/bin/zsh -li +m -c 'print -r -- \"DITTO_PATH=$PATH\"' 2>/dev/null")
        let found = out?.text.components(separatedBy: .newlines).last { $0.hasPrefix("DITTO_PATH=") }?.dropFirst(11)
        var parts = (found.map(String.init) ?? fallback).split(separator: ":").map(String.init)
        for extra in ["\(home)/.local/bin", "/opt/homebrew/bin"] where !parts.contains(extra) { parts.append(extra) }
        // Ditto's own `ditto-cli`. Last, because "Ditto" beside it would hide macOS's `ditto`.
        if let own = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().path { parts.append(own) }
        parts += Catalog.programs()
        return (["\(Toolbox.home.path)/bin"] + parts).joined(separator: ":")
    }
}

/// Stops a process and everything it started (Foundation gives each child its own group).
final class ProcessBox: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var _timedOut = false
    /// Stopped in the moment before it began.
    private var isUnwanted = false
    var timedOut: Bool { lock.withLock { _timedOut } }

    init(_ process: Process) { self.process = process }

    func stop(timedOut: Bool) {
        lock.withLock {
            guard process.isRunning else { isUnwanted = true; return }
            _timedOut = timedOut
            let pid = process.processIdentifier
            if getpgid(pid) == pid { kill(-pid, SIGTERM) } else { process.terminate() }
        }
    }

    func started() { if lock.withLock({ isUnwanted }) { stop(timedOut: false) } }
}
