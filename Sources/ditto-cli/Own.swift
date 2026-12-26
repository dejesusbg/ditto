import AppKit
import DittoCore
import Foundation
import Speech

/// Ditto's own settings, from a terminal or from a request ("switch to Codex").
struct Own {
    let path: String
    let settings = Settings()
    let store = SetupStore()
    /// Run by a request, so there's nobody at this terminal.
    static let inRequest = ProcessInfo.processInfo.environment["DITTO"] != nil
    static let words: Set = ["windows", "status", "model", "effort", "language", "hearing", "names", "key", "update", "updates", "version", "tools", "rate", "forget", "remove-data", "learned", "video", "page", "help"]
    static let help = """
        ditto-cli "what you'd say"               do it (--plan shows the first command and runs nothing)
        ditto-cli status                         what's chosen now
        ditto-cli model                          the models there are: model list
        ditto-cli model <claude|codex|agy> [model] [effort]
        ditto-cli effort <low|medium|high|…>     how hard the model thinks
        ditto-cli language <en-GB|es-CO|…>       what you speak to Ditto
        ditto-cli hearing <apple|whisper>        who writes down what you say
        ditto-cli names                          names it has learned: names add|remove <name>
        ditto-cli learned                        requests it has learned to do: learned remove <request|all>
        ditto-cli key <\(TalkKey.allCases.map(\.rawValue).joined(separator: "|"))>
                                                 the key you hold to talk
        ditto-cli tools                          the trusted list, and what's set up
        ditto-cli tools add <name>               install one and set it up
        ditto-cli tools setup <name> [choice]    set it up again, or change where it's used
        ditto-cli tools remove <name>            forget its setup (it stays installed)
        ditto-cli tools new <name>               start an entry for a tool on this Mac, for everyone's list
        ditto-cli tools check <name>             what's missing in it, and what to look at twice
        ditto-cli tools test [name]              say its examples to Ditto, with nothing real happening
        ditto-cli tools suggest <name>           put it forward, on a form you see first
        ditto-cli windows                        apps whose window Ditto may look at when you ask:
                                                 windows remove <app>
        ditto-cli video <clips…> [--cut-silence] [--captions] [--music <song>] [--vertical] [--capcut] [--play] -o <new file>
                                                 put clips together, cut the silences, write captions,
                                                 put a song under it, and make a CapCut project of it
        ditto-cli page read                      what the page in Chrome or Safari says, as Ditto sees it
                                                 also: find "words", fill <n> "value", press <n>, open <address>
        ditto-cli update                         look for a new version now
        ditto-cli updates <on|off>               whether Ditto updates itself
        ditto-cli version
        ditto-cli rate                           say how Ditto is doing, on the card
        ditto-cli forget                         forget the conversation
        ditto-cli remove-data                    remove everything Ditto keeps
        """

    struct Wrong: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    func run(_ args: [String]) async throws {
        let rest = Array(args.dropFirst())
        switch args[0] {
        case "status": status()
        case "model": try await model(rest)
        case "effort":
            guard rest.count == 1 else { throw Wrong("Usage: ditto-cli effort <low|medium|high|…>") }
            try await model([settings.provider(in: path).rawValue, rest[0]])
        case "language": try await language(rest)
        case "hearing": try hearing(rest)
        case "names":
            let names = Names(), name = rest.dropFirst().joined(separator: " ")
            switch rest.first {
            case nil: print(names.all().isEmpty ? "None yet. Ditto adds the ones it misheard, once it knows them." : names.all().joined(separator: "\n"))
            case "add" where names.add(name): print("Ditto listens for \(name) from now on")
            case "remove" where names.remove(name): print("Forgot \(name)")
            default: throw Wrong("Usage: ditto-cli names [add|remove <name>]")
            }
        case "learned":
            let recipes = Recipes(), all = recipes.learned(), request = rest.dropFirst().joined(separator: " ")
            switch rest.first {
            case nil: print(all.isEmpty ? "Nothing yet. Ditto learns from requests that worked." : all.map { $0.request + ($0.atOnce ? "  (at once, without the AI)" : "") }.joined(separator: "\n"))
            case "remove" where request == "all":
                recipes.forgetAll()
                print("Forgot everything it had learned to do")
            case "remove" where !request.isEmpty:
                guard recipes.forget([request]) else {
                    let near = recipes.similar(to: request).map(\.request)
                    throw Wrong("Ditto hasn't learned that one. " + (near.isEmpty ? "ditto-cli learned shows the ones it has." : "Did you mean:\n" + near.joined(separator: "\n")))
                }
                print("Forgot how it did “\(request)”")
            default: throw Wrong("Usage: ditto-cli learned [remove <request|all>]")
            }
        case "video": try await video(rest)
        case "page": try await page(rest)
        case "key":
            guard let word = rest.first else { print("Now: \(settings.talkKey.name)"); return }
            guard let key = TalkKey(rawValue: word.lowercased()) else { throw Wrong("It can be: \(TalkKey.allCases.map(\.rawValue).joined(separator: ", "))") }
            settings.setTalkKey(key)
            settings.tell(.changed)
            print("Now hold \(key.name) to talk")
        case "update":
            guard Ditto.isRelease else { throw Wrong("This copy was built from source. Update it with: git pull && scripts/bundle.sh") }
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: Settings.domain).isEmpty else { throw Wrong("Open Ditto first") }
            settings.tell(.update)
            print("Looking. A new version starts by itself when Ditto hasn't been used for ten minutes.")
        case "updates":
            guard let word = rest.first else { print(settings.updates ? "on" : "off"); return }
            guard ["on", "off"].contains(word) else { throw Wrong("Usage: ditto-cli updates <on|off>") }
            settings.updates = word == "on"
            print(settings.updates ? "Ditto updates itself" : "Ditto stays at \(Ditto.version) until you update it")
        case "version": print(Ditto.version)
        case "tools": try await tools(rest)
        case "windows":
            // Only the card says yes to a new one, because a model can run this.
            guard let verb = rest.first else {
                print(store.looks.isEmpty ? "None. Ditto asks the first time you want to know something about a window." : store.looks.values.sorted().joined(separator: "\n"))
                return
            }
            let name = rest.dropFirst().joined(separator: " ")
            guard verb == "remove", !name.isEmpty else { throw Wrong("Usage: ditto-cli windows [remove <app>]") }
            guard let bundle = store.looks.first(where: { $0.value.localizedCaseInsensitiveCompare(name) == .orderedSame })?.key else { throw Wrong("Ditto already asks before it looks at \(name)") }
            store.forgetLook(at: bundle)
            print("Ditto asks again before it looks at \(name)")
        case "rate":
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: Settings.domain).isEmpty else { throw Wrong("Open Ditto first") }
            settings.tell(.rate)
            print("The card is on screen")
        case "forget": settings.tell(.forget); print("Conversation forgotten")
        case "remove-data": try removeData()
        default: print(Self.help)
        }
    }

    private func name(_ provider: Provider) -> String {
        let id = settings.model(for: provider) ?? provider.cheapest
        return "\(provider.name), \(id) at \(settings.effort(for: provider) ?? Provider.lowest) effort"
    }

    private func status() {
        let box = Toolbox.scan(path: path)
        print("Model: \(name(settings.provider(in: path)))")
        print("Language: \(settings.localeName), written down by \(settings.whisper(in: path) == nil ? Settings.Ears.apple.name : Settings.Ears.whisper.name)")
        print("Key: \(settings.talkKey.name)")
        print("Ditto: \(Ditto.version)\(Ditto.isRelease ? settings.updates ? ", updates itself" : "" : ", built from source")")
        print("Tools: \(box.tools.count) on this Mac, \(box.installed.count) of \(box.trusted.count) trusted ones installed")
        if let ratings = Ratings().summary { print("You said: \(ratings)") }
    }

    // MARK: The model

    private func model(_ args: [String]) async throws {
        guard let first = args.first, first != "list" else {
            print("Now: \(name(settings.provider(in: path)))")
            guard args.first == "list" else { return }
            for provider in Provider.allCases {
                guard provider.binary(in: path) != nil else { print("\n\(provider.rawValue): not installed (\(provider.website))"); continue }
                print("\n\(provider.rawValue):\(Provider.offered.contains(provider) ? "" : " (Google's terms may not allow this)")")
                for m in await provider.models(path: path) { print("  \(m.id)\(m.id == provider.cheapest ? " (default)" : "")  \(m.efforts.joined(separator: ", "))") }
            }
            return
        }
        var rest = args[...]
        var provider = settings.provider(in: path)
        if let named = Provider(rawValue: first.lowercased()) ?? Provider.allCases.first(where: { $0.name.lowercased() == first.lowercased() }) {
            provider = named
            rest = rest.dropFirst()
        }
        switch await provider.account(path: path) {
        case .missing: throw Wrong("\(provider.product) isn't installed: \(provider.website)")
        case .signedOut: throw Wrong("\(provider.name) is signed out. Pick it under Model in the menu bar to sign in.")
        case .ready: break
        }
        var models = await provider.models(path: path)
        var picked: Provider.Model?, effort: String?
        for word in rest {
            let word = word.lowercased()
            if Provider.efforts.contains(word) { effort = word; continue }
            var found = Self.match(word, in: models)
            if found == nil, rest.count == args.count {  // no CLI named: another one may have it
                for other in Provider.allCases where found == nil && other != provider && other.binary(in: path) != nil {
                    let theirs = await other.models(path: path)
                    if let theirsFound = Self.match(word, in: theirs) { (provider, models, found) = (other, theirs, theirsFound) }
                }
            }
            guard let found else { throw Wrong("\(provider.name) has no “\(word)”. It has: \(models.map(\.id).joined(separator: ", "))") }
            picked = found
        }
        let current = picked ?? models.first { $0.id == settings.model(for: provider) ?? provider.cheapest }
        if let effort, let current, !current.efforts.contains(effort) { throw Wrong("\(current.name) takes: \(current.efforts.joined(separator: ", "))") }
        settings.use(provider)
        settings.set(picked, effort: effort, for: provider)
        settings.tell(.changed)
        print("Now using \(name(provider))")
    }

    static func match(_ word: String, in models: [Provider.Model]) -> Provider.Model? {
        models.first { $0.id.lowercased() == word || $0.name.lowercased() == word }
            ?? models.first { $0.id.lowercased().contains(word) || $0.name.lowercased().contains(word) }
    }

    // MARK: Video

    private func video(_ args: [String]) async throws {
        var args = args, named: String?
        func here(_ name: String) -> URL { URL(filePath: (name as NSString).expandingTildeInPath) }
        if let i = args.firstIndex(of: "-o"), args.indices.contains(i + 1) { named = args[i + 1]; args.removeSubrange(i...i + 1) }
        var song: String?
        if let i = args.firstIndex(of: "--music"), args.indices.contains(i + 1), !args[i + 1].hasPrefix("--") { song = args[i + 1]; args.removeSubrange(i...i + 1) }
        let flags = Set(args.filter { $0.hasPrefix("--") }), clips = args.filter { !$0.hasPrefix("--") }
        guard let named, !clips.isEmpty, flags.isSubset(of: ["--cut-silence", "--captions", "--vertical", "--capcut", "--play"]) else {
            throw Wrong("It takes: <clips…> [--cut-silence] [--captions] [--music <song>] [--vertical] [--capcut] [--play] -o <new file.mp4>")
        }
        // Before any work: half a name is most often one with a space and no quotes.
        if let gone = (clips + [song].compactMap(\.self)).first(where: { !FileManager.default.fileExists(atPath: here($0).path) }) { throw Wrong("There's no \(gone). A name with spaces goes in quotes, also after -o") }
        // Only a name, without a folder: next to the clip, not wherever this happens to run.
        let file = named.contains("/") ? here(named) : here(clips[0]).deletingLastPathComponent().appending(path: named)
        let folder = file.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: folder) else { throw Wrong("Nothing was made: Ditto can't save anything in \(folder)") }
        var film = Film(clips.map(here))
        (film.cutsSilence, film.captions, film.vertical) = (flags.contains("--cut-silence"), flags.contains("--captions"), flags.contains("--vertical"))
        film.music = song.map(here)
        let capcut = flags.contains("--capcut") ? CapCut(path: path) : nil
        if let capcut {
            try capcut.check()
            try await capcut.close()
        }
        let whisper = Whisper(), place = film.captions ? settings.whisper(in: path) : nil
        if let place { whisper.wake(place) }
        var project: String?
        let did = try await film.save(to: file, locale: settings.locale, whisper: place == nil ? nil : whisper, names: Names().worthHearing(in: Toolbox.scan(path: path)), project: capcut.map { capcut in
            { project = try await capcut.save($0, named: file.deletingPathExtension().lastPathComponent) }
        })
        print(did + (project.map { ", and a CapCut project called \($0), ready the next time CapCut opens" } ?? ""))
        if flags.contains("--play") {
            let file = Shell.quote(file.standardizedFileURL.path)
            let script = #"on run {f}"# + "\n" + #"tell application "QuickTime Player""# + "\nactivate\nset d to open (POSIX file f)\npresent d\nplay d\nend tell\nend run"
            // Without permission for QuickTime it still opens.
            let played = try await Shell(path: path, timeout: 20).run("osascript -e \(Shell.quote(script)) \(file) || open \(file)")
            print(played.ok ? "Playing it now" : "It couldn't be played")
        }
    }

    // MARK: Web pages

    private func page(_ args: [String]) async throws {
        let page = Page(shell: Shell(path: path))
        if args.first == "check", let browser = args.last.flatMap(Page.Browser.init(rawValue:)) {
            guard await page.isOn(browser) else { throw Wrong("\(browser.name) doesn't let Ditto use its pages yet") }
            return print("ready")
        }
        // A request does this itself, where it can ask the user.
        guard !Self.inRequest else { throw Wrong("`page` goes alone, with nothing before or after it") }
        do {
            guard let browser = Page.browser(front: nil, open: Toolbox.open()) else { throw Wrong("Open Chrome or Safari first") }
            let visit = Visit("")
            let order = try Page.order(args).get()
            // The numbers are only good for the page as it is, so it's read again first.
            switch order { case .fill, .press: _ = try await page.read(on: visit, in: browser); default: break }
            let step = try await page.carryOut(order, on: visit, in: browser, isLast: false) { question in
                print(question.replacingOccurrences(of: " | ", with: "\n") + "\ny to do it: ", terminator: "")
                return readLine() == "y" ? .yes : .no
            }
            switch step { case .tell(let words): print(words); case .done, .said: print("Done"); case .declined: print("Left alone.") }
        } catch Page.Trouble.no(let why), Page.Trouble.stuck(let why) { throw Wrong(why) }
        catch Page.Trouble.blocked(let why) { throw Wrong(why) }
        catch Page.Trouble.off(let browser) { throw Wrong("\(browser.name) doesn't let Ditto use its pages yet. Set it up with: ditto-cli tools setup browser") }
    }

    // MARK: Hearing

    private func hearing(_ args: [String]) throws {
        let found = Whisper.find(in: path) != nil
        guard let word = args.first else { print("Now: \(settings.whisper(in: path) == nil ? "Apple" : "Whisper")\(found ? "" : " (Whisper isn't on this Mac)")"); return }
        guard let ears = Settings.Ears(rawValue: word.lowercased()) else { throw Wrong("It can be: apple, whisper") }
        if ears == .whisper, !found {
            throw Wrong("Whisper isn't on this Mac. It takes mlx-whisper (uv tool install mlx-whisper) and its model mlx-community/whisper-large-v3-turbo, 1.6 GB")
        }
        settings.setEars(ears)
        settings.tell(.changed)
        print("\(ears.name) writes down what you say now")
    }

    // MARK: The language

    private func language(_ args: [String]) async throws {
        guard let id = args.first else { print("Now: \(settings.localeName)"); return }
        // "es" means the user's own Spanish, if they have one.
        let own = Locale.preferredLanguages.first { $0.lowercased().hasPrefix(id.lowercased() + "-") }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: own ?? id)) else {
            let all = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted()
            throw Wrong("This Mac can't hear “\(id)”. It can: \(all.joined(separator: ", "))")
        }
        settings.setLocale(locale.identifier(.bcp47))
        settings.tell(.changed)
        print("Now listening in \(Locale.current.localizedString(forIdentifier: locale.identifier) ?? id)")
    }

    // MARK: Tools

    private func tools(_ args: [String]) async throws {
        let box = Toolbox.scan(path: path)
        guard let verb = args.first else { list(box); return }
        if verb == "check" {
            guard args.count == 2 else { throw Wrong("Usage: ditto-cli tools check <name or folder>") }
            return try await checkTool(args[1])
        }
        if ["new", "test", "suggest"].contains(verb) {
            guard !Self.inRequest else { throw Wrong("Only the user can do this, in Terminal: ditto-cli tools \(verb)") }
            if verb == "test" { return try await testTools(Array(args.dropFirst())) }
            guard args.count == 2 else { throw Wrong("Usage: ditto-cli tools \(verb) <name>") }
            return try await verb == "new" ? newTool(args[1]) : suggestTool(args[1])
        }
        guard ["add", "setup", "remove"].contains(verb), args.count >= 2 else { throw Wrong(Self.help) }
        if verb == "remove" {
            store.forget(box.trusted(args[1])?.id ?? args[1])
            print("Forgotten. Ditto asks again the next time it needs it.")
            return
        }
        guard !Self.inRequest else { throw Wrong("Run this on its own, with nothing before or after it.") }
        guard let tool = box.trusted(args[1]) else { throw Wrong("“\(args[1])” isn't on the trusted list: \(box.trusted.map(\.id).joined(separator: ", "))") }
        let shell = Shell(path: path)
        if !box.installed.contains(tool.id) {
            guard let (command, from) = tool.installer(in: path) else { throw Wrong("Needs Homebrew or npm. Or get it from \(tool.website)") }
            if let warning = tool.unofficial { print(warning) }
            print("Install \(tool.name) from \(from)\(tool.download.map { ", \($0)" } ?? "")?\n$ \(command)\ny to go on: ", terminator: "")
            guard readLine() == "y" else { print("Left alone."); return }
            let out = try await shell.run(command)
            guard Toolbox.scan(path: path).installed.contains(tool.id) else { throw Wrong("Couldn't install it:\n\(out.text)") }
        } else if let warning = tool.unofficial { print(warning) }
        let cards = TerminalCards()
        switch await Onboarding(store: store, shell: shell).run(tool, to: args.count > 2 ? args[2] : nil, again: verb == "setup", show: { await cards.show($0, $1) }) {
        case .ready: print("\(tool.name) is ready\(store.choice(for: tool).map { ": \($0.name)" } ?? "")")
        case .notNow: print("Left alone.")
        }
    }

    private func list(_ box: Toolbox) {
        print("Trusted:")
        for tool in box.trusted {
            let state = !box.installed.contains(tool.id) ? "not installed" : store.isReady(tool) || tool.setup == nil ? store.choice(for: tool)?.name ?? "ready" : "checked when it's first used"
            print("  \(tool.id) (\(tool.commands[0])): \(tool.about)\(tool.unofficial == nil ? "" : " [unofficial]") · \(state)")
        }
        let listed = Set(box.trusted.flatMap(\.commands))
        print("Also on this Mac:")
        for tool in box.tools where !listed.contains(tool.name) {
            let state = box.own.contains(tool.name) ? "yours" : store.isAllowed(tool.name) || Runner.plain.contains(tool.name) ? "allowed" : "asks first"
            print("  \(tool.name)\(tool.about.isEmpty ? "" : ": \(tool.about)") · \(state)")
        }
        print("Apps that take AppleScript:\n  " + box.apps.map(\.name).joined(separator: ", "))
    }

    // MARK: Starting over

    private func removeData() throws {
        if Self.inRequest {
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: Settings.domain).isEmpty else { throw Wrong("Only the user can do this, in Terminal: ditto-cli remove-data") }
            settings.tell(.askToRemoveAll)
            print("The user is being asked on screen")
            return
        }
        print("This deletes Ditto's saved commands and settings, and forgets what you said.\nYour own tools and notes in \(Toolbox.home.path) go to the Trash.\ny to go on: ", terminator: "")
        guard readLine() == "y" else { print("Left alone."); return }
        try Toolbox.removeAll()
        settings.removeAll()
        settings.tell(.forget)
        settings.tell(.changed)
        print("All data removed")
    }
}

/// The setup cards as text.
final class TerminalCards: @unchecked Sendable {
    private var pressed: Onboarding.Card?

    func show(_ card: Onboarding.Card, _ met: @Sendable () async -> Bool) async -> Onboarding.Press {
        switch card {
        case .choice, .look:
            let options = card.options
            if case .look(let app, let to) = card { print("Let Ditto look at \(app)? One picture of this window goes to \(to).") } else if case .choice(let title, _, _) = card { print(title) }
            for (i, option) in options.enumerated() { print("  \(i + 1). \(option.name)") }
            print("Number, or return for not now: ", terminator: "")
            guard let n = readLine().flatMap(Int.init), options.indices.contains(n - 1) else { return .notNow }
            return .chose(options[n - 1].id)
        case .step(let title, let line, let button, _, _, let note):
            if pressed != card {
                print("\n\(title)\n\(line)" + (note.map { "\n\($0)" } ?? "") + "\nReturn to “\(button)”, or n for not now: ", terminator: "")
                guard let answer = readLine(), answer != "n" else { return .notNow }
                pressed = card
                return .button
            }
            print("Waiting for it. Control-C stops.")
            while !Task.isCancelled {
                if await met() { return .met }
                try? await Task.sleep(for: .seconds(1.5))
            }
            return .notNow
        }
    }
}
