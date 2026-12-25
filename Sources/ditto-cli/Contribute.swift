import AppKit
import DittoCore
import Foundation

/// For people who add a tool: `ditto-cli tools new|check|test|suggest`. What it does with what's written is in DittoCore/Contribute.swift.
extension Own {
    /// Entries that are being tried out.
    private static var drafts: URL { Toolbox.home.appending(path: "tools") }

    /// A folder, or the name of an entry: the user's own first, then the list's.
    private func folder(_ name: String) throws -> URL {
        let places = [URL(filePath: name).standardizedFileURL, Self.drafts.appending(path: name), Catalog.folder.appending(path: name)]
        guard let place = places.first(where: { FileManager.default.fileExists(atPath: $0.appending(path: "tool.json").path) }) else { throw Wrong("There's no entry called \(name). Start one: ditto-cli tools new \(name)") }
        return place
    }

    private func help(of command: String) async throws -> String {
        // Some print it as an error, some only know -h.
        let out = try await Shell(path: path, timeout: 10).run("\(Shell.quote(command)) --help 2>&1 </dev/null", limit: 60_000)
        if out.text.count > 200 { return out.text }
        let man = try await Shell(path: path, timeout: 10).run("man \(Shell.quote(command)) 2>/dev/null </dev/null | col -b", limit: 60_000)
        return man.text.count > out.text.count ? man.text : out.text
    }

    // MARK: New

    func newTool(_ name: String) async throws {
        let shell = Shell(path: path, timeout: 40), package = try await Package.find(name, shell: shell)
        let id = package.name.lowercased(), place = Self.drafts.appending(path: id)
        guard !FileManager.default.fileExists(atPath: place.path) else { throw Wrong("There's one already: \(place.path)") }
        guard !FileManager.default.fileExists(atPath: Catalog.folder.appending(path: id).path) else { throw Wrong("\(id) is on the list already") }
        let provider = settings.provider(in: path)
        print("\(provider.name) reads \(package.command)'s own help and writes the first version…")
        let session = try ModelSession(provider, path: path, model: settings.model(for: provider), effort: settings.effort(for: provider), system: Draft.system)
        defer { session.close() }
        var ask = Draft.message(package, help: try await help(of: package.command)), wrong: String?
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        for _ in 0..<3 {
            let reply = try await session.ask(ask, seeing: [])
            do {
                let files = try Draft.files(reply, package)
                try files.json.write(to: place.appending(path: "tool.json"), atomically: true, encoding: .utf8)
                try files.notes.write(to: place.appending(path: "notes.md"), atomically: true, encoding: .utf8)
                _ = try Catalog.check(place)
                wrong = nil
                break
            } catch {
                wrong = error.localizedDescription
                ask = "That can't be used: \(wrong!). The whole JSON again, with that put right."
            }
        }
        guard FileManager.default.fileExists(atPath: place.appending(path: "tool.json").path) else {
            try? FileManager.default.removeItem(at: place)
            throw Wrong("\(provider.name) didn't manage it: \(wrong ?? ""). Try again, or write it yourself: see CONTRIBUTING.md")
        }
        print("\nIt's in \(place.path):\n")
        for file in ["tool.json", "notes.md"] { print((try? String(contentsOf: place.appending(path: file), encoding: .utf8)) ?? "") }
        if let wrong { print("Still to put right: \(wrong)\n") }
        print("""
            This is only a first version. Read every line: what's wrong in it would be wrong for everyone.
            Then:
              ditto-cli tools check \(id)
                what's missing, and options worth a look
              ditto-cli tools test \(id)
                its examples, with nothing real happening
              ditto-cli --verbose "one of its examples"
                for real
              ditto-cli tools suggest \(id)
                when it works: put it forward for everyone
            """)
    }

    func checkTool(_ name: String) async throws {
        let place = try folder(name), tool = try Catalog.check(place)
        print("\(tool.id) is fine: \(tool.commands.joined(separator: ", ")), \(tool.notes.count) characters of notes, \(tool.examples!.count) examples")
        guard Shell.find(tool.commands[0], in: path) != nil else { return }
        let lines = Draft.worthALook(try await help(of: tool.commands[0]), tool)
        if !lines.isEmpty { print("\nLook these up in its manual. What runs another program or loads code belongs in \"refuse\":\n  " + lines.prefix(12).joined(separator: "\n  ")) }
    }

    // MARK: Test

    /// Each example said to Ditto, in a folder of its own. Every program that reaches an app, the network or a service is replaced by one that only
    /// writes down how it was called.
    func testTools(_ args: [String]) async throws {
        var args = args, times = 1
        if let i = args.firstIndex(of: "--times"), args.indices.contains(i + 1) { times = max(1, Int(args[i + 1]) ?? 1); args.removeSubrange(i...(i + 1)) }
        let places = try args.isEmpty ? Catalog.entries(in: Catalog.folder).sorted { $0.path < $1.path } : args.map(folder)
        let work = try places.flatMap { place in
            let tool = try Catalog.check(place)
            return (0..<times).flatMap { _ in tool.examples!.map { (tool, place, $0) } }
        }
        var fine = 0
        let results = await withTaskGroup(of: (Int, String?, Double).self) { group in
            var next = 0, all: [(Int, String?, Double)] = []
            func start() {
                guard next < work.count else { return }
                let (k, item) = (next, work[next])
                next += 1
                group.addTask {
                    let begun = Date()
                    do { return (k, try await self.tryOut(item.2, of: item.0, in: item.1), Date().timeIntervalSince(begun)) } catch { return (k, error.localizedDescription, 0) }
                }
            }
            for _ in 0..<4 { start() }
            for await one in group {
                all.append(one)
                let (tool, _, example) = work[one.0]
                print("\(one.1 == nil ? "✓" : "✗") \(tool.id): “\(example.say)”\(String(format: " (%.0f s)", one.2))\(one.1.map { "\n    " + $0.replacing("\n", with: "\n    ") } ?? "")")
                fine += one.1 == nil ? 1 : 0
                start()
            }
            return all
        }
        print("\n\(fine) of \(results.count) work")
        if fine < results.count { throw Wrong("Notes that say it more plainly often help. Try one alone with: ditto-cli --verbose --plan \"…\"") }
    }

    /// What went wrong, or nil.
    private func tryOut(_ example: Trusted.Example, of tool: Trusted, in entry: URL) async throws -> String? {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "ditto-try-\(UUID().uuidString.prefix(8))").resolvingSymlinksInPath()
        let folder = root.appending(path: "files"), programs = root.appending(path: "programs"), home = root.appending(path: "home"), log = root.appending(path: "calls")
        defer { try? files.removeItem(at: root) }
        for f in [folder, programs, home.appending(path: "tools")] { try files.createDirectory(at: f, withIntermediateDirectories: true) }
        try files.copyItem(at: entry, to: home.appending(path: "tools/\(tool.id)"))
        for f in example.files ?? [] where f.hasSuffix("/") { try files.createDirectory(at: folder.appending(path: f), withIntermediateDirectories: true) }
        for f in example.files ?? [] where !f.hasSuffix("/") { try Self.madeUp(f).write(to: folder.appending(path: f)) }
        let list = Catalog.all([home.appending(path: "tools"), Catalog.folder]), store = SetupStore(file: home.appending(path: "setup.json"))
        for t in list { store.setReady(t, choice: t.setup?.choices?.first?.id); if t.unofficial != nil { store.allow(t.id) } }
        let reaching = ["osascript", "open", "curl", "wget", "brew", "npm", "npx", "shortcuts", "pbcopy", "pbpaste", "defaults", "pmset", "say", "networksetup", "trash", "ssh", "launchctl", "killall"]
        for name in Set(list.flatMap(\.commands) + reaching) {
            let its = tool.commands.contains(name)
            if its, let prints = example.prints { try (prints + "\n").write(to: root.appending(path: "prints"), atomically: true, encoding: .utf8) }
            let script = "#!/bin/sh\n{ printf '%s ' \(name) \"$@\"; [ -t 0 ] || tr '\\n' ' '; echo; } >> '\(log.path)'\n\(its && example.prints != nil ? "cat '\(root.path)/prints'\n" : "")"
            let file = programs.appending(path: name)
            try script.write(to: file, atomically: true, encoding: .utf8)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
            if !list.contains(where: { $0.commands.contains(name) }) { store.allow(name) }
        }
        // Ditto asks a login shell for the PATH, and this one has the stand-ins first.
        try "export PATH='\(programs.path)':'\(path)'\n".write(to: root.appending(path: ".zshrc"), atomically: true, encoding: .utf8)

        let process = Process(), out = root.appending(path: "out")
        files.createFile(atPath: out.path, contents: nil)
        let provider = settings.provider(in: path)
        process.executableURL = Bundle.main.executableURL
        var arguments = ["--fresh", "--verbose", "--with", provider.rawValue]
        for (flag, value) in [("--model", settings.model(for: provider)), ("--effort", settings.effort(for: provider)), ("--front", example.front)] {
            if let value { arguments += [flag, value] }
        }
        process.arguments = arguments + [example.say.replacing("{folder}", with: folder.path)]
        process.environment = ProcessInfo.processInfo.environment.merging(["ZDOTDIR": root.path, "DITTO_HOME": home.path, "DITTO_SETTINGS": "\(Settings.domain).tries", "DITTO_ONLY_WRITES": root.path]) { $1 }
        // Nobody's there to answer, so every question ends with "Left alone".
        process.standardInput = FileHandle.nullDevice
        let handle = try FileHandle(forWritingTo: out)
        (process.standardOutput, process.standardError) = (handle, handle)
        try process.run()
        let limit = Date().addingTimeInterval(90)
        while process.isRunning, Date() < limit { try await Task.sleep(for: .milliseconds(100)) }
        if process.isRunning { process.terminate() }
        let said = (try? String(contentsOf: out, encoding: .utf8)) ?? "", calls = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        // Ditto does these itself, so there's no program that could write them down.
        let own = tool.commands == ["page"] ? said.split(separator: "\n").filter { $0.hasPrefix("$ page ") }.map { String($0.dropFirst(2)) } : []
        // The question shows the command right above its last line.
        let asked = said.components(separatedBy: "\ny to do it").dropLast().compactMap { part in part.range(of: "\n$ ", options: .backwards).map { String(part[$0.upperBound...]) } }
        guard let problem = example.problem(calls: own + calls.filter { call in tool.commands.contains { call.hasPrefix($0 + " ") } }, asked: asked) else { return nil }
        return problem + ", waiting for \(example.expect.map { "“\($0)”" }.joined(separator: " and "))\n" + said.trimmingCharacters(in: .whitespacesAndNewlines).suffix(1500)
    }

    /// A picture and a PDF have to be real ones, because macOS's own programs look into them first.
    private static func madeUp(_ name: String) throws -> Data {
        let kind = (name as NSString).pathExtension.lowercased(), text = "This is \(name), made up for a test."
        let box = NSRect(x: 0, y: 0, width: 600, height: 400)
        func draw() {
            NSColor.white.setFill()
            box.fill()
            (text as NSString).draw(at: NSPoint(x: 40, y: 200), withAttributes: [.font: NSFont.systemFont(ofSize: 20)])
        }
        if kind == "pdf" {
            let data = NSMutableData()
            var page = box
            guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return Data() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            for _ in 0..<3 { context.beginPDFPage(nil); draw(); context.endPDFPage() }
            context.closePDF()
            return data as Data
        }
        let kinds: [String: NSBitmapImageRep.FileType] = ["png": .png, "jpg": .jpeg, "jpeg": .jpeg, "gif": .gif, "tiff": .tiff]
        guard let type = kinds[kind], let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return Data((text + "\n").utf8) }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        draw()
        return picture.representation(using: type, properties: [:]) ?? Data()
    }

    // MARK: Suggest

    func suggestTool(_ name: String) async throws {
        let suggestion: Suggestion
        if let place = try? folder(name) {
            guard !place.path.hasPrefix(Catalog.folder.standardizedFileURL.path) else { throw Wrong("\(name) is on the list already") }
            suggestion = Suggestion(try Catalog.check(place), in: place)
        } else {
            suggestion = Suggestion(try await Package.find(name, shell: Shell(path: path, timeout: 40)))
            print("There's no entry for it, so this only gives people the idea. You can write one: ditto-cli tools new \(name)\n")
        }
        print("This goes on GitHub's form, and nothing else:\n\n\(suggestion.name)\n\(suggestion.website)\n\(suggestion.say.map { "“\($0)”" }.joined(separator: "\n"))\n\n\(suggestion.entry ?? "")\n")
        print("Opening the form sends it to GitHub. It's only public once you press the button there.\ny to open it: ", terminator: "")
        guard readLine() == "y" else { print("Left alone."); return }
        if suggestion.isTooLong, let entry = suggestion.entry {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry, forType: .string)
            print("The entry is too long for a link, so it's on your clipboard: paste it under “The entry”.")
        }
        NSWorkspace.shared.open(suggestion.form)
    }
}
