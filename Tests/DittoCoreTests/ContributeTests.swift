import Foundation
import Testing
@testable import DittoCore

@Suite struct ContributeTests {
    private func entry(_ id: String, _ more: String = "", examples: String? = nil, notes: String = "Say `mytool do` for all of it.") throws -> URL {
        let folder = temporary("entry").appending(path: id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let two = examples ?? #"[{ "say": "do the thing", "expect": ["do"] }, { "say": "undo the thing", "expect": ["undo"] }]"#
        try #"{ "name": "My Tool", "commands": ["mytool"], "about": "Does things for a test", "website": "https://example.com", "license": "MIT", "words": ["thing"], "install": { "brew": "mytool" }\#(more), "examples": \#(two) }"#
            .write(to: folder.appending(path: "tool.json"), atomically: true, encoding: .utf8)
        try notes.write(to: folder.appending(path: "notes.md"), atomically: true, encoding: .utf8)
        return folder
    }

    @Test(arguments: Catalog.entries(in: Catalog.folder)) func everyToolOnTheListIsReady(_ folder: URL) throws { _ = try Catalog.check(folder) }

    @Test func anEntryForEverybodyNeedsExamplesAndRulesThatCanMatch() throws {
        _ = try Catalog.check(entry("mytool", #", "refuse": ["auth login", "--exec", "*%pipe%", "/-+if[0-9]*/", ""], "env": { "MYTOOL_QUIET": "1" }, "download": "1.5 GB""#))
        for (more, examples) in [("", "[]"), ("", #"[{ "say": "do the thing", "expect": [] }, { "say": "undo the thing", "expect": ["undo"] }]"#),
                                 (#", "refuse": ["anything that deletes files for good."]"#, nil as String?), ("", #"[{ "say": "do it", "expect": ["do"] }, { "say": "undo the thing", "expect": ["undo"], "files": ["../../x"] }]"#)] {
            let folder = try entry("mytool", more, examples: examples)
            #expect(throws: Catalog.Problem.self) { try Catalog.check(folder) }
            #expect(throws: Never.self) { try Catalog.read(folder) }  // it still works for whoever is trying it out
        }
        // These would be dangerous for one person too.
        for more in [#", "env": { "PATH": "/tmp" }"#, #", "env": { "DYLD_INSERT_LIBRARIES": "/tmp/x" }"#, #", "env": { "MYTOOL_X": "a\nb" }"#, #", "refuse": ["/-+(if/"]"#, #", "refuse": ["/usr"]"#, #", "download": "a lot""#] {
            let folder = try entry("mytool", more)
            #expect(throws: Catalog.Problem.self, "\(more)") { try Catalog.read(folder) }
        }
    }

    @Test func anExampleSaysWhatWentWrong() {
        let e = Trusted.Example(say: "make it a gif", expect: ["clip.mov", ".gif|.webp"])
        #expect(e.problem(calls: ["ffmpeg -i /x/CLIP.mov out.webp"], asked: []) == nil)
        #expect(e.problem(calls: ["ffmpeg -i clip.mov out.mp4", "ffmpeg -i other.mov a.gif"], asked: []) != nil)
        #expect(e.problem(calls: [], asked: ["ffmpeg -i clip.mov a.gif"]) != nil)
        let push = Trusted.Example(say: "push it", expect: ["push"], asks: true)
        #expect(push.problem(calls: [], asked: ["git push"]) == nil)
        #expect(push.problem(calls: ["git push"], asked: []) == "it ran without asking")
    }

    @Test func whatIsSuggestedIsAllThereAndNothingElse() throws {
        let home = NSHomeDirectory()
        let folder = try entry("mytool", notes: "Say `mytool do`, with C++ too. Tried in \(home)/Desktop.")
        let tool = try Catalog.check(folder), s = Suggestion(tool, in: folder)
        let text = try #require(s.entry)
        #expect(text.contains("\"mytool\"") && text.contains("~/Desktop") && !text.contains(home) && !s.isTooLong)
        #expect(s.form.absoluteString.hasPrefix("https://github.com/dejesusbg/ditto/issues/new?template=tool.yml") && s.form.absoluteString.contains("C%2B%2B"))
        #expect(!s.form.absoluteString.contains(NSUserName()))
        let long = try entry("mytool", notes: String(repeating: "Say `mytool do`. ", count: 290))
        let big = Suggestion(try Catalog.read(long), in: long)
        #expect(big.isTooLong && !big.form.absoluteString.contains("Say"))
    }

    // MARK: The rules of the newest tools

    private func check(_ id: String, _ command: String) throws -> Guard.Verdict {
        Guard(trusted: [try Catalog.read(Catalog.folder.appending(path: id))]).check(command)
    }

    @Test(arguments: [
        #"exiftool -if 'system("x")' a.jpg"#, #"exiftool -IF2 '1' a.jpg"#, "exiftool -p '$filename' a.jpg", #"exiftool -p- '${filename;system "x"}' a.jpg"#, "exiftool -api Filter='x' a.jpg",
        "exiftool -@ args.txt", "exiftool -config x.pl a.jpg", "exiftool --config x.pl a.jpg", "exiftool -w! txt a.jpg", "exiftool -W+ %f.txt a.jpg", "exiftool -textOut! txt a.jpg", "exiftool -execute3 a.jpg",
        "exiftool -delete_original! a.jpg", "exiftool -stay_open True -@ -",
        #"exiftool '-comment<${model;s/x/y/}' a.jpg"#, #"exiftool "-filename<\${DateTimeOriginal; system('x')}" a.jpg"#, "exiftool -userParam x=1 a.jpg",
        "officecli", "officecli install", "officecli skills install", "officecli mcp claude", "officecli config autoUpdate true", "officecli plugins list", "officecli watch a.pptx", "officecli --json open a.pptx", "officecli view a.pptx html --browser",
    ]) func whatRunsCodeOrChangesOtherAppsIsRefused(_ command: String) throws {
        guard case .refuse = try check(command.hasPrefix("exif") ? "exiftool" : "office", command) else { Issue.record("\(command) isn't refused"); return }
    }

    @Test(arguments: [
        "exiftool -s -n -GPSPosition a.jpg", "exiftool -overwrite_original -P -gps:all= -xmp:geotag= *.jpg", #"exiftool -d "%Y-%m-%d %H.%M.%S%%-c.%%e" "-filename<DateTimeOriginal" *.jpg"#, #"exiftool "-AllDates+=1:00" *.jpg"#,
        "exiftool -WhiteBalance -ISO -PNG:all a.png", "exiftool -all= -tagsfromfile @ -orientation -icc_profile a.jpg", #"exiftool -Title="If I use it; again" a.pdf"#,
        "blueutil --paired", #"blueutil --connect "AirPods Pro""#, "blueutil --power 0", "SwitchAudioSource -t input -m mute", "qrencode -o /tmp/none/new.png -s 12 'https://example.com'",
        "officecli view a.xlsx text", "officecli get a.xlsx /Sheet1/B2", "officecli set a.xlsx /Sheet1/B2 --prop value=1500", "officecli create /tmp/none/a.pptx", "officecli help xlsx set cell", "git -C /tmp config --get remote.origin.url",
    ]) func whatPeopleAskForGoesAhead(_ command: String) throws {
        let id = ["exiftool": "exiftool", "blueutil": "bluetooth", "SwitchAudioSource": "sound", "qrencode": "qr", "officecli": "office", "git": "git"][String(command.split(separator: " ")[0])]!
        #expect(try check(id, command) == .ok)
    }

    @Test(arguments: ["blueutil --unpair 'WH-1000XM5'", "officecli raw-set a.docx /document --xpath x --action remove", "officecli create a.pptx --force", "git config remote.origin.url x", "git config --unset user.name"])
    func whatCannotBeTakenBackAsks(_ command: String) throws {
        let id = command.hasPrefix("blue") ? "bluetooth" : command.hasPrefix("git") ? "git" : "office"
        guard case .confirm = try check(id, command) else { Issue.record("\(command) doesn't ask"); return }
    }

    @Test func aCodeNeverReplacesAPicture() throws {
        let file = temporary("qr").appending(path: "menu.png")
        try "a picture".write(to: file, atomically: true, encoding: .utf8)
        guard case .fix = try check("qr", "qrencode -o '\(file.path)' hello") else { Issue.record("it would write over it"); return }
    }
}
