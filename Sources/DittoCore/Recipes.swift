import Foundation

/// Requests that worked and the command that finished them, so the next similar one is a single
/// step. A plain text file the user can read and edit: `~/.ditto/worked.jsonl`.
public struct Recipes: Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var request: String
        public var command: String
        /// What to show if it's done again without the model. nil = it isn't (see `Guard.canRepeat`).
        public var say: String?
        public init(request: String, command: String, say: String? = nil) { self.request = request; self.command = command; self.say = say }
    }

    public var file: URL
    public init(file: URL = Toolbox.home.appending(path: "worked.jsonl")) { self.file = file }

    public func all() -> [Entry] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0.utf8)) }
    }

    private static func words(_ text: String) -> Set<String> {
        let tooCommon: Set<String> = ["the", "and", "for", "with", "que", "los", "las", "please"]
        var found = Set<String>()
        for piece in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) where piece.count > 2 {
            if !tooCommon.contains(String(piece)) { found.insert(String(piece)) }
        }
        return found
    }

    /// The closest past requests, most shared words first, newest first among equals.
    public func similar(to request: String, limit: Int = 4) -> [Entry] {
        let said = Self.words(request)
        let needed = said.count <= 2 ? 1 : 2
        var ranked: [(entry: Entry, shared: Int, age: Int)] = []
        for (age, entry) in all().reversed().enumerated() {
            let shared = said.intersection(Self.words(entry.request)).count
            if shared >= needed { ranked.append((entry, shared, age)) }
        }
        ranked.sort { $0.shared != $1.shared ? $0.shared > $1.shared : $0.age < $1.age }
        var seen = Set<String>()
        var best: [Entry] = []
        for item in ranked where best.count < limit && seen.insert(item.entry.command).inserted { best.append(item.entry) }
        return best
    }

    /// Forgets what was saved for requests a tool now covers, unless it was already done with that tool.
    /// Otherwise the old way would keep being suggested.
    public func forget(about tool: Trusted) {
        let entries = all()
        let kept = entries.filter { entry in
            let about = (entry.request + " " + entry.command).lowercased()
            guard about.contains(tool.id) || about.contains(tool.name.lowercased()) else { return true }
            return Commands.uses(in: entry.command).contains { tool.commands.contains($0.program) }
        }
        if kept.count < entries.count { save(kept) }
    }

    // MARK: What the user sees of it

    /// Newest first, each request once however often it was done, and whether the model isn't needed for it any more.
    public func learned() -> [(request: String, atOnce: Bool)] {
        var order: [String] = [], same: [String: [Entry]] = [:]
        for entry in all().reversed() {
            let words = Self.shape(entry.request).words
            if same[words] == nil { order.append(words) }
            same[words, default: []].insert(entry, at: 0)
        }
        return order.compactMap { words in
            same[words]!.last.map { ($0.request, Self.proven($0.request, in: same[words]!) != nil) }
        }
    }

    /// Forgets how these were done, and returns whether there was something to forget. `wrong`: also what was done with the
    /// same commands in other words, because the next request would start from that.
    @discardableResult
    public func forget(_ requests: [String], wrong: Bool = false) -> Bool {
        let entries = all(), words = Set(requests.map { Self.shape($0).words })
        func isMeant(_ entry: Entry) -> Bool { words.contains(Self.shape(entry.request).words) }
        let commands = wrong ? Set(entries.filter(isMeant).map(\.command)) : []
        let kept = entries.filter { !isMeant($0) && !commands.contains($0.command) }
        if kept.count < entries.count { save(kept) }
        return kept.count < entries.count
    }

    public func forgetAll() { if !all().isEmpty { save([]) } }

    private func save(_ entries: [Entry]) {
        let lines = entries.compactMap { try? Self.encoder.encode($0) }.map { $0 + Data("\n".utf8) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(lines.joined()).write(to: file, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return e
    }

    /// One that can be done again is kept twice: that's its proof.
    public func add(_ entry: Entry) {
        guard entry.command.count < 1500, entry.command != "ditto-cli undo", !entry.command.hasPrefix("ditto-cli learned"), entry.say == nil ? !all().contains(where: { $0.request == entry.request && $0.command == entry.command })
            : proven(for: entry.request)?.command != entry.command, let line = try? Self.encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line + Data("\n".utf8))
        } else {
            try? (line + Data("\n".utf8)).write(to: file)
        }
    }

    // MARK: Without the model

    /// The same words led to the same command the last two times, so the model has nothing to add. One number may
    /// differ: "set the volume to 30%" also knows 50.
    public func proven(for request: String) -> Entry? { Self.proven(request, in: all()) }

    private static func proven(_ request: String, in entries: [Entry]) -> Entry? {
        let said = shape(request)
        let mine = entries.filter { shape($0.request).words == said.words }.suffix(2).map { $0.with(said.number) }
        return mine.count == 2 && mine[0].command == mine[1].command && mine.allSatisfy { $0.say != nil } ? mine[1] : nil
    }

    /// Whether these words were understood on their own before.
    func knows(_ request: String) -> Bool { all().contains { Self.shape($0.request).words == Self.shape(request).words && !Self.points(request, $0.command) } }

    /// "No, the other one" is about the request before it.
    static func corrects(_ request: String) -> Bool { Guard.matches(#"^\W*(no|not|nope|wrong|undo|that'?s (not|wrong)|i (said|meant|wanted)|eso no|así no|mal|deshaz|quise|dije)\b"#, request.replacing("’", with: "'")) }

    /// "Actually, say I'll be late": a change to what's being asked about.
    static func changes(_ answer: String) -> Bool { corrects(answer) || Guard.matches(#"^\W*(actually|okay|ok|but|and|mejor)?\W*(say|make it|write|put|change it|dile|di|pon|escribe|cámbialo)\b|\b(instead|en vez de eso)\W*$"#, answer) }

    /// It may have been wrong, so it has to prove itself again.
    public func doubt(_ request: String) {
        let entries = all(), words = Self.shape(request).words
        let doubted = entries.map { Self.shape($0.request).words == words ? Entry(request: $0.request, command: $0.command) : $0 }
        if doubted != entries { save(doubted) }
    }

    /// "Open that" is something else every time. "Pause it" isn't.
    static func points(_ request: String, _ command: String) -> Bool {
        Guard.matches(#"\b(it|this|that|these|those|here|there|again|same|eso|esto|ese|esa|este|esta|aquí|ahí|otra vez|mismo|misma|\w+[aeiáéí]r?l[oa]s?)\b"#, request)
            && (!command.hasPrefix("osascript") || command.contains("play track"))
    }

    /// Today's date, written into the command, makes it wrong tomorrow.
    static func isDated(_ command: String, for request: String, now: Date = Date()) -> Bool {
        let today = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now), said = request.split { !$0.isNumber }
        let numbers = [today.year!, today.month!, today.day!].map(String.init).filter { !said.contains($0[...]) }
        return Guard.matches(#"\b(20\d\d|0?(\#(numbers.joined(separator: "|"))))\b|\b(mon|tues|wednes|thurs|fri|satur|sun)day\b|\b(january|february|march|april|june|july|august|september|october|november|december)\b"#, command)
    }

    static let around = ".,;:!?¡¿…\"“”'’()"

    /// The words without capitals and punctuation around them (2+5 isn't 2-5), and with "#" for the number if there's only one.
    static func shape(_ request: String) -> (words: String, number: String?) {
        // Everything that was ever saved goes through here, so no regular expressions.
        var words = request.lowercased().split(whereSeparator: \.isWhitespace).map { String(String($0.drop(while: around.contains).reversed().drop(while: around.contains).reversed()).map { $0 == "’" ? "'" : $0 }) }.filter { !$0.isEmpty }
        let numbers = words.indices.filter { words[$0].first?.isNumber == true && (words[$0].hasSuffix("%") ? words[$0].dropLast() : words[$0][...]).allSatisfy(\.isNumber) }
        guard numbers.count == 1 else { return (words.joined(separator: " "), nil) }
        let number = words[numbers[0]].filter(\.isNumber)
        words[numbers[0]].replace(number, with: "#")
        return (words.joined(separator: " "), number)
    }
}

extension Recipes.Entry {
    /// The same for another number. If it's not clear what the number does in the command, only the same one will do.
    fileprivate func with(_ number: String?) -> Self {
        guard let number, let old = Recipes.shape(request).number, old != number else { return self }
        let alone = #"(?<![\w.])\#(old)(?!\w|\.\d)"#
        func swapped(_ text: String) -> String { text.replacingOccurrences(of: alone, with: number, options: .regularExpression) }
        let places = (try? NSRegularExpression(pattern: alone))?.numberOfMatches(in: command, range: NSRange(command.startIndex..., in: command))
        return .init(request: request, command: swapped(command), say: places == 1 ? say.map(swapped) : nil)
    }
}
