import Foundation

/// Requests that worked and the command that finished them, so the next similar one is a single
/// step. A plain text file the user can read and edit: `~/.ditto/worked.jsonl`.
public struct Recipes: Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var request: String
        public var command: String
        public init(request: String, command: String) { self.request = request; self.command = command }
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
        guard kept.count < entries.count else { return }
        let lines = kept.compactMap { try? Self.encoder.encode($0) }.map { $0 + Data("\n".utf8) }
        try? Data(lines.joined()).write(to: file, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return e
    }

    public func add(_ entry: Entry) {
        guard entry.command.count < 1500, !all().contains(entry), let line = try? Self.encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line + Data("\n".utf8))
        } else {
            try? (line + Data("\n".utf8)).write(to: file)
        }
    }
}
