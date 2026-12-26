import Foundation
import Testing
@testable import DittoCore

func temporary(_ name: String) -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "ditto-\(name)-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Suite struct CatalogTests {
    static let entries = Catalog.entries(in: Catalog.folder)

    @Test func askingHowAToolWorksShowsItsNotesOnce() async throws {
        let tool = try Catalog.read(Catalog.folder.appending(path: "video")), asked = FakeSession(["RUN: Checking\nvideo-edit --help 2>&1 | head -40", "RUN: Checking again\ntrue; video-edit --help", "SAY: ok", "SAY: ok"])
        let file = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString)")
        let runner = Runner(box: Toolbox(tools: [], apps: [], trusted: [tool], installed: ["video"]), shell: Shell(path: "/usr/bin:/bin", timeout: 5), recipes: Recipes(file: file), setups: SetupStore(file: file.appendingPathExtension("setup")))
        #expect(await runner.run("shorten my talk", session: asked, ask: { _, _ in .no }) == .answer("ok"))
        #expect(asked.heard.at(1).contains("--cut-silence") && !asked.heard.at(2).contains("--cut-silence"))
    }

    @Test(arguments: entries) func isFine(_ folder: URL) throws {
        let tool = try Catalog.read(folder)
        #expect(!tool.notes.isEmpty)
    }

    @Test func theListIsThere() { #expect(Set(Self.entries.map(\.lastPathComponent)).isSuperset(of: ["figma", "spotify", "github", "yt-dlp"])) }

    static var good: [String: Any] { [
        "name": "Toy", "commands": ["toy"], "about": "A tool made up for a test", "website": "https://example.com", "license": "MIT",
        "words": ["toy"], "install": ["brew": "toy"],
        "setup": ["steps": [["title": "Wind it up", "line": "With the key.", "button": "Wind", "run": "true", "check": "true"]]],
    ] }

    private func read(_ change: (inout [String: Any]) -> Void) throws -> Trusted {
        var entry = Self.good
        change(&entry)
        let folder = temporary("entry").appending(path: "toy")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: entry).write(to: folder.appending(path: "tool.json"))
        try "- Wind it with `toy wind`.".write(to: folder.appending(path: "notes.md"), atomically: true, encoding: .utf8)
        return try Catalog.read(folder)
    }

    @Test func theToolItSaysMostAboutComesFirst() {
        let all = Catalog.all(), box = Toolbox(tools: [], apps: [], trusted: all, installed: Set(all.map(\.id)))
        #expect(box.trustedNamed(in: "In CapCut, edit the video in the demo folder: cut the silences, add captions, and play it.").first?.id == "video")
        #expect(box.trustedNamed(in: "add subtitles to my last capcut project").first?.id == "capcut")
    }

    @Test func aGoodOneIsRead() throws { #expect(try read { _ in }.id == "toy") }

    @Test func brokenOnesSayWhy() {
        func why(_ change: (inout [String: Any]) -> Void) -> String {
            do { _ = try read(change); return "" } catch { return error.localizedDescription }
        }
        #expect(why { $0["website"] = "http://example.com" }.contains("https"))
        #expect(why { $0["license"] = nil }.contains("license"))
        #expect(why { $0["refuses"] = ["x"] }.contains("refuses"))  // misspelled, so it would protect nothing
        #expect(why { $0["install"] = ["brew": "toy; rm -rf ~"] }.contains("brew"))
        #expect(why { $0["install"] = [String: String]() }.contains("install"))
        #expect(why { $0["install"] = ["npm": "toy", "date": "2026-12-22"] }.contains("exact version"))
        #expect(why { $0["install"] = ["npm": "toy@latest", "date": "2026-12-22"] }.contains("exact version"))
        #expect(why { $0["install"] = ["npm": "toy@^1.0.0", "date": "2026-12-22"] }.contains("exact version"))
        #expect(why { $0["install"] = ["npm": "toy@1.0.0"] }.contains("date"))
        #expect(why { $0["install"] = nil }.contains("bin folder"))  // brings no program of its own either
        #expect(why { $0["commands"] = ["toy --all"] }.contains("commands"))
        #expect(why { $0["setup"] = ["steps": [["title": "Wind it up", "line": "x", "button": "Wind", "run": "true"]]] }.contains("check"))
        #expect(why { $0["setup"] = ["choices": [["id": "a", "name": "A", "steps": [Any]()]]] }.contains("choices"))
        #expect(why { $0["setup"] = ["steps": [["run": "true", "button": "Hidden"]]] }.contains("silent"))
    }

    @Test func aMacWithoutHomebrewOrNpm() throws {
        #expect(try read { _ in }.installer(in: "/usr/bin:/bin") == nil)
    }

    @Test func trustsOnlyTheOneFormula() throws {
        let bin = temporary("bin")
        defer { try? FileManager.default.removeItem(at: bin) }
        FileManager.default.createFile(atPath: bin.appending(path: "brew").path, contents: Data(), attributes: [.posixPermissions: 0o755])
        let tool = try read { $0["install"] = ["brew": "someone/tap/toy"] }
        #expect(tool.installer(in: bin.path)?.command.contains("brew trust --formula someone/tap/toy") == true)
        #expect(try read { _ in }.installer(in: bin.path)?.command == "brew install toy")
        try FileManager.default.moveItem(at: bin.appending(path: "brew"), to: bin.appending(path: "npm"))
        #expect(try read { $0["install"] = ["npm": "@me/toy@1.2.3", "date": "2026-12-22"] }.installer(in: bin.path)?.command == "npm install -g --ignore-scripts --before=2026-12-22 @me/toy@1.2.3")
    }
}

@Suite struct CommandsTests {
    private func programs(_ c: String) -> [String] { Commands.uses(in: c).map(\.program) }

    @Test(arguments: [
        ("gh pr list | jq '.[0]'", ["gh", "jq"]),
        ("cd ~/x && FOO=1 BAR='a b' gh pr list; ls", ["cd", "gh", "ls"]),
        ("open \"$(gh pr view --json url -q .url)\"", ["gh", "open"]),
        ("ls -t ~/Downloads | head -1 | xargs -I{} -n 1 ffmpeg -i {} out.gif", ["ls", "head", "ffmpeg"]),
        ("if [ -f x ]; then figma-cli eval 'a; gh b'; fi", ["[", "figma-cli"]),
        ("/opt/homebrew/bin/figma-cli connect", ["figma-cli"]),
        ("nohup sh -c 'sleep 3; yt-dlp x' >/dev/null 2>&1 &", ["sh", "sleep", "yt-dlp"]),
        ("find . -name '*.pdf' -exec gs {} \\;", ["find", "gs"]),
        ("npx -y figma-ds-cli connect", ["npx", "figma-ds-cli"]),
        ("x=`gh api user`", ["gh"]),
        ("echo hi > gh.txt # then git push", ["echo"]),
        ("mdfind -name ffmpeg; ls | grep -i spogo", ["mdfind", "ls", "grep"]),
        ("osascript -e 'tell application \"Figma\" to quit'", ["osascript"]),
        ("node /opt/homebrew/lib/node_modules/figma-ds-cli/src/index.js connect --desktop", ["node", "figma-ds-cli"]),
    ]) func finds(_ c: String, _ expected: [String]) { #expect(programs(c) == expected) }

    @Test(arguments: ["'", "\"", "$(", "`", "a \\", "x $(y \"", ">", "", "((", "find -exec"]) func survivesBrokenOnes(_ c: String) { _ = programs(c) }
}

/// The Figma entry that ships, against every way the model has tried to reach the wizard that patches Figma.
@Suite struct FigmaTests {
    let box = Toolbox(tools: [], apps: [], trusted: [try! Catalog.read(Catalog.folder.appending(path: "figma"))], installed: ["figma"])
    var runner: Runner { Runner(box: box, shell: Shell(path: "/usr/bin:/bin"), setups: SetupStore(file: temporary("figma").appending(path: "setup.json"))) }

    @Test(arguments: ["figma-cli connect --desktop", "figma-ds-cli connect --yolo", "figma-cli --port 9222 connect --desktop", "figma-cli --port=9222 connect", "figma-cli --verbose init", "figma-cli init", "figma-cli", "figma-cli setup",
                      "cd ~ && yes | figma-cli connect --desktop", "npx figma-ds-cli connect --desktop", "zsh -c 'figma-cli init'", "echo $(figma-cli connect)",
                      "node /opt/homebrew/lib/node_modules/figma-ds-cli/src/index.js connect --desktop", "figma-cli status"])
    func setupIsNotForTheModel(_ command: String) {
        #expect(runner.refusal(of: command, in: box)?.contains("ditto-cli tools setup figma <desktop|chrome>") == true)
    }

    @Test(arguments: ["figma-cli eval 'figma.currentPage.selection.map(n => n.name)'", "figma-cli eval 'connect()'", "figma-cli --help", "figma-cli render '<Frame name=\"init\"/>'"])
    func theRestIsFine(_ command: String) { #expect(runner.refusal(of: command, in: box) == nil) }

    @Test func nothingInItPatches() throws {
        let steps = box.trusted[0].setup!.choices!.flatMap(\.steps)
        for command in steps.compactMap(\.run) { #expect(!command.contains("--desktop") && !command.contains("--yolo") && !command.contains("init")) }
    }
}

@Suite struct WhatsAppTests {
    /// Runs the script with a stand-in for `open` that prints the link.
    func link(_ arguments: String) async throws -> Shell.Output {
        let bin = temporary("whatsapp")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try "#!/bin/sh\necho \"$1\"\n".write(to: bin.appending(path: "open"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "open").path)
        let own = Catalog.folder.appending(path: "whatsapp/bin").path
        return try await Shell(path: "\(own):\(bin.path):/usr/bin:/bin", timeout: 10).run("whatsapp-message " + arguments)
    }

    @Test func typesAndNeverSends() async throws {
        let out = try await link("\"$(cat <<'EOF'\nI'll be late & sorry, ¿ok?\nEOF\n)\" '+57 (300) 123-4567'")
        #expect(out.text.contains("whatsapp://send?phone=573001234567&text=I%27ll%20be%20late%20%26%20sorry%2C%20%C2%BFok%3F"))
        #expect(out.text.contains("not sent"))
    }

    @Test func needsACountryCodeOrNoNumberAtAll() async throws {
        #expect(try await link("hi '300 123 4567'").text.contains("country code"))
        #expect(try await link("hi").text.contains("whatsapp://send?text=hi"))
        #expect(try await link("--help").text.contains("Usage"))
    }
}

@Suite struct SpotifyTests {
    /// macOS doesn't let Ditto's tools read a browser's data, and there's no dialog to allow it.
    @Test func staysOutOfTheBrowser() throws {
        let tool = try Catalog.read(Catalog.folder.appending(path: "spogo"))
        for step in tool.setup!.steps! { #expect(!((step.run ?? "") + (step.check ?? "")).contains("auth import")) }
        #expect(tool.refuses(["--engine", "web", "auth", "import"]) && tool.refuses(["auth", "status"]))
        #expect(!tool.refuses(["--engine", "web", "search", "track", "auth", "--limit", "5"]))
    }

    @Test func songsNeedNoSetup() throws {
        let tool = try Catalog.read(Catalog.folder.appending(path: "spotify"))
        #expect(tool.setup == nil && tool.install == nil && tool.unofficial == nil)
        #expect(Toolbox(tools: [], apps: [], trusted: [tool], installed: ["spotify"]).trustedNamed(in: "pon una canción de Mitski") == [tool])
        #expect(Shell.find("spotify-find", in: Catalog.programs().joined(separator: ":")) != nil)
    }
}

/// What the user presses, in order, and the cards they saw.
private actor Hands {
    var presses: [Onboarding.Press]
    var seen: [String] = []
    init(_ presses: [Onboarding.Press]) { self.presses = presses }
    func press(_ card: Onboarding.Card, _ met: @Sendable () async -> Bool) async -> Onboarding.Press {
        switch card {
        case .choice(let title, _, _), .step(let title, _, _, _, _, _), .look(let title, _): if seen.last != title { seen.append(title) }
        }
        // As in the app, `.met` is only said once it's true.
        if !presses.isEmpty, case let press = presses.removeFirst(), press != .met { return press }
        for _ in 0..<60 { if await met() { return .met }; try? await Task.sleep(for: .milliseconds(50)) }
        return .notNow
    }
}

@Suite struct SetupTests {
    /// A made-up tool in a real folder: `toy` works once `wound` and `on` exist.
    struct Toy {
        let folder = temporary("toy")
        var bin: URL { folder.appending(path: "bin") }
        var store: SetupStore { SetupStore(file: folder.appending(path: "setup.json")) }
        var recipes: Recipes { Recipes(file: folder.appending(path: "worked.jsonl")) }
        var path: String { bin.path + ":/usr/bin:/bin" }
        func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: name).path) }
        func make(_ name: String) { FileManager.default.createFile(atPath: folder.appending(path: name).path, contents: nil) }
        func lose(_ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
        func program(_ name: String, _ body: String) {
            try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try? "#!/bin/sh\n\(body)\n".write(to: bin.appending(path: name), atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: name).path)
        }

        var tool: Trusted {
            func step(_ title: String, _ file: String) -> Trusted.Step {
                .init(title: title, line: "x", button: "Go", run: "touch '\(folder.path)/\(file)'", terminal: nil, check: "test -f '\(folder.path)/\(file)'")
            }
            return Trusted(id: "toy", name: "Toy", commands: ["toy"], about: "A toy for a test", website: "https://example.com", license: "MIT", words: ["toy"],
                           install: .init(brew: "toy", npm: nil), unofficial: nil,
                           setup: .init(question: "Which toy?", choices: [
                               .init(id: "car", name: "Car", tell: "It's a car.", steps: [step("Wind it up", "wound"), step("Turn it on", "on")]),
                               .init(id: "boat", name: "Boat", tell: "It's a boat.", steps: [step("Fill the bath", "bath")]),
                           ], steps: nil),
                           refuse: ["connect"], notes: "NOTES ABOUT TOY")
        }

        func runner(installed: Bool = true, tools: [Toolbox.Tool] = []) -> Runner {
            if installed { program("toy", "test -f '\(folder.path)/on' && echo played || { echo 'not connected'; exit 1; }") }
            let tool = tool
            let box = Toolbox(tools: tools, apps: [], trusted: [tool], installed: installed ? ["toy"] : [])
            var r = Runner(box: box, shell: Shell(path: path, timeout: 10), recipes: recipes, setups: store)
            r.scan = { path in Toolbox(tools: [], apps: [], trusted: [tool], installed: Shell.find("toy", in: path) != nil ? ["toy"] : []) }
            return r
        }
    }

    @Test func beforeTheFirstUse() async {
        let toy = Toy(), hands = Hands([.chose("car"), .button, .met, .button, .met])
        toy.recipes.add(.init(request: "play with the toy", command: "open toy.html"))
        let s = FakeSession(["LAST: Played\ntoy play", "LAST: It {output}\ntoy play"])
        #expect(await toy.runner().run("play", session: s, ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .done("It played"))
        #expect(await hands.seen == ["Which toy?", "Wind it up", "Turn it on"])
        #expect(s.heard.at(1).contains("It's a car.") && s.heard.at(1).contains("NOTES ABOUT TOY") && s.heard.at(1).contains("wasn't run"))
        #expect(toy.store.choice(for: toy.tool)?.id == "car")
        #expect(!toy.recipes.all().contains { $0.command == "open toy.html" })  // the old way is forgotten
    }

    /// "What do you think of this?" with the tool's app in front is about that tool.
    @Test func theAppInFrontBringsItsNotes() async {
        let toy = Toy()
        for (front, request, times) in [("Toy", "what's this?", 1), ("Toy", "what's this toy?", 1), ("Notes", "what's this?", 0), (nil, "what's this?", 0)] as [(String?, String, Int)] {
            let s = FakeSession(["SAY: A car"])
            _ = await toy.runner().run(request, session: s, frontApp: front, ask: { _, _ in .no })
            #expect(s.heard.at(0).components(separatedBy: "NOTES ABOUT TOY").count - 1 == times, "\(front ?? "nothing"): \(request)")
        }
    }

    @Test func onlyOnce() async {
        let toy = Toy(), hands = Hands([])
        toy.make("wound"); toy.make("on")
        toy.store.setReady(toy.tool, choice: "car")
        #expect(await toy.runner().run("play", session: FakeSession(["LAST: It {output}\ntoy play"]), ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .done("It played"))
        #expect(await hands.seen.isEmpty)
    }

    @Test func nothingToAskWhenOneWayAlreadyWorks() async {
        let toy = Toy(), hands = Hands([])
        toy.make("wound"); toy.make("on")
        #expect(await toy.runner().run("play", session: FakeSession(["LAST: It {output}\ntoy play"]), ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .done("It played"))
        #expect(await hands.seen.isEmpty)
        #expect(toy.store.choice(for: toy.tool)?.id == "car")
    }

    @Test func backToTheStepThatsMissing() async {
        let toy = Toy(), hands = Hands([.button])
        toy.make("wound")
        toy.store.setReady(toy.tool, choice: "car")
        let s = FakeSession(["LAST: Played\ntoy play", "LAST: It {output}\ntoy play"])
        #expect(await toy.runner().run("play", session: s, ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .done("It played"))
        #expect(await hands.seen == ["Turn it on"])
    }

    @Test func notNowLeavesNothingBehind() async {
        let toy = Toy(), hands = Hands([.chose("car"), .notNow])
        #expect(await toy.runner().run("play", session: FakeSession(["LAST: Played\ntoy play"]), ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .declined)
        #expect(!toy.store.isReady(toy.tool) && !toy.has("wound"))
    }

    @Test func aButtonThatFailsSaysSo() async {
        let toy = Toy(), lines = Asked()
        toy.make("on")
        var tool = toy.tool
        // Works the second time.
        tool.setup!.choices![0].steps[0].run = "cd '\(toy.folder.path)' && if [ -f tried ]; then touch wound; else touch tried; echo starting; echo 'The spring is stuck'; exit 1; fi"
        toy.program("toy", "echo played")
        let result = await Onboarding(store: toy.store, shell: Shell(path: toy.path)).run(tool, to: "car") { card, met in
            guard case .step(_, let line, _, _, _, _) = card else { return .notNow }
            if await lines.all.last != line { await lines.add(line); return .button }
            for _ in 0..<60 { if await met() { return .met }; try? await Task.sleep(for: .milliseconds(50)) }
            return .notNow
        }
        #expect(result == .ready(asked: true))
        #expect(await lines.all == ["x", "The spring is stuck\nx"])
        #expect(Onboarding.why("\n ") == "That didn’t work. Try again." && Onboarding.why(String(repeating: "a", count: 200)).count == 90)
    }

    @Test func changingWhereItsUsed() async {
        let toy = Toy(), hands = Hands([.button])
        toy.store.setReady(toy.tool, choice: "car")
        let s = FakeSession(["RUN: Switching\nditto-cli tools setup toy boat", "SAY: Toy is a boat now"])
        #expect(await toy.runner().run("use the boat instead", session: s, ask: { _, _ in .no }, card: { await hands.press($0, $1) }) == .answer("Toy is a boat now"))
        #expect(await hands.seen == ["Fill the bath"])
        #expect(toy.store.choice(for: toy.tool)?.id == "boat")
    }

    @Test func installsFromTheListAndGoesOn() async {
        let toy = Toy(), hands = Hands([.chose("car"), .button, .met, .button, .met]), asked = Asked()
        toy.program("brew", "[ \"$1 $2\" = 'install toy' ] && printf '#!/bin/sh\\necho played\\n' > '\(toy.bin.path)/toy' && chmod +x '\(toy.bin.path)/toy'")
        let s = FakeSession(["GET: toy", "LAST: It {output}\ntoy play"])
        #expect(await toy.runner(installed: false).run("play", session: s, ask: { q, c in await asked.add("\(q) \(c ?? "")"); return .yes }, card: { await hands.press($0, $1) }) == .done("It played"))
        #expect(await asked.all == ["Install Toy? | From Homebrew. A toy for a test. brew install toy"])
    }

    @Test func installsNothingElse() async {
        let toy = Toy(), asked = Asked()
        toy.program("brew", "touch '\(toy.folder.path)/installed'")
        let s = FakeSession(["GET: evil", "GET: toy; touch x", "CANT: No trusted tool for it yet"])
        #expect(await toy.runner(installed: false).run("x", session: s, ask: { q, _ in await asked.add(q); return .yes }) == .cant("No trusted tool for it yet"))
        #expect(s.heard.at(1).contains("isn't on the trusted list") && s.heard.at(1).contains("toy"))
        #expect(await asked.all.isEmpty)
        #expect(!toy.has("installed"))
    }

    @Test func withoutHomebrewItsTheWebsite() async {
        let toy = Toy()
        #expect(await toy.runner(installed: false).run("x", session: FakeSession(["GET: toy"]), ask: { _, _ in .yes }) == .missing(toy.tool))
    }

    @Test func unlistedToolsAskOnce() async {
        let toy = Toy(), asked = Asked()
        toy.program("gadget", "echo whirr")
        var r = toy.runner(tools: [.init(name: "gadget", about: "Makes a noise")])
        r.judging = { FakeSession(["ELSE GO"]) }
        for _ in 0..<2 {
            #expect(await r.run("noise", session: FakeSession(["LAST: It says {output}\ngadget"]), ask: { q, _ in await asked.add(q); return .yes }) == .done("It says whirr"))
        }
        #expect(await asked.all == ["Let Ditto use gadget? | Makes a noise. Not on the trusted list."])
        // The AI sees each of its commands, and nobody is asked twice about the tool itself.
        let judge = FakeSession(["PEOPLE ASK_PEOPLE"])
        r.judging = { judge }
        #expect(await r.run("tell them", session: FakeSession(["LAST: x\ngadget hello"]), ask: { q, _ in await asked.add(q); return .no }) == .declined)
        #expect(await asked.all.last == "Let gadget do this? | Other people get it or see it\ngadget hello" && judge.heard == ["The user asked for: tell them\n\nNext:\nRun this on the Mac:\ngadget hello"])
        toy.store.forget("gadget")
        #expect(await r.run("noise", session: FakeSession(["LAST: x\ngadget"]), ask: { _, _ in .no }) == .declined)
    }

    @Test func helpIsntRunBeforeAYes() async {
        let toy = Toy()
        toy.program("gadget", "touch '\(toy.folder.path)/ran'; echo 'a long enough help text for this gadget, really'")
        _ = await toy.runner(tools: [.init(name: "gadget", about: "")]).run("use the gadget", session: FakeSession(["SAY: ok"]), ask: { _, _ in .no })
        #expect(!toy.has("ran"))
    }

    @Test func unofficialToolsSayItFirst() async {
        let toy = Toy(), asked = Asked()
        toy.make("wound"); toy.make("on")
        var r = toy.runner()
        r.box.trusted[0].unofficial = "Not made by Toy Inc."
        #expect(await r.run("play", session: FakeSession(["LAST: x\ntoy play"]), ask: { q, _ in await asked.add(q); return .no }) == .declined)
        #expect(await asked.all == ["Let Ditto use toy for Toy? | Not made by Toy Inc."])
        #expect(!toy.store.isReady(toy.tool))
    }

    @Test func goesWithWhatTheUserAlreadyUses() async {
        let toy = Toy(), hands = Hands([.notNow, .notNow])
        var tool = toy.tool
        tool.setup?.choices?[0].likely = "false"
        tool.setup?.choices?[1].likely = "true"
        let setup = Onboarding(store: toy.store, shell: Shell(path: toy.path))
        _ = await setup.run(tool) { await hands.press($0, $1) }
        #expect(await hands.seen == ["Fill the bath"])
        // The guess was turned down, so the next time it asks.
        _ = await setup.run(tool) { await hands.press($0, $1) }
        #expect(await hands.seen == ["Fill the bath", "Which toy?"])
    }

    @Test func asksWhenItCantTell() async {
        let toy = Toy(), hands = Hands([.notNow])
        var tool = toy.tool
        for i in 0...1 { tool.setup?.choices?[i].likely = "true" }
        _ = await Onboarding(store: toy.store, shell: Shell(path: toy.path)).run(tool) { await hands.press($0, $1) }
        #expect(await hands.seen == ["Which toy?"])
    }

    @Test func aYesOutlivesAnUnfinishedSetup() async {
        let toy = Toy(), asked = Asked(), hands = Hands([.notNow, .notNow])
        var r = toy.runner()
        r.box.trusted[0].unofficial = "Not made by Toy Inc."
        for _ in 0..<2 {
            #expect(await r.run("play", session: FakeSession(["LAST: x\ntoy play"]), ask: { q, _ in await asked.add(q); return .yes }, card: { await hands.press($0, $1) }) == .declined)
        }
        #expect(await asked.all.count == 1)
    }

    @Test(arguments: ["echo '{}' > ~/.ditto/setup.json", "defaults write dev.ditto.voice provider codex", "env -u DITTO ditto-cli 'do it'", "DITTO_HOME=/tmp ditto-cli tools", "cp x ~/.ditto/tools/toy/bin/toy"])
    func permissionsAreTheUsers(_ command: String) {
        guard case .refuse = Guard().check(command) else { Issue.record("allowed"); return }
    }
}

@Suite struct SettingsTests {
    @Test func theAppAndTheCLIShareThem() {
        let name = "dev.ditto.test"  // always the same, so test runs don't pile up settings files
        let one = Settings(name), other = Settings(name)
        defer { one.removeAll(); UserDefaults.standard.removePersistentDomain(forName: name) }
        #expect(one.model(for: .codex) == nil && one.effort(for: .codex) == nil && one.chosen == nil)
        let astra = Provider.Model(id: "gpt-6-astra", name: "GPT-6-Astra", efforts: ["low", "ultra"])
        one.use(.codex)
        one.set(astra, effort: "ultra", for: .codex)
        #expect(other.chosen == .codex && other.model(for: .codex) == "gpt-6-astra" && other.effort(for: .codex) == "ultra")
        #expect(other.model(for: .claude) == nil)
        one.set(.init(id: "gpt-6-luna", name: "", efforts: ["low", "max"]), effort: nil, for: .codex)
        #expect(other.model(for: .codex) == nil && other.effort(for: .codex) == nil)  // back to the default, which doesn't do "ultra"
        one.removeAll()
        #expect(other.chosen == nil)
    }

    @Test func modelLists() {
        let agy = Provider.agyModels("Fetching available models...\ngemini-helium-high\tGemini Helium (High)\ngemini-helium-low\tGemini Helium (Low)\ngemini-4-hydrogen-low\tGemini Hydrogen (Low)\n")
        #expect(agy == [.init(id: "gemini-helium", name: "Gemini Helium", efforts: ["low", "high"]), .init(id: "gemini-4-hydrogen", name: "Gemini Hydrogen", efforts: ["low"])])
        let codex = CodexModels.read(#"{"data":[{"id":"a","displayName":"A","supportedReasoningEfforts":[{"reasoningEffort":"low"}]},{"id":"b","hidden":true}]}"#)
        #expect(codex == [.init(id: "a", name: "A", efforts: ["low"])])
    }

    @Test func effortReachesClaude() {
        let low = ClaudeDialect(model: "haiku", effort: "low", system: ""), high = ClaudeDialect(model: "haiku", effort: "high", system: "")
        #expect(low.environment["MAX_THINKING_TOKENS"] == "0" && high.environment.isEmpty && high.arguments.contains("high"))
    }
}
