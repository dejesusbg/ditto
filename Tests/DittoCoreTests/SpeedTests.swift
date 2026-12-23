import Foundation
import Testing
@testable import DittoCore

@Suite struct AgainTests {
    private func recipes() -> Recipes { Recipes(file: FileManager.default.temporaryDirectory.appending(path: "ditto-worked-\(UUID().uuidString).jsonl")) }
    private func runner() -> Runner {
        let r = recipes()
        return Runner(box: Toolbox(tools: [], apps: []), shell: Shell(path: "/usr/bin:/bin", timeout: 10), recipes: r, setups: SetupStore(file: r.file.appendingPathExtension("setup")))
    }

    @Test func everydayRequestsNeedNoModelFromTheFirstDay() {
        for (said, open, part) in [("Skip this song.", ["Spotify"], "\"Spotify\" to next track"), ("Pasa la canción, por favor", ["Finder", "Music"], "\"Music\" to next track"),
                                   ("Hey Ditto, turn it up a little", [], "+ 12"), ("Súbele", [], "+ 12"), ("What’s playing?", ["Spotify"], "current track"), ("turn off dark mode", [], "dark mode to false"), ("And turn on dark mode.", [], "dark mode to true")] {
            let known = Basics.known(said, open: open)
            #expect(known?.command.contains(part) == true, "\(said)")
            #expect(Guard(trusted: [], allowed: []).check(known?.command ?? "rm x") == .ok, "\(said)")
        }
        // Nothing plays, or it's about something else.
        for (said, open) in [("skip this song", ["Finder"]), ("skip the first page", ["Spotify"]), ("play", ["Spotify"]), ("next", ["Spotify"]), ("turn it up to 80", []), ("please", []), ("", [])] { #expect(Basics.known(said, open: open) == nil, "\(said)") }
    }

    @Test func whatTheUserTaughtComesBeforeTheBasics() {
        let file = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).jsonl")
        var runner = Runner(box: Toolbox(tools: [], apps: []), shell: Shell(path: "/usr/bin:/bin"), recipes: Recipes(file: file))
        runner.open = { ["Spotify", "Music"] }
        #expect(runner.proven("skip this song")?.command.contains("Spotify") == true)
        runner.recipes.add(.init(request: "Skip this song", command: "osascript -e 'tell application \"Music\" to next track'"))
        #expect(runner.proven("skip this song") == nil)
    }

    @Test func provenAfterTheSameCommandTwice() {
        let r = recipes(), skip = Recipes.Entry(request: "Flip it over.", command: "osascript -e 'pause'", say: "Flipped")
        r.add(skip)
        #expect(r.proven(for: "flip it over") == nil)
        r.add(skip); r.add(skip)
        #expect(r.proven(for: "flip it over")?.say == "Flipped" && r.all().count == 2)
        // Another command for the same words: neither is sure any more.
        r.add(.init(request: "flip it over", command: "osascript -e 'play'", say: "Flipped"))
        #expect(r.proven(for: "flip it over") == nil)
        r.add(skip); r.add(skip)
        #expect(r.proven(for: "flip it over") != nil)
        r.doubt("Flip it over")
        #expect(r.proven(for: "flip it over") == nil && r.similar(to: "flip it over").count == 2)
    }

    @Test func oneNumberMayDiffer() {
        let r = recipes()
        for n in ["30", "55"] { r.add(.init(request: "Make it \(n)% loud", command: "osascript -e 'set volume output volume \(n)'", say: "Volume at \(n)%")) }
        #expect(r.proven(for: "make it 80% loud") == .init(request: "Make it 55% loud", command: "osascript -e 'set volume output volume 80'", say: "Volume at 80%"))
        // Which of them is the user's number?
        for _ in 0..<2 { r.add(.init(request: "the first 5 of them", command: "head -5 a | cut -c1-5", say: "{output}")) }
        #expect(r.proven(for: "the first 5 of them") != nil && r.proven(for: "the first 7 of them") == nil)
    }

    @Test func theSameWords() {
        #expect(Recipes.shape("Skip this song.") == Recipes.shape("skip this song"))
        #expect(Recipes.shape("Set it to 30%.") == ("set it to #%", "30"))
        for (a, b) in [("what's 2+5", "what's 2-5"), ("what's 2.5 in cm", "what's 25 in cm"), ("make it 5 of 10", "make it 5 of 20")] { #expect(Recipes.shape(a) != Recipes.shape(b)) }
    }

    @Test func thatIsSomethingElseEveryTime() {
        for (r, c) in [("Open that PDF", "open ~/a.pdf"), ("how big is it", "du -sh ~/a.pdf"), ("Ábrelo", "open ~/a.pdf"), ("play this again", "osascript -e 'play track \"x\"'")] { #expect(Recipes.points(r, c)) }
        for (r, c) in [("skip this song", "osascript -e 'next track'"), ("open my last PDF", "open ~/a.pdf")] { #expect(!Recipes.points(r, c)) }
        for r in ["No, the other one", "that’s not it", "I said thirty"] { #expect(Recipes.corrects(r)) }
        #expect(!Recipes.corrects("note that I need milk"))
    }

    @Test func aDateIsNoUseTomorrow() {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 23))!
        for c in ["find ~ -newermt 2026-12-20", "python3 -c 'print(25 - 23)'", "echo Tuesday"] { #expect(Recipes.isDated(c, for: "x", now: now)) }
        #expect(!Recipes.isDated("osascript -e 'set volume output volume 23'", for: "volume to 23%", now: now))
        #expect(!Recipes.isDated("df -h / | awk 'NR==2 {print $4}'", for: "x", now: now))
    }

    @Test(arguments: [
        "osascript -e 'tell application \"Spotify\" to next track'", "osascript -e 'set volume output volume 30'", "df -h / | awk 'NR==2 {print $4 \"B\"}'",
        "osascript -e 'tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode'", "open -g -a Spotify", "open https://github.com",
        "osascript <<'E'\ntell application \"Spotify\"\n  set sound volume to 40\n  play track \"spotify:track:1\"\nend tell\nE", "open \"$(ls -t ~/Downloads/*.pdf | head -1)\"",
    ]) func fineAgain(_ c: String) { #expect(Guard().canRepeat(c)) }

    /// Even those that don't ask the first time.
    @Test(arguments: [
        "osascript -e 'tell application \"Messages\" to send \"hi\" to buddy \"x\"'", "osascript -e 'tell application \"Notes\" to make new note with properties {name:\"x\"}'",
        "osascript -e 'tell application \"Notes\" to set body of note \"a\" to \"b\"'", "osascript -e 'tell application \"Finder\" to close every window'", "osascript a.scpt",
        "osascript -e \"tell application \\\"$(touch x)\\\" to pause\"", "osascript -e 'do shell script \"touch x\"'", "osascript -e 'pause' -e 'delete track 1'",
        "osascript -l JavaScript -e 'Application(\"Music\").pause()'", "rm a", "trash a", "mv -n a b", "cp -n a b", "mkdir a", "echo hi > a", "echo 4", "sips -Z 200 a.png --out b.png",
        "open 'whatsapp://send?text=hi'", "open -g x && touch y", "curl -s https://x.co", "git push", "gh issue create -t x", "defaults write com.apple.dock autohide -bool true",
    ]) func neverFromMemory(_ c: String) { #expect(!Guard().canRepeat(c)) }

    @Test func theThirdTimeNeedsNoModel() async {
        let r = runner(), reply = "LAST: {output} is your shell (new)\nbasename /bin/zsh"
        func ask(_ request: String, _ replies: [String]) async -> (Runner.Outcome, turns: Int) {
            let s = FakeSession(replies)
            return (await r.run(request, session: s, ask: { _, _ in .no }), s.heard.count)
        }
        for turns in [1, 1, 0] {
            #expect(await ask("Which shell have I got?", [reply]) == (.done("zsh is your shell"), turns))
            // Asked again at once, it may have been wrong.
            if turns == 0 { #expect(await ask("which shell have I got", [reply]).turns == 1) }
            _ = await ask("Say hi", ["SAY: hi"])
        }
        #expect(await ask("which shell have I got", [reply]).turns == 0)
        // "No, not that one": what came before goes to the model again.
        _ = await ask("no, the other one", ["LAST: Bash\nbasename /bin/bash"])
        #expect(await ask("which shell have I got", [reply]).turns == 1)
    }

    @Test func aYesIsNeverRemembered() async throws {
        // A stand-in, so the Mac's volume stays as it is.
        let bin = FileManager.default.temporaryDirectory.appending(path: "ditto-bin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: bin.appending(path: "osascript"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "osascript").path)
        let setups = SetupStore(file: bin.appending(path: "setup")), asked = Asked()
        setups.allow("osascript")
        let r = Runner(box: Toolbox(tools: [], apps: []), shell: Shell(path: bin.path + ":/usr/bin:/bin", timeout: 10), recipes: recipes(), setups: setups)
        for _ in 0..<3 {
            let s = FakeSession(["ASK: Set the volume to 30? (new)\nosascript -e 'set volume output volume 30'"])
            #expect(await r.run("volume at 30", session: s, ask: { q, _ in await asked.add(q); return .yes }) == .done("Done"))
            #expect(s.heard.count == 1)
        }
        #expect(await asked.all.count == 3)
    }

    @Test func onlyAPlainAnswerSkipsTheModel() async {
        let r = runner()
        for _ in 0..<3 {
            let s = FakeSession(["LAST: Found {output}\nseq 3"])
            _ = await r.run("how many are there now", session: s, ask: { _, _ in .no })
            #expect(s.heard.count == 1)
        }
    }
}

@Suite struct HeadStartTests {
    @Test func theSameWordsKeepTheAnswer() async throws {
        let first = FakeSession(["SAY: hi", "SAY: more"]), spare = FakeSession(["SAY: no"])
        let s = HeadStart(first)
        s.begin("hello", spare: spare)
        #expect(try await s.ask("hello") == "SAY: hi")
        #expect(try await s.ask("and then") == "SAY: more")
        #expect(first.heard == ["hello", "and then"] && spare.heard.isEmpty)
    }

    @Test func otherWordsGetASessionOfTheirOwn() async throws {
        let first = FakeSession(["RUN: Deleting\nrm x"]), spare = FakeSession(["SAY: right", "SAY: still"])
        let s = HeadStart(first)
        s.begin("remove it", spare: spare)
        #expect(try await s.ask("move it") == "SAY: right")
        #expect(try await s.ask("and then") == "SAY: still")
        #expect(spare.heard == ["move it", "and then"])
    }
}
