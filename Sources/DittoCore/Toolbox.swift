import AppKit

/// What this Mac can do without a screen: the command-line tools the user installed or added, and
/// the apps that take AppleScript. macOS's own commands aren't listed; the model knows those.
public struct Toolbox: Sendable {
    public struct Tool: Sendable, Equatable {
        public var name: String
        public var about: String
        public init(name: String, about: String) { self.name = name; self.about = about }
    }

    public struct App: Sendable, Equatable {
        public var name: String
        public var url: URL
        public var dictionary: URL?
        public init(name: String, url: URL, dictionary: URL?) { self.name = name; self.url = url; self.dictionary = dictionary }
    }

    public var tools: [Tool]
    public var apps: [App]
    /// The trusted list, whether installed or not.
    public var trusted: [Trusted]
    /// The ids of those this Mac has.
    public var installed: Set<String>
    /// Commands the user put in `~/.ditto/bin` or wrote notes about. Theirs, so Ditto doesn't ask about them.
    public var own: Set<String>

    public init(tools: [Tool], apps: [App], trusted: [Trusted] = [], installed: Set<String> = [], own: Set<String> = []) {
        self.tools = tools; self.apps = apps; self.trusted = trusted; self.installed = installed; self.own = own
    }

    /// `~/.ditto`: your own tools in `bin/`, notes about any tool in `tools/<name>.md`, and entries for
    /// the trusted list you're trying out in `tools/<name>/`. `DITTO_HOME` puts it elsewhere.
    public static let home = ProcessInfo.processInfo.environment["DITTO_HOME"].map { URL(filePath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ditto")

    /// Deletes everything Ditto keeps. Tools and notes the user put there are theirs: they go to the Trash.
    public static func removeAll(_ home: URL = home, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        for name in ["bin", "tools"] {
            let folder = home.appending(path: name)
            if !list(folder).isEmpty { try trash(folder) }
        }
        if FileManager.default.fileExists(atPath: home.path) { try FileManager.default.removeItem(at: home) }
    }

    // MARK: Finding them

    /// The apps the user has open, which say how they like to work.
    public static func open() -> [String] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName).sorted()
    }

    public static func scan(path: String) -> Toolbox {
        var seen = Set<String>()
        let own = custom()
        let trusted = Catalog.all()
        let installed = trusted.filter { $0.commands.contains { Shell.find($0, in: path) != nil } }
        // The list's own words about a tool are better than its package's.
        let listed = Set(trusted.flatMap(\.commands))
        let found = own + installed.map { tool in
            Tool(name: tool.commands.first { Shell.find($0, in: path) != nil } ?? tool.commands[0], about: tool.about)
        } + (brew() + npm() + loose()).filter { !listed.contains($0.name) }
        return Toolbox(tools: found.filter { !$0.name.contains("mcp") && $0.name != "ditto-cli" && seen.insert($0.name).inserted }, apps: scriptableApps(),
                       trusted: trusted, installed: Set(installed.map(\.id)), own: Set(own.map(\.name)))
    }

    // MARK: The trusted list

    /// By its folder's name, its own name or its command.
    public func trusted(_ name: String) -> Trusted? {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: " .`\"'")).lowercased()
        return trusted.first { $0.id == name } ?? trusted.first { $0.name.lowercased() == name || $0.commands.contains(name) }
    }

    public var missing: [Trusted] { trusted.filter { !installed.contains($0.id) } }

    private static func list(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private static func custom() -> [Tool] {
        let bins = list(home.appending(path: "bin")).map(\.lastPathComponent)
        let notes = list(home.appending(path: "tools")).filter { $0.pathExtension == "md" }
        return bins.map { Tool(name: $0, about: "added by the user") }
            + notes.map { Tool(name: $0.deletingPathExtension().lastPathComponent, about: "the user wrote notes about it") }
    }

    /// Homebrew formulas the user asked for (not their dependencies), with Homebrew's own description.
    private static func brew() -> [Tool] {
        var tools: [Tool] = []
        for cellar in ["/opt/homebrew/Cellar", "/usr/local/Cellar"] {
            for formula in list(URL(filePath: cellar)) {
                guard let version = list(formula).last,
                      json(version.appending(path: "INSTALL_RECEIPT.json"))?["installed_on_request"] as? Bool == true else { continue }
                let name = formula.lastPathComponent
                let bins = list(version.appending(path: "bin")).map(\.lastPathComponent)
                guard let main = bins.first(where: { $0 == name }) ?? bins.min(by: { $0.count < $1.count }) else { continue }
                let ruby = (try? String(contentsOf: version.appending(path: ".brew/\(name).rb"), encoding: .utf8)) ?? ""
                let desc = ruby.firstMatch(of: /desc "([^"]+)"/).map { String($0.1) } ?? name
                tools.append(Tool(name: main, about: desc))
            }
        }
        return tools
    }

    private static func npm() -> [Tool] {
        var tools: [Tool] = []
        for root in ["/opt/homebrew/lib/node_modules", "/usr/local/lib/node_modules"] {
            let top = list(URL(filePath: root))
            let packages = top.flatMap { $0.lastPathComponent.hasPrefix("@") ? list($0) : [$0] }
            for package in packages where !["npm", "corepack"].contains(package.lastPathComponent) {
                guard let info = json(package.appending(path: "package.json")) else { continue }
                let about = (info["description"] as? String).map { String($0.prefix(140)) } ?? ""
                if let bins = info["bin"] as? [String: String] {
                    if let name = bins.keys.sorted().first(where: { $0.contains("cli") }) ?? bins.keys.sorted().first {
                        tools.append(Tool(name: name, about: about))
                    }
                } else if info["bin"] is String {
                    tools.append(Tool(name: package.lastPathComponent, about: about))
                }
            }
        }
        return tools
    }

    private static func loose() -> [Tool] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appending(path: ".local/bin"), home.appending(path: ".cargo/bin"), home.appending(path: "bin")]
            .flatMap(list).map(\.lastPathComponent)
            .filter { !$0.hasPrefix("python") && !$0.hasPrefix("pip") }
            .map { Tool(name: $0, about: "") }
    }

    private static func bundles() -> [URL] {
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        return folders.flatMap { list(URL(filePath: $0)) }.filter { $0.pathExtension == "app" }
            // Safari lives outside /Applications (what Finder shows there is a link).
            + [URL(filePath: "/System/Cryptexes/App/System/Applications/Safari.app"), URL(filePath: "/System/Library/CoreServices/Finder.app"), URL(filePath: "/System/Library/CoreServices/System Events.app")]
    }

    /// The app that people call this: its whole name, or without who makes it ("Chrome").
    static func app(called name: String) -> String? {
        bundles().map { $0.deletingPathExtension().lastPathComponent }.first { !$0.contains("'") && [$0.lowercased(), $0.lowercased().replacing(/^(google|microsoft)\s/, with: "")].contains(name) }
    }

    private static func scriptableApps() -> [App] {
        bundles().compactMap { url in
            guard let info = NSDictionary(contentsOf: url.appending(path: "Contents/Info.plist")),
                  info["OSAScriptingDefinition"] != nil || info["NSAppleScriptEnabled"] != nil else { return nil }
            let file = (info["OSAScriptingDefinition"] as? String).map { url.appending(path: "Contents/Resources/\($0)") }
            return App(name: url.deletingPathExtension().lastPathComponent, url: url,
                       dictionary: file.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil })
        }
    }

    // MARK: What a request is about

    /// Words that point at a tool or an app: "capcut-cli" → capcut, "Google Chrome" → chrome.
    static func words(_ text: String) -> Set<String> {
        let tooCommon: Set<String> = ["google", "microsoft", "store", "file", "system", "with", "code", "events"]
        var found = Set<String>()
        for piece in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            var word = String(piece)
            if word.count > 4, word.hasSuffix("s") { word.removeLast() }
            if word.count >= 4, !tooCommon.contains(word) { found.insert(word) }
        }
        return found
    }

    public func toolsNamed(in request: String) -> [Tool] {
        let said = Self.words(request)
        return tools.filter { !Self.words($0.name).isDisjoint(with: said) }
    }

    /// Trusted tools on this Mac that the request seems to be about, the one it says most about first.
    public func trustedNamed(in request: String) -> [Trusted] {
        let said = Set(request.lowercased().folding(options: .diacriticInsensitive, locale: nil).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).flatMap { [String($0), $0.hasSuffix("s") ? String($0.dropLast()) : String($0)] })
        return trusted.enumerated().filter { installed.contains($1.id) }.map { (at: $0, tool: $1, fits: said.intersection($1.words).count) }.filter { $0.fits > 0 }
            .sorted { ($1.fits, $0.at) < ($0.fits, $1.at) }.map(\.tool)
    }

    public func appsNamed(in request: String) -> [App] {
        let said = Self.words(request)
        return apps.filter { !Self.words($0.name).isDisjoint(with: said) }
    }

    // MARK: Learning how they work

    /// `app-dict <App>`: an app's AppleScript commands, short enough for the model to read.
    public func dictionary(of name: String, limit: Int = 7000) -> String {
        let wanted = name.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")).lowercased()
        guard let app = apps.first(where: { $0.name.lowercased() == wanted }) else {
            return "No app called \(name) takes AppleScript here. These do: " + apps.map(\.name).joined(separator: ", ")
        }
        guard let file = app.dictionary, let text = Self.readDictionary(file) else {
            return "\(app.name) takes only the standard AppleScript commands."
        }
        return Shell.clip(text, limit)
    }

    static func readDictionary(_ file: URL) -> String? {
        guard let doc = try? XMLDocument(contentsOf: file, options: []), let root = doc.rootElement() else { return nil }
        var lines: [String] = []
        for suite in root.elements(forName: "suite") where suite.attribute(forName: "name")?.stringValue != "Standard Suite" {
            func text(_ e: XMLElement, _ key: String) -> String { e.attribute(forName: key)?.stringValue ?? "" }
            func hidden(_ e: XMLElement) -> Bool { text(e, "hidden") == "yes" }
            func type(_ e: XMLElement) -> String {
                let t = text(e, "type")
                return t.isEmpty ? (e.elements(forName: "type").first.map { text($0, "type") } ?? "") : t
            }
            for c in suite.elements(forName: "command") where !hidden(c) {
                var line = "command: \(text(c, "name"))"
                if let direct = c.elements(forName: "direct-parameter").first { line += " <\(type(direct))>" }
                for p in c.elements(forName: "parameter") where !hidden(p) {
                    let part = "\(text(p, "name")) <\(type(p))>"
                    line += text(p, "optional") == "yes" ? " [\(part)]" : " \(part)"
                }
                let about = text(c, "description")
                lines.append(about.isEmpty ? line : line + " -- " + about)
            }
            for c in suite.elements(forName: "class") + suite.elements(forName: "class-extension") where !hidden(c) {
                let name = text(c, "name").isEmpty ? text(c, "extends") : text(c, "name")
                let properties = c.elements(forName: "property").filter { !hidden($0) }.map { p in
                    "\(text(p, "name")) <\(type(p))>" + (text(p, "access") == "r" ? " (read-only)" : "")
                }
                let elements = c.elements(forName: "element").map { text($0, "type") }.filter { !$0.isEmpty }
                var line = "class: \(name)"
                if !elements.isEmpty { line += "; contains " + elements.joined(separator: ", ") }
                if !properties.isEmpty { line += "; has " + properties.joined(separator: ", ") }
                lines.append(line)
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The user's notes about a tool, or its `--help` (kept, so it's only slow the first time).
    public func manual(for tool: Tool, shell: Shell, limit: Int = 6000) async -> String? {
        if let notes = try? String(contentsOf: Self.home.appending(path: "tools/\(tool.name).md"), encoding: .utf8) {
            return Shell.clip(notes, limit)
        }
        guard tool.name.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil else { return nil }
        let cached = Self.home.appending(path: "cache/help/\(tool.name).txt")
        if let date = (try? FileManager.default.attributesOfItem(atPath: cached.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(date) < 7 * 86400, let text = try? String(contentsOf: cached, encoding: .utf8) {
            return text
        }
        var quick = shell
        quick.timeout = 6
        guard let out = try? await quick.run("\(tool.name) --help", limit: limit), !out.timedOut, out.text.count > 40 else { return nil }
        try? FileManager.default.createDirectory(at: cached.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? out.text.write(to: cached, atomically: true, encoding: .utf8)
        return out.text
    }
}
