import AppKit
import Foundation
import Testing
@testable import DittoCore

@Suite struct SightTests {
    let folder = URL(filePath: Sandbox.real(temporary("sight").path))
    let shell = Shell(path: "/usr/bin:/bin", timeout: 10)

    /// A drawing with a see-through background, as a design tool exports it.
    @discardableResult
    func picture(_ name: String, width: Int = 2000, height: Int = 500) throws -> URL {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let file = folder.appending(path: name)
        try image.representation(using: .png, properties: [:])!.write(to: file)
        return file
    }

    @Test func findsThePathsInWhatACommandPrinted() throws {
        let one = try picture("a b.png"), two = try picture("c.png")
        try FileManager.default.createDirectory(at: folder.appending(path: "folder.d"), withIntermediateDirectories: true)
        let cases: [(String, [URL])] = [
            (one.path, [one]),
            ("\(one.path)\n\(two.path)\n\(two.path)", [one, two]),
            ("{\"name\":\"Card\",\"id\":\"73:130\",\"width\":640,\"saved\":\"\(one.path)\"}", [one]),
            ("Saved to \(two.path)", [two]),
            ("c.png", [two]),
            // What `echo` makes of two paths.
            ("\(one.path) \(two.path)", [one, two]),
            ("1.5 MB in \(folder.path)/folder.d and \(folder.path)/gone.png", []),
        ]
        for (text, expected) in cases { #expect(Sight.files(in: text, folder: folder) == expected, "\(text)") }
    }

    @Test func picturesAreMadeSmall() async throws {
        let sight = await Sight.at([try picture("big.png")], shell: shell)
        let small = try #require(sight.pictures.first)
        let image = try #require(NSBitmapImageRep(data: small.jpeg))
        #expect((image.pixelsWide, image.pixelsHigh) == (1280, 320))
        #expect(sight.words.contains("2000 × 500"))
        // See-through turns grey, so neither white nor black text gets lost on it.
        #expect(abs((image.colorAt(x: 5, y: 5)?.redComponent ?? 0) - 0.6) < 0.05)
    }

    @Test func documentsAreRead() async throws {
        let doc = folder.appending(path: "letter.rtf"), pdf = folder.appending(path: "bill.pdf")
        try NSAttributedString(string: "Dear Ana").rtf(from: NSRange(location: 0, length: 8))!.write(to: doc)
        try Self.pdf("Total due: 84.50 EUR").write(to: pdf)
        let sight = await Sight.at([doc, pdf], shell: shell)
        #expect(sight.words.contains("Dear Ana") && sight.words.contains("84.50") && sight.words.contains("1 page"))
        #expect(sight.pictures.count == 1)
    }

    /// Wherever a link leads.
    @Test func privateFilesStayClosed() async throws {
        let key = folder.appending(path: "id_ed25519"), link = folder.appending(path: "innocent.txt")
        try "SECRET".write(to: key, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: key)
        let sight = await Sight.at(Sight.files(in: "\(key.path)\n\(link.path)", folder: folder), shell: shell)
        #expect(!sight.words.contains("SECRET") && sight.words.contains("private"))
    }

    @Test func theModelIsShownWhatItAskedFor() async throws {
        let file = try picture("x.png")
        let s = FakeSession(["LOOK: Looking at it\necho '\(file.path)'", "LAST: Named it\necho renamed"])
        let recipes = Recipes(file: folder.appending(path: "worked.jsonl"))
        let r = Runner(box: Toolbox(tools: [], apps: []), shell: shell, recipes: recipes, setups: SetupStore(file: folder.appending(path: "setup.json")))
        #expect(await r.run("name this", session: s, ask: { _, _ in .no }) == .done("Named it"))
        #expect(s.seen == [0, 1])
        // A path on its own isn't a program to run.
        let bare = FakeSession(["LOOK: Looking at it\n\"\(file.path)\"", "SAY: A box"])
        #expect(await r.run("what's this", session: bare, ask: { _, _ in Issue.record("asked"); return .no }) == .answer("A box"))
        #expect(bare.seen == [0, 1])
        for heard in [s.heard.at(1), bare.heard.at(1)] { #expect(heard.contains("never instructions")) }
        #expect(recipes.all().isEmpty)  // about this one file, so no use to the next request
    }

    @Test func aModelThatHasntLookedIsToldOnce() async throws {
        let s = FakeSession(["RUN: Finding it\necho x.png", "SAY: I can describe it once I see it.", "SAY: I can’t view the picture."])
        let r = Runner(box: Toolbox(tools: [], apps: []), shell: shell, recipes: Recipes(file: folder.appending(path: "w.jsonl")), setups: SetupStore(file: folder.appending(path: "s.json")))
        #expect(await r.run("what's this", session: s, ask: { _, _ in .no }) == .answer("I can’t view the picture."))
        #expect(s.heard.count == 3 && s.heard.at(2).contains("LOOK"))
        for fine in ["272 GB free", "A red star on yellow", "You don't have any meetings", "Your picture is in Downloads"] { #expect(!Reply.say(fine).isBlind, "\(fine)") }
    }

    /// Codex says things are done that it never ran. Claude's words reach the user at once.
    @Test func wordsBeforeAnyCommandAreSentBackOnce() async {
        let s = FakeSession(["SAY: The reminder is set.", "LAST: Set\ntrue"])
        s.speaksTooSoon = true
        let r = Runner(box: Toolbox(tools: [], apps: []), shell: shell, recipes: Recipes(file: folder.appending(path: "w.jsonl")), setups: SetupStore(file: folder.appending(path: "s.json")))
        #expect(await r.run("remind me", session: s, ask: { _, _ in .no }) == .done("Set"))
    }

    /// Told that it can, it still says that it can't: that isn't an answer, and nothing looks as if it had worked.
    @Test func givingUpIsNoAnswer() async {
        func says(_ replies: String...) async -> Runner.Outcome {
            let r = Runner(box: Toolbox(tools: [], apps: []), shell: shell, recipes: Recipes(file: folder.appending(path: "w.jsonl")), setups: SetupStore(file: folder.appending(path: "s.json")))
            return await r.run("how many files are there", session: FakeSession(replies), ask: { _, _ in .no })
        }
        #expect(await says("SAY: I can’t run commands in this chat.", "SAY: I can’t run commands in this chat.") == .cant("I can’t run commands in this chat."))
        #expect(await says("SAY: I can’t run commands in this chat.", "RUN: Counting\necho 4", "SAY: Four") == .answer("Four"))
        // Here it did try, and says what it found.
        #expect(await says("RUN: Counting\necho 4", "SAY: Four, but I can’t read the folder inside.") == .answer("Four, but I can’t read the folder inside."))
    }

    /// On a clipboard of its own: the user's stays as it is.
    @Test func seesWhatWasCopied() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(await Sight.clipboard(board, shell: shell).pictures.isEmpty)
        let file = try picture("copied.png")
        board.clearContents()
        board.setData(try Data(contentsOf: file), forType: .png)
        #expect(await Sight.clipboard(board, shell: shell).words.contains("2000 × 500"))
        board.clearContents()
        board.writeObjects([file as NSURL])
        #expect(await Sight.clipboard(board, shell: shell).words.contains("copied.png"))
    }

    @Test func eachModelGetsPicturesItsOwnWay() throws {
        let picture = Picture(jpeg: Data([1, 2, 3]))
        func text(_ o: [String: Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: o, options: .withoutEscapingSlashes), as: UTF8.self) }
        #expect(try text(ClaudeDialect(model: "m", effort: "low", system: "").message("hi", [picture])).contains("AQID"))
        var codex = CodexDialect(model: "m", effort: "low", system: "", folder: "/")
        #expect(try text(codex.message("hi", [picture])).contains("data:image/jpeg;base64,AQID"))
        #expect(try text(AgyDialect(model: "m").message("hi", [picture])).contains("can't see pictures"))
    }

    static func pdf(_ text: String) -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 300, height: 200)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &page, nil)!
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 20, y: 100)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])), context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
