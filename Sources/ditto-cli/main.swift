import DittoCore
import Foundation

// ditto-cli "what you'd say"        do it
//   --plan                          show the first command and run nothing
//   --verbose                       show each command and what it printed
//   --with <claude|codex|agy>       which CLI thinks, for this once (default: what's chosen)
//   --model <name>, --effort <e>    one of its models, and how hard it thinks
//   --talk                          a conversation: one request per line, each knows the ones before
//   --front <app>                   as if that app were in front, for requests about "this"
//   --window <picture>              what that app's window shows, to try requests about one. Only the app looks at real windows
//   --meanwhile <seconds> <words>   say this too, that long after it has begun (more than once if needed)
//   --fresh                         don't use or save what worked before
//   --held <seconds>                as if it took that long to say: the model's CLI starts meanwhile, as it does in the app
//   --audio <file>                  take the request from a recording
//   --heard                         only write down what's said in it
//   --locale <id>                   the recording's language (default: this Mac's)
// Ditto's own settings, tools and data: see Own.swift, or `ditto-cli help`.

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}
@MainActor func value(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), args.indices.contains(i + 1) else { return nil }
    defer { args.removeSubrange(i...(i + 1)) }
    return args[i + 1]
}

let plan = flag("--plan"), heard = flag("--heard"), verbose = flag("--verbose"), talk = flag("--talk"), fresh = flag("--fresh")
let path = await Shell.loginPath()
let settings = Settings()
let with = value("--with")
guard let provider = with.map(Provider.init(rawValue:)) ?? settings.provider(in: path) else { print("--with takes claude, codex or agy"); exit(2) }
let model = value("--model") ?? settings.model(for: provider), effort = value("--effort") ?? settings.effort(for: provider)
let locale = value("--locale").map(Locale.init(identifier:)) ?? settings.locale
var meanwhile: [(after: Double, words: String)] = []
while let i = args.firstIndex(of: "--meanwhile"), args.indices.contains(i + 2) {
    meanwhile.append((Double(args[i + 1]) ?? 0, args[i + 2]))
    args.removeSubrange(i...(i + 2))
}
let audio = value("--audio"), front = value("--front"), shown = value("--window"), held = value("--held").flatMap(Double.init) ?? 0

if args.first == "--help" { args = ["help"] }
if let first = args.first, Own.words.contains(first) {
    do { try await Own(path: path).run(args); exit(0) } catch { print("✗ \(error.localizedDescription)"); exit(1) }
}
guard !Own.inRequest else { print("✗ ditto-cli only changes Ditto's own settings. Use the program that does it, like zip, sips or osascript."); exit(2) }

let box = Toolbox.scan(path: path)
var runner = Runner(box: box, shell: Shell(path: path))
runner.planOnly = plan
runner.judging = { try ModelSession(provider, path: path, model: model, effort: effort, system: Judge.system) }
if let shown { runner.eyes = .file(URL(filePath: shown)) }
let window = shown == nil ? nil : front.map { Window(id: 0, app: $0, bundle: $0.lowercased()) }
if fresh {
    runner.recipes = Recipes(file: FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).jsonl"))
    runner.names = Names(file: FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).txt"))
}

/// Asked for while a question waited. The app does it right away; here it has to wait for the terminal.
@MainActor enum Later {
    static var requests: [String] = []
    static func add(_ request: String) { requests.append(request) }
}

@MainActor func handle(_ request: String) async throws -> Bool {
    let session = HeadStart(try ModelSession(provider, path: path, model: model, effort: effort, system: Prompt.system(box)))
    defer { session.close() }
    try await Task.sleep(for: .seconds(held))
    let started = Date()
    let outcome = await runner.run(request, session: session, frontApp: front, window: window, tab: runner.tab(front: front), onEvent: { event in
        switch event {
        case .status(let s): print("… \(s)")
        case .looking(let app): print("… Looking at \(app)")
        case .command(let c): if verbose || plan { print("$ \(c)") }
        case .output(let o): if verbose { print("  [\(o.code)] \(o.text.prefix(1500))") }
        case .refused(let why): if verbose { print("  ! \(why.prefix(400))") }
        case .another(let words): await Later.add(words)
        case .told(let words, _): print("… (heard: \(words))")
        case .stop: session.close()
        }
    }, ask: { question, command in
        print(question.replacingOccurrences(of: " | ", with: "\n") + (command.map { "\n$ \($0)\ny to do it, or say what you want instead: " } ?? "\n> "), terminator: "")
        guard let line = readLine(), !line.isEmpty else { return .no }
        guard command != nil else { return .said(line) }
        return line == "y" ? .yes : line == "n" ? .no : Answer(spoken: line)
    }, card: { [cards = TerminalCards()] in await cards.show($0, $1) })
    let time = String(format: "%.1fs", Date().timeIntervalSince(started))
    switch outcome {
    case .done(let s): print("✓ \(s.replacingOccurrences(of: " | ", with: " "))  (\(time))")
    case .answer(let s): print("✓ \(s)  (\(time))")
    case .cant(let s): print("✗ Can't: \(s)  (\(time))")
    case .hidden(let what): print("✗ Ditto never looks at \(what)")
    case .missing(let tool): print("✗ \(tool.name) isn't installed: \(tool.website)  (\(time))")
    case .declined, .unanswered: print("Left alone.")
    case .passedOn: print("→ Passed on")
    case .failed(let s): print("✗ \(s)  (\(time))"); return false
    }
    if !Later.requests.isEmpty {
        let next = Later.requests.removeFirst()
        print("» \(next)")
        return try await handle(next)
    }
    return true
}

do {
    if talk {
        while let line = readLine() {
            if line.isEmpty { continue }
            print("» \(line)")
            _ = try await handle(line)
        }
        if fresh, verbose { print("Would be saved: \(runner.recipes.all().map(\.request))") }
        exit(0)
    }
    var request = args.joined(separator: " ")
    if let audio {
        let whisper = Whisper()
        let place = settings.whisper(in: path)
        if let place { whisper.wake(place) }
        request = try await SpeechText.transcribe(file: URL(filePath: audio), locale: locale, whisper: place == nil ? nil : whisper, names: Names().worthHearing(in: box))
        print("heard: \(request)")
        if heard { exit(0) }
    }
    guard !request.isEmpty else { print(Own.help); exit(2) }
    let others = meanwhile.map { more in
        Task {
            try await Task.sleep(for: .seconds(more.after))
            print("» \(more.words)")
            return try await handle(more.words)
        }
    }
    let worked = try await handle(request)
    for more in others { _ = try await more.value }
    if fresh, verbose, !runner.names.all().isEmpty { print("Would learn: \(runner.names.all().joined(separator: ", "))") }
    if !worked { exit(1) }
} catch {
    print("✗ \(error.localizedDescription)")
    exit(1)
}
