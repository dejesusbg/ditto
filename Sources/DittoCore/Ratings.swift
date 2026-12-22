import Foundation

/// How the user says Ditto is doing, and with which model. Never leaves this Mac: it's one line
/// each in `~/.ditto/ratings.jsonl`, and `ditto-cli status` adds them up.
public struct Ratings: Sendable {
    public enum Rating: String, Codable, CaseIterable, Sendable { case good, fine, bad }

    public struct Entry: Codable, Sendable, Equatable {
        public var date: Date
        public var rating: Rating
        public var model: String
        public init(date: Date = Date(), rating: Rating, model: String) { (self.date, self.rating, self.model) = (date, rating, model) }
    }

    /// After a few requests, so there's something to judge, and at most once a day.
    public static func isDue(after requests: Int, last: Date?, now: Date = Date()) -> Bool {
        requests >= 5 && last.map { now.timeIntervalSince($0) > 20 * 3600 } ?? true
    }

    let file: URL
    public init(file: URL = Toolbox.home.appending(path: "ratings.jsonl")) { self.file = file }

    public func all() -> [Entry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? decoder.decode(Entry.self, from: Data($0.utf8)) }
    }

    public func add(_ entry: Entry) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let line = try? encoder.encode(entry) + Data("\n".utf8) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let handle = try? FileHandle(forWritingTo: file) else { try? line.write(to: file); return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }

    /// "haiku 9 good, 1 bad; gpt-5 2 fine", the model used last first.
    public var summary: String? {
        let all = all()
        var models: [String] = []
        for entry in all.reversed() where !models.contains(entry.model) { models.append(entry.model) }
        let parts = models.map { model in
            "\(model) " + Rating.allCases.compactMap { r in
                let n = all.count { $0.model == model && $0.rating == r }
                return n == 0 ? nil : "\(n) \(r.rawValue)"
            }.joined(separator: ", ")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
}
