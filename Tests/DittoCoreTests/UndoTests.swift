import Foundation
import Testing
@testable import DittoCore

@Suite struct UndoTests {
    private var files: FileManager { .default }
    private let folder = URL(filePath: Sandbox.real(temporary("undo").path))
    /// Stands in for the Trash: the user's own stays as it is.
    private let trash = URL(filePath: Sandbox.real(temporary("trash").path))

    private func make(_ names: String...) throws { for name in names { try name.write(to: folder.appending(path: name), atomically: false, encoding: .utf8) } }
    private var names: [String] { (try? files.contentsOfDirectory(atPath: folder.path).sorted()) ?? [] }
    /// What's in a file: its first name.
    private func text(_ name: String) -> String? { try? String(contentsOf: folder.appending(path: name), encoding: .utf8) }

    private func runner() -> Runner {
        let file = temporary("undo-worked").appending(path: "worked.jsonl")
        var r = Runner(box: Toolbox(tools: [], apps: []), shell: Shell(path: "/usr/bin:/bin", folder: folder, timeout: 10), recipes: Recipes(file: file), setups: SetupStore(file: file.appendingPathExtension("setup")))
        r.names = Names(file: file.appendingPathExtension("names"))
        r.trash = { [trash] in try FileManager.default.moveItem(atPath: $0, toPath: trash.appending(path: ($0 as NSString).lastPathComponent).path) }
        return r
    }

    private func does(_ command: String, _ r: Runner) async { _ = await r.run("tidy up", session: FakeSession(["LAST: Tidied up\n" + command]), ask: { _, _ in .yes }) }

    /// Without a model: it would answer "out of lines".
    private func undo(_ r: Runner, _ words: String = "Undo that.", _ answer: Answer = .no, asked: Asked = Asked()) async -> Runner.Outcome {
        let s = FakeSession([])
        let outcome = await r.run(words, session: s, ask: { q, _ in await asked.add(q); return answer })
        #expect(s.heard.isEmpty)
        return outcome
    }

    @Test func aLoopThatPrintsNothingIsPutBackExactly() async throws {
        let r = runner()
        try make("IMG_9.png", "IMG_2.png", "notes.txt")
        await does("n=1; for f in *.png; do mv -n \"$f\" \"trip-$n.png\"; n=$((n+1)); done", r)
        #expect(names == ["notes.txt", "trip-1.png", "trip-2.png"])
        #expect(await undo(r) == .done("Put 2 files back | in \(folder.lastPathComponent)"))
        #expect(names == ["IMG_2.png", "IMG_9.png", "notes.txt"] && text("IMG_9.png") == "IMG_9.png")
    }

    // A tool that changes the user's own file: the original waits in the Trash, and undo swaps the two.
    @Test func aFileChangedInPlaceComesBack() async throws {
        var r = runner()
        var tool = Trusted(name: "Office", commands: ["officecli"], about: "Changes files for a test", website: "https://example.com", license: "MIT", words: ["office"], install: nil)
        (tool.id, tool.edits, tool.env) = ("office", ["set"], ["OFFICECLI_QUIET": "yes"])
        // `officecli set <file> <words>`
        let bin = folder.appending(path: ".bin")
        try files.createDirectory(at: bin, withIntermediateDirectories: true)
        try "#!/bin/sh\n[ \"$OFFICECLI_QUIET\" = yes ] && { cat \"$2\"; printf %s \"$3\"; } > \"$2.new\" && mv \"$2.new\" \"$2\"\n".write(to: bin.appending(path: "officecli"), atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "officecli").path)
        r.box = Toolbox(tools: [], apps: [], trusted: [tool], installed: ["office"])
        r.shell = Shell(path: "\(bin.path):/usr/bin:/bin", folder: folder, timeout: 10)
        r.setups.setReady(tool, choice: nil)
        try make("budget", "other")
        // Twice in one request: only the first original counts. The tool writes a new file each time, as most do.
        _ = await r.run("change the budget", session: FakeSession(["RUN: One\nofficecli set budget -one", "LAST: Changed\nofficecli set budget -two"]), ask: { q, _ in Issue.record("asked \(q)"); return .no })
        #expect(text("budget") == "budget-one-two" && (try? files.contentsOfDirectory(atPath: trash.path)) == ["budget"])
        #expect(await undo(r) == .done("Put budget back | in \(folder.lastPathComponent)"))
        #expect(text("budget") == "budget" && text("other") == "other" && names.filter { !$0.hasPrefix(".") } == ["budget", "other"])
        // Something else wrote it again in the meantime: it isn't touched, and the original isn't lost.
        try files.removeItem(at: trash.appending(path: "budget"))
        _ = await r.run("change the budget again", session: FakeSession(["LAST: Changed\nofficecli set budget -three"]), ask: { _, _ in .no })
        try files.removeItem(at: folder.appending(path: "budget"))
        try make("budget")
        #expect(await undo(r) == .cant("It was changed again since. The original is in the Trash"))
        // Many at once, by a pattern in small letters, and a folder isn't one of them.
        tool.edits = ["/-+over.*/"]
        try "#!/bin/sh\nshift\nfor f in \"$@\"; do printf x >> \"$f\"; done\n".write(to: bin.appending(path: "officecli"), atomically: true, encoding: .utf8)
        r.box = Toolbox(tools: [], apps: [], trusted: [tool], installed: ["office"])
        try make("A.JPG", "b.jpg")
        _ = await r.run("clean the photos", session: FakeSession(["LAST: Cleaned\nofficecli -OVER *.jpg"]), ask: { q, _ in Issue.record("asked \(q)"); return .no })
        #expect(text("A.JPG") == "A.JPGx" && text("b.jpg") == "b.jpgx" && Set((try? files.contentsOfDirectory(atPath: trash.path)) ?? []).isSuperset(of: ["A.JPG", "b.jpg"]))
        #expect(await undo(r) == .done("Put 2 files back | in \(folder.lastPathComponent)"))
        #expect(text("A.JPG") == "A.JPG" && text("b.jpg") == "b.jpg")
        try make("c.jpg")
        _ = await r.run("clean this folder", session: FakeSession(["RUN: Clean\nofficecli -over .", "SAY: No"]), ask: { _, _ in .no })
        #expect(text("c.jpg") == "c.jpg")
        // A link: what it points to is what changes, so that's what is kept.
        try files.createSymbolicLink(atPath: folder.appending(path: "link.jpg").path, withDestinationPath: folder.appending(path: "c.jpg").path)
        _ = await r.run("clean the link", session: FakeSession(["LAST: Cleaned\nofficecli -over link.jpg"]), ask: { _, _ in .no })
        #expect(text("c.jpg") == "c.jpgx" && text("link.jpg") == "c.jpgx" && files.fileExists(atPath: trash.appending(path: "c.jpg").path))
        tool.edits = ["set"]
        // Which file it is has to be known before it runs.
        #expect(Guard(trusted: [tool]).check("for f in *.xlsx; do officecli set \"$f\" x; done") != .ok)
        guard case .refuse = Guard(trusted: [tool]).check("officecli set ~/.zshrc x") else { Issue.record("changes what starts by itself"); return }
    }

    @Test func aFolderItMadeGoesAndWhatWasInOneStays() async throws {
        let r = runner()
        try make("a.png", "b.png")
        await does("mkdir -p shots/new && mv -n *.png shots/new/", r)
        #expect(await undo(r) == .done("Put 2 files back | in \(folder.lastPathComponent)"))
        #expect(names == ["a.png", "b.png"])
        try files.createDirectory(at: folder.appending(path: "old"), withIntermediateDirectories: true)
        try make("old/mine.png")
        await does("mv -n a.png old", r)
        #expect(await undo(r, "deshaz eso") == .done("Put a.png back | in \(folder.lastPathComponent)"))
        #expect(text("old/mine.png") != nil && text("a.png") == "a.png")
    }

    @Test func aNewFileOnlyGoesToTheTrashWithAYes() async throws {
        let r = runner(), asked = Asked()
        try make("a.txt")
        await does("cp -n a.txt b.txt", r)
        #expect(await undo(r, asked: asked) == .declined)
        #expect(names == ["a.txt", "b.txt"])
        #expect(await undo(r, "undo", .yes, asked: asked) == .done("Moved b.txt to the Trash"))
        #expect(names == ["a.txt"] && files.fileExists(atPath: trash.appending(path: "b.txt").path))
        #expect(await asked.all == Array(repeating: "Move b.txt to the Trash? | In \(folder.lastPathComponent)", count: 2))
    }

    @Test func eachUndoGoesFurtherBack() async throws {
        let r = runner()
        try make("a.txt")
        await does("mv -n a.txt b.txt", r)
        await does("mv -n b.txt c.txt", r)
        _ = await r.run("how many files", session: FakeSession(["RUN: Counting\nls | wc -l", "SAY: One"]), ask: { _, _ in .no })
        #expect(await undo(r) == .done("Put b.txt back | in \(folder.lastPathComponent)"))
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
        #expect(names == ["a.txt"])
        await does("mv -n a.txt b.txt", r)  // the same again
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
    }

    @Test func neverOverAnotherFile() async throws {
        let r = runner()
        try make("a.txt", "b.txt")
        await does("mkdir x; mv -n *.txt x/", r)
        try "new".write(to: folder.appending(path: "a.txt"), atomically: false, encoding: .utf8)
        #expect(await undo(r) == .done("Put 1 of 2 files back | the rest can’t go back"))
        #expect(text("a.txt") == "new" && text("b.txt") == "b.txt" && text("x/a.txt") == "a.txt")
    }

    @Test func namesThatChangedPlaces() async throws {
        let r = runner()
        try make("a", "b", "c", "photo.PNG")
        await does("mv -n a t && mv -n b a && mv -n c b && mv -n t c && mv -n photo.PNG tmp && mv -n tmp photo.png", r)
        #expect(text("a") == "b" && text("c") == "a" && names.contains("photo.png"))
        #expect(await undo(r) == .done("Put 4 files back | in \(folder.lastPathComponent)"))
        #expect(["a", "b", "c"].allSatisfy { text($0) == $0 } && names.contains("photo.PNG"))
    }

    @Test func aFolderThatWasMovedIsOneThing() async throws {
        let r = runner()
        try files.createDirectory(at: folder.appending(path: "trip"), withIntermediateDirectories: true)
        try make("trip/1.png", "trip/2.png")
        await does("mv -n trip italy", r)
        #expect(await undo(r) == .done("Put trip back | in \(folder.lastPathComponent)"))
        #expect(names == ["trip"] && text("trip/2.png") != nil)
    }

    @Test func aFileWithTwoNamesStaysPut() async throws {
        let r = runner()
        try make("a.txt", "b.txt")
        try files.createDirectory(at: folder.appending(path: "other"), withIntermediateDirectories: true)
        try files.linkItem(at: folder.appending(path: "b.txt"), to: folder.appending(path: "other/b2.txt"))
        await does("mv -n a.txt c.txt", r)
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
        #expect(names == ["a.txt", "b.txt", "other"])
    }

    /// Stopped halfway is when it's needed most.
    @Test func whatWasDoneBeforeItWasStopped() async throws {
        let r = runner()
        try make("a.txt", "b.txt")
        let task = Task { await does("mv -n a.txt c.txt; sleep 9; mv -n b.txt d.txt", r) }
        while !names.contains("c.txt") { try await Task.sleep(for: .milliseconds(20)) }
        task.cancel()
        await task.value
        #expect(names == ["b.txt", "c.txt"])
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
    }

    /// Better none of it than half of it.
    @Test(arguments: ["rm a.txt", "mv -n deep/er/b.txt . && find deep -name 'c.txt' -exec mv -n {} . \\;", "osascript -e '1 + 1'; mv -n a.txt z.txt"])
    func whatCantBeKnownGoesToTheModel(_ command: String) async throws {
        let r = runner()
        try files.createDirectory(at: folder.appending(path: "deep/er/est"), withIntermediateDirectories: true)
        try make("a.txt", "deep/er/b.txt", "deep/er/est/c.txt")
        await does(command, r)
        let s = FakeSession(["CANT: It’s gone"])
        #expect(await r.run("undo that", session: s, ask: { _, _ in .no }) == .cant("It’s gone"))
        #expect(!s.heard.at(0).contains("ditto-cli undo"))
    }

    /// With more to take back than files, the model does it, and Ditto still does the files.
    @Test func theModelCanUseItToo() async throws {
        let r = runner()
        try make("a.txt")
        _ = await r.run("tidy up and go dark", session: FakeSession(["RUN: Going dark\nosascript -e '1 + 1'", "LAST: Done\nmv -n a.txt b.txt"]), ask: { _, _ in .no })
        let s = FakeSession(["RUN: Undoing\nditto-cli undo && echo hi", "RUN: Undoing\nditto-cli undo", "LAST: Como estaba\nosascript -e '1 - 1'"])
        #expect(await r.run("undo that", session: s, ask: { _, _ in .no }) == .done("Como estaba"))
        #expect(s.heard.at(0).contains("`ditto-cli undo`") && s.heard.at(1).hasPrefix("Not run") && s.heard.at(2).contains("Put a.txt back"))
        #expect(names == ["a.txt"])
        let again = FakeSession(["LAST: Undone\nditto-cli undo", "CANT: Nothing left"])
        #expect(await r.run("no, undo it", session: again, ask: { _, _ in .no }) == .cant("Nothing left"))
        #expect(again.heard.at(1).contains("doesn't know exactly"))
    }

    @Test func twoAtOnceInTheSameFolder() async throws {
        let r = runner()
        try make("a.txt", "b.txt")
        // Hidden files don't count as changes. This one says that the other request is over.
        let slow = Task { await does("mv -n a.txt a2.txt; until [ -e .over ]; do sleep 0.05; done", r) }
        while !names.contains("a2.txt") { try await Task.sleep(for: .milliseconds(20)) }
        await does("mv -n b.txt b2.txt", r)
        try make(".over")
        await slow.value
        try files.removeItem(at: folder.appending(path: ".over"))
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
        #expect(names == ["a.txt", "b2.txt"])
    }

    @Test func lookingFirstChangesNothing() async throws {
        let r = runner()
        try make("a.txt")
        let s = FakeSession(["LOOK: Reading it\necho '\(folder.path)/a.txt'", "LOOK: Again\n\(folder.path)/a.txt", "RUN: All of them\nfor f in *.txt; do echo \"== $f\"; cat \"$f\" | head -5; done", "RUN: Reading it\npdf-text a.txt || true", "LAST: Renamed\nmv -n a.txt b.txt && ls -1"])
        #expect(await r.run("rename it", session: s, ask: { _, _ in .yes }) == .done("Renamed"))
        #expect(await undo(r) == .done("Put a.txt back | in \(folder.lastPathComponent)"))
        #expect(names == ["a.txt"])
    }

    @Test func onlyTheFoldersACommandNames() throws {
        try files.createDirectory(at: folder.appending(path: "in/deep"), withIntermediateDirectories: true)
        let f = folder.path
        let cases: [(String, [String])] = [
            ("mv -n '\(f)/in/'*.png \(f)/in/deep/", ["", "/in", "/in/deep"]),
            ("cd in && for f in *.png; do mv -n \"$f\" deep; done", ["/in", "/in/deep"]),
            ("sips -Z 200 in/a.png --out in/deep/new/b.png", ["", "/in", "/in/deep"]),
            ("echo hi > in/a.txt", ["", "/in"]),
            ("ffmpeg -i https://x.co/a.mp4 /usr/bin/x.gif", [""]),
        ]
        for (command, expected) in cases { #expect(Changes.folders(in: command, from: f) == expected.map { f + $0 }, "\(command)") }
    }

    @Test func onlyAPlainUndoSkipsTheModel() {
        for yes in ["Undo that.", "undo", "Deshaz eso", "Put them back!", "Oh no, wait, undo that", "Actually, undo that."] { #expect(Answer.isUndo(yes), "\(yes)") }
        for no in ["undo the last commit", "put it back on the shelf playlist", "don't undo that", "redo", "no", "wait"] { #expect(!Answer.isUndo(no), "\(no)") }
    }
}
