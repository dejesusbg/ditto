import Foundation

/// A tool on the trusted list: one folder in `tools/`, with `tool.json` (how to install it, set it up and
/// what's off limits) and `notes.md` (how to use it well, for the model). Added by pull request.
public struct Trusted: Codable, Sendable, Equatable, Identifiable {
    /// One thing to do before the tool works. Without a title it's done silently. A step whose
    /// check already passes is skipped, so the same steps also bring back a lost connection.
    public struct Step: Codable, Sendable, Equatable {
        public var title: String?
        public var line: String?
        public var button: String?
        /// In small letters under the line: what it means for the user, like what else it opens up and how to turn it off.
        public var note: String?
        /// A command Ditto runs when the button is pressed.
        public var run: String?
        /// A command that needs the user (a sign-in): it opens in Terminal.
        public var terminal: String?
        /// Exits with 0 once the step is done.
        public var check: String?
    }

    public struct Choice: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        /// Succeeds when the user already works this way, so there's no need to ask.
        public var likely: String?
        /// What the model should know once it's chosen.
        public var tell: String?
        public var steps: [Step]
    }

    public struct Setup: Codable, Sendable, Equatable {
        public var question: String?
        public var choices: [Choice]?
        public var steps: [Step]?
    }

    public struct Install: Codable, Sendable, Equatable {
        public var brew: String?
        /// With its exact version ("tool@1.2.3"): anyone can publish anything on npm, so a new version
        /// only reaches people after somebody has looked at it.
        public var npm: String?
        /// The day that version was tried, like "2026-12-22". What it depends on is installed as it was then.
        public var date: String?
    }

    /// Something people would say that needs this tool, which also tests the entry: `ditto-cli tools test`.
    public struct Example: Codable, Sendable, Equatable {
        /// `{folder}` is the test's own folder.
        public var say: String
        /// What has to be in the command: every one of these. "a|b" takes either.
        public var expect: [String]
        /// Ditto asks before that command runs.
        public var asks: Bool?
        /// What the tool prints. In the test a stand-in takes its place, and nothing real happens.
        public var prints: String?
        /// Made-up files in `{folder}`. A name that ends in / is a folder.
        public var files: [String]?
        /// The app that's in front.
        public var front: String?

        public init(say: String, expect: [String], asks: Bool? = nil, prints: String? = nil, files: [String]? = nil, front: String? = nil) {
            (self.say, self.expect, self.asks, self.prints, self.files, self.front) = (say, expect, asks, prints, files, front)
        }

        private func isMet(by command: String) -> Bool {
            expect.allSatisfy { $0.split(separator: "|").contains { command.localizedCaseInsensitiveContains($0) } }
        }

        /// What's wrong, or nil. `calls`: how the tool was run. `asked`: the commands Ditto asked about.
        public func problem(calls: [String], asked: [String]) -> String? {
            let ran = calls.contains(where: isMet), did = asked.contains(where: isMet)
            if asks == true { return did ? nil : ran ? "it ran without asking" : "it never got to that command" }
            return ran ? nil : did ? "it asked first" : "it never got to that command"
        }
    }

    /// The folder's name, which is also what the model calls it.
    public var id = ""
    public var name: String
    public var commands: [String]
    public var about: String
    public var website: String
    public var license: String
    /// Words in a request that point to it.
    public var words: [String]
    /// nil when the entry brings its own program, in its `bin` folder.
    public var install: Install?
    /// Set when the service itself doesn't support the tool: what the user should know first.
    public var unofficial: String?
    public var setup: Setup?
    /// What the model may never run: a subcommand ("auth login"), a flag ("--exec"), text anywhere in an
    /// argument ("*%pipe%"), or "" for the bare command.
    public var refuse: [String]?
    /// The subcommands that only look, or change nothing that matters: any other asks first. Without this
    /// key everything goes ahead, so it's for tools that can't send, publish or delete.
    public var runs: [String]?
    /// What asks even so: a flag ("--force"), or a subcommand with one ("branch -D").
    public var asks: [String]?
    /// The question, when it asks: "Change this on GitHub?"
    public var question: String?
    /// Flags before the subcommand that take a value, so `-C folder push` is read as a push.
    public var values: [String]?
    /// Where its output goes, if it writes over a file that's there: flags, or "last" for the last argument.
    public var writes: [String]?
    /// Private folders it needs, which stay closed to every other command: "~/.ssh".
    public var opens: [String]?
    /// What changes a file in place: subcommands that name it right after, or a pattern for an option. The original goes to the Trash first,
    /// so it's never lost and "undo that" works.
    public var edits: [String]?
    /// Its own settings for when Ditto runs it, like not updating itself.
    public var env: [String: String]?
    /// How much it downloads, when that's a lot: "230 MB".
    public var download: String?
    public var examples: [Example]?
    public var notes = ""

    private enum CodingKeys: String, CodingKey { case name, commands, about, website, license, words, install, unofficial, setup, refuse, runs, asks, question, values, writes, opens, edits, env, download, examples }

    public func refuses(_ arguments: [String]) -> Bool {
        // `--port 9222 connect`: a flag may or may not take the word after it, so it's read both ways.
        var rest = arguments[...]
        while rest.first?.hasPrefix("-") == true { rest = rest.dropFirst(rest.first!.contains("=") ? 1 : 2) }
        let readings = [arguments, Array(rest)].map { $0.filter { !$0.hasPrefix("-") } }
        return (refuse ?? []).contains { rule in
            if rule.isEmpty { return arguments.isEmpty }
            if rule.hasPrefix("*") { return arguments.contains { $0.contains(rule.dropFirst()) } }
            if let pattern = Self.pattern(rule) { return arguments.contains { $0.wholeMatch(of: pattern) != nil } }
            if rule.hasPrefix("-") { return arguments.contains { $0 == rule || $0.hasPrefix(rule + "=") } }
            let words = rule.split(separator: " ").map(String.init)
            return readings.contains { $0.starts(with: words) }
        }
    }

    /// "/-+if[0-9]*/" is a pattern for a whole argument, in capitals or not. For programs that know the same option by several names.
    static func pattern(_ rule: String) -> Regex<AnyRegexOutput>? {
        guard rule.count > 2, rule.hasPrefix("/"), rule.hasSuffix("/") else { return nil }
        return try? Regex(String(rule.dropFirst().dropLast())).ignoresCase()
    }

    /// Whether the user is asked before this runs.
    func asks(_ arguments: [String]) -> Bool {
        if arguments.isEmpty || arguments.last == "--help" || arguments == ["--version"] { return false }
        var rest = arguments[...]
        while let flag = rest.first, flag.hasPrefix("-") { rest = rest.dropFirst(values?.contains(flag) == true ? 2 : 1) }
        let words = rest.filter { !$0.hasPrefix("-") }
        // A flag that takes a value but isn't in `values` could hide the subcommand: look for it one word later too.
        let readings = [words, words.dropFirst().map(\.self), arguments.first?.hasPrefix("-") == true ? words.dropFirst(2).map(\.self) : []]
        func has(_ flag: String) -> Bool {
            arguments.contains { $0 == flag || $0.hasPrefix(flag + "=") || flag.count == 2 && !$0.hasPrefix("--") && $0.hasPrefix("-") && $0.contains(flag.last!) }
        }
        let excepted = (asks ?? []).contains { rule in
            let parts = rule.split(separator: " ").map(String.init)
            let subcommand = parts.filter { !$0.hasPrefix("-") }
            return (arguments.first?.hasPrefix("-") == true ? readings : [words]).contains { $0.starts(with: subcommand) } && parts.filter { $0.hasPrefix("-") }.allSatisfy(has)
        }
        guard let runs else { return excepted }
        return excepted || !runs.contains { rule in
            let parts = rule.split(separator: " ").map(String.init)
            return words.starts(with: parts.filter { !$0.hasPrefix("-") }) && parts.filter { $0.hasPrefix("-") }.allSatisfy(arguments.contains)
        }
    }

    /// The files this would change in place, as they're written.
    func edited(_ arguments: [String]) -> [String] {
        // A pattern is about an option, and then it's every file. The ones that aren't there are values of other options.
        if (edits ?? []).contains(where: { rule in Self.pattern(rule).map { p in arguments.contains { $0.wholeMatch(of: p) != nil } } ?? false }) {
            return arguments.filter { !$0.hasPrefix("-") }
        }
        let rest = arguments.drop { $0.hasPrefix("-") }
        guard let verb = rest.first, edits?.contains(verb) == true else { return [] }
        return Array(rest.dropFirst().filter { !$0.hasPrefix("-") }.prefix(1))
    }

    /// The files this would write.
    func outputs(_ arguments: [String]) -> [String] {
        (writes ?? []).flatMap { rule -> [String] in
            if rule == "last" { return arguments.count > 1 ? [arguments.last!.replacing(/^[A-Za-z0-9]+:(?=[~\/.])/, with: "")] : [] }
            return arguments.enumerated().compactMap { k, a in
                a == rule ? (arguments.indices.contains(k + 1) ? arguments[k + 1] : nil) : a.hasPrefix(rule + "=") ? String(a.dropFirst(rule.count + 1)) : nil
            }
        }
    }

    /// The command that installs it with what this Mac has, and where it comes from. nil = no Homebrew or npm for it.
    public func installer(in path: String) -> (command: String, from: String)? {
        if let brew = install?.brew, Shell.find("brew", in: path) != nil {
            let tap = brew.split(separator: "/")
            guard tap.count == 3 else { return ("brew install \(brew)", "Homebrew") }
            // Homebrew loads formulas from other people's taps only once they're trusted. Only this one is.
            return ("{ brew help trust >/dev/null 2>&1 && brew trust --formula \(brew); brew install \(brew); }", "\(tap[0])’s Homebrew tap")
        }
        // Its packages can't run anything while they're being installed.
        if let npm = install?.npm, let date = install?.date, Shell.find("npm", in: path) != nil { return ("npm install -g --ignore-scripts --before=\(date) \(npm)", "npm") }
        return nil
    }
}

public enum Catalog {
    public struct Problem: LocalizedError, Equatable {
        public var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// The list that came with Ditto: inside the app, or the repo's own folder during development.
    public static let folder: URL = {
        if let bundled = Ditto.app?.appending(path: "Contents/Resources/tools") { return bundled }
        #if DEBUG
        return URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../tools").standardizedFileURL
        #else
        // A release build outside the app: start it from the repo.
        return URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "tools")
        #endif
    }()

    /// The list, plus entries being tried out in `~/.ditto/tools/<name>/`, which win. A broken one is left out.
    public static func all(_ folders: [URL] = [Toolbox.home.appending(path: "tools"), folder]) -> [Trusted] {
        var seen = Set<String>()
        return folders.flatMap(entries).compactMap { try? read($0) }.filter { seen.insert($0.id).inserted }.sorted { $0.id < $1.id }
    }

    /// Where the programs are that come with an entry.
    public static func programs() -> [String] {
        [Toolbox.home.appending(path: "tools"), folder].flatMap(entries).map { $0.appending(path: "bin").path }.filter { FileManager.default.fileExists(atPath: $0) }
    }

    public static func entries(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.appending(path: "tool.json").path) }
    }

    /// What an entry needs on top of that to be on everybody's list.
    public static func check(_ folder: URL) throws -> Trusted {
        let tool = try read(folder), examples = tool.examples ?? []
        guard (2...6).contains(examples.count) else { throw Problem("\(tool.id): tool.json needs 2 to 6 \"examples\", things people would say that need this tool") }
        // A rule that can't match anything keeps nobody safe.
        for rule in (tool.refuse ?? []) + (tool.asks ?? []) + (tool.runs ?? []) where !rule.hasPrefix("*") && Trusted.pattern(rule) == nil {
            guard rule.split(separator: " ").count <= 4, rule.wholeMatch(of: /[A-Za-z0-9 :_.@\/+=-]*/) != nil, !rule.hasSuffix(".") else { throw Problem("\(tool.id): “\(rule)” isn't a subcommand or a flag, like \"auth login\" or \"--exec\"") }
        }
        for e in examples {
            guard (6...200).contains(e.say.count) else { throw Problem("\(tool.id): “\(e.say)” has to be 6 to 200 characters, the way people say it") }
            guard !e.expect.isEmpty, e.expect.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { throw Problem("\(tool.id): “\(e.say)” needs \"expect\", what has to be in the command") }
            guard (e.files ?? []).allSatisfy({ !$0.dropLast().contains("/") && !["", ".", "..", "/", "./"].contains($0) && !$0.hasPrefix("..") }) else { throw Problem("\(tool.id): “\(e.say)”: files are plain names, and a folder's ends in /") }
        }
        return tool
    }

    /// Reads one entry, and says exactly what's wrong with it if it can't be trusted to work.
    public static func read(_ folder: URL) throws -> Trusted {
        let id = folder.lastPathComponent
        func check(_ fine: Bool, _ why: String) throws { if !fine { throw Problem("\(id): \(why)") } }
        try check(id.wholeMatch(of: /[a-z0-9][a-z0-9._-]*/) != nil, "the folder's name takes only a-z, 0-9, dots and dashes")
        let data = try Data(contentsOf: folder.appending(path: "tool.json"))
        // A misspelled key would otherwise be ignored, and a "refuse" that's ignored is dangerous.
        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let known: Set = ["name", "commands", "about", "website", "license", "words", "install", "unofficial", "setup", "refuse", "runs", "asks", "question", "values", "writes", "opens", "edits", "env", "download", "examples"]
            let unknown = raw.keys.filter { !known.contains($0) }.sorted()
            try check(unknown.isEmpty, "tool.json has keys Ditto doesn't know: \(unknown.joined(separator: ", "))")
        }
        var tool: Trusted
        do { tool = try JSONDecoder().decode(Trusted.self, from: data) } catch DecodingError.keyNotFound(let key, _) {
            throw Problem("\(id): tool.json needs \"\(key.stringValue)\"")
        } catch { throw Problem("\(id): tool.json can't be read (\(error.localizedDescription))") }
        tool.id = id
        tool.notes = (try? String(contentsOf: folder.appending(path: "notes.md"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        try check(!tool.name.isEmpty && !tool.license.isEmpty, "name and license can't be empty")
        try check(((tool.refuse ?? []) + (tool.edits ?? [])).allSatisfy { !$0.hasPrefix("/") || Trusted.pattern($0) != nil }, "a pattern in \"refuse\" or \"edits\" can't be read")
        try check((tool.download ?? "1 MB").wholeMatch(of: /[0-9.]+ [MG]B(, [0-9.]+ [MG]B on disk)?/) != nil, "download is a size, like \"230 MB\" or \"230 MB, 700 MB on disk\"")
        try check((10...110).contains(tool.about.count), "about takes 10 to 110 characters")
        try check(tool.website.hasPrefix("https://") && URL(string: tool.website) != nil, "website has to be an https address")
        try check(!tool.commands.isEmpty && tool.commands.allSatisfy { $0.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil }, "commands are the names typed in a terminal")
        try check(!tool.words.isEmpty && tool.words.allSatisfy { $0.wholeMatch(of: /[a-z0-9]+/) != nil }, "words are single, lowercase words")
        try check((20...5000).contains(tool.notes.count), "notes.md takes 20 to 5000 characters")
        if let install = tool.install { try check(install.brew != nil || install.npm != nil, "install needs brew or npm") } else {
            try check(tool.commands.allSatisfy { FileManager.default.isExecutableFile(atPath: folder.appending(path: "bin/\($0)").path) },
                      "tool.json needs \"install\", or each command as a program in the entry's bin folder")
        }
        try check(tool.install?.brew.map { $0.wholeMatch(of: /[a-z0-9@+._-]+(\/[a-z0-9._-]+\/[a-z0-9@+._-]+)?/) != nil } ?? true, "install.brew is a formula's name")
        if let npm = tool.install?.npm {
            try check(npm.wholeMatch(of: /(@[a-z0-9._-]+\/)?[a-z0-9._-]+@[0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9.]+)?/) != nil, "install.npm is a package with its exact version, like tool@1.2.3")
            try check(tool.install?.date?.wholeMatch(of: /20[0-9]{2}-[01][0-9]-[0-3][0-9]/) != nil, "install.npm needs \"date\", the day that version was tried, like 2026-12-22")
        }

        try check((tool.question?.count ?? 0) <= 36 && tool.question?.hasSuffix("?") != false, "question takes at most 36 characters and ends with a question mark")
        try check((tool.opens ?? []).allSatisfy { $0.hasPrefix("~/.") || $0.hasPrefix("~/Library/") }, "opens takes folders in the user's home, like ~/.ssh")
        try check((tool.values ?? []).allSatisfy { $0.hasPrefix("-") }, "values are flags")
        // Its own only: `PATH` or `DYLD_…` would change what runs.
        let own = tool.commands.map { $0.uppercased().filter { $0.isLetter || $0.isNumber } + "_" }
        try check((tool.env ?? [:]).allSatisfy { name, value in own.contains(where: name.hasPrefix) && name.wholeMatch(of: /[A-Z0-9_]+/) != nil && !value.contains("\n") }, "env takes the tool's own settings, which start with its name, like \(own[0])…")

        guard let setup = tool.setup else { return tool }
        try check((setup.choices == nil) != (setup.steps == nil), "setup takes either choices or steps")
        if let choices = setup.choices {
            try check((2...3).contains(choices.count) && setup.question?.isEmpty == false, "a setup with choices needs a question and 2 or 3 of them")
            try check(Set(choices.map(\.id)).count == choices.count && choices.allSatisfy { $0.id.wholeMatch(of: /[a-z0-9-]+/) != nil }, "each choice needs its own id")
        }
        for step in setup.steps ?? setup.choices!.flatMap(\.steps) {
            try check((step.run == nil) != (step.terminal == nil), "each step does one thing: run or terminal")
            guard let title = step.title else {
                try check(step.run != nil && step.button == nil && step.line == nil, "a step without a title is silent: only run and check")
                continue
            }
            try check(title.count <= 36 && (1...110).contains(step.line?.count ?? 0) && (1...26).contains(step.button?.count ?? 0),
                      "“\(title)”: at most 36 characters for the title, 110 for the line, 26 for the button")
            try check(step.check?.isEmpty == false, "“\(title)” needs a check, or Ditto can't tell when it's done")
        }
        return tool
    }
}
