import Foundation

/// What was said and done in the last few minutes, so "and tomorrow?" or "no, the other one" makes
/// sense. Every request is a new session; this is what it's told about the ones before. Kept in
/// memory only, never written down.
public final class Conversation: @unchecked Sendable {
    public enum Event: Sendable {
        case ran(String), printed(String), asked(String), heard(String), added(String), answered(String), stopped, declined, failed(String)
    }

    struct Turn {
        let id = UUID()
        let request: String
        var lines: [String]
        var at: Date
        var over = false
        /// What it did to files. nil = that can't be told exactly.
        var changes: Changes? = Changes()
        /// It did something else too, like changing a setting.
        var didMore = false
        var isUndone = false
        /// The web page it read or the window it looked at, if any.
        var site: Source?
        /// How to reach it while it's being worked on.
        var line: Line?
        /// What the user said, and nothing of what came of it.
        var said: [String] = []
        var canUndo: Bool { !isUndone && changes?.isEmpty == false }
    }

    private let lock = NSLock()
    private var turns: [Turn] = []
    private let keep: Int
    private let minutes: Double

    public init(keep: Int = 5, minutes: Double = 10) { (self.keep, self.minutes) = (keep, minutes) }

    func start(_ request: String, at now: Date = Date()) -> UUID {
        let turn = Turn(request: request, lines: ["The user said: \"\(request)\""], at: now)
        lock.withLock {
            turns.append(turn)
            if turns.count > 20 { turns.removeFirst() }
        }
        return turn.id
    }

    func add(_ event: Event, to id: UUID, at now: Date = Date()) {
        let line: String
        var over = false
        switch event {
        case .ran(let c): line = "You ran: " + Shell.clip(c, 500)
        case .printed(let s): line = s.isEmpty ? "It printed nothing." : "It printed: " + Shell.clip(s, 600)
        case .asked(let q): line = "You asked: \"\(q)\""
        case .heard(let s): line = "The user answered: \"\(s)\""
        case .added(let s): line = "Then the user said: \"\(s)\""
        case .answered(let s): (line, over) = ("You told the user: \"\(s)\"", true)
        case .stopped: (line, over) = ("The user stopped it.", true)
        case .declined: (line, over) = ("The user said no, so it wasn't done.", true)
        case .failed(let why): (line, over) = ("It didn't work: \(why)", true)
        }
        lock.withLock {
            guard let i = turns.firstIndex(where: { $0.id == id }) else { return }
            turns[i].lines.append(line)
            switch event { case .asked, .heard, .added: turns[i].said.append(line); default: break }
            turns[i].at = now
            turns[i].over = over
            if case .ran(let command) = event, !Changes.isAll(of: command), Sight.bare(command) == nil { turns[i].didMore = true }
        }
    }

    // MARK: Talking to what's being worked on

    func open(_ line: Line, for id: UUID) { lock.withLock { if let i = turns.firstIndex(where: { $0.id == id }) { turns[i].line = line } } }

    /// What's being worked on and what was just done, oldest first, for whoever hears what the user says next. Empty when nothing's being worked
    /// on. What waits for an answer isn't in it: that gets what they say anyway, and this is what it sent away.
    func working(for said: String = "", at now: Date = Date()) -> [Work] {
        let all = lock.withLock { turns.filter { now.timeIntervalSince($0.at) < minutes * 60 || $0.line?.isOpen == true } }.compactMap { turn -> Work? in
            guard let line = turn.line, line.isOpen else { return turn.over ? Work(request: turn.request, line: nil) : nil }
            return line.isListening && !line.hasSentAway(said) ? Work(request: turn.request, line: line) : nil
        }
        return all.contains { $0.line != nil } ? all.suffix(keep + 3) : []
    }

    /// It was about another request, so it's none of its own.
    func drop(_ id: UUID) { lock.withLock { turns.removeAll { $0.id == id } } }

    // MARK: Undo

    func changed(_ changes: Changes?, by id: UUID) {
        lock.withLock {
            guard let i = turns.firstIndex(where: { $0.id == id }) else { return }
            guard var new = changes else { turns[i].changes = nil; return }
            // Two requests can work in the same folder at once. What the other did since this command started isn't this one's.
            let others = Set(turns.filter { $0.id != id && $0.at >= turns[i].at }.flatMap { ($0.changes?.moved ?? []) + ($0.changes?.made ?? []) })
            new.moved.removeAll(where: others.contains)
            new.made.removeAll(where: others.contains)
            if new.isEmpty, !new.isKept { turns[i].didMore = true }  // it must have done something
            turns[i].changes?.add(new)
        }
    }

    /// The newest request that did something, if files are `all` it changed. Otherwise the newest that changed any.
    func toUndo(all: Bool, at now: Date = Date()) -> (id: UUID, changes: Changes)? {
        let last = lock.withLock {
            turns.filter { $0.over && !$0.isUndone && now.timeIntervalSince($0.at) < minutes * 60 && ($0.canUndo || all && ($0.didMore || $0.changes == nil)) }.max { $0.at < $1.at }
        }
        guard let last, last.canUndo, let changes = last.changes, !all || !last.didMore else { return nil }
        return (last.id, changes)
    }

    /// Neither the request nor its undoing is what the next "undo that" is about.
    func undid(_ id: UUID, by own: UUID) {
        lock.withLock { for i in turns.indices where [id, own].contains(turns[i].id) { turns[i].isUndone = true } }
    }

    /// What a page says could be behind a request that read it, and so behind what's still known of it.
    func read(_ site: Source, by id: UUID) { lock.withLock { if let i = turns.firstIndex(where: { $0.id == id }) { turns[i].site = site } } }
    func lastSite(at now: Date = Date()) -> Source? {
        lock.withLock { turns.filter { now.timeIntervalSince($0.at) < minutes * 60 }.suffix(keep).last { $0.site != nil }?.site }
    }

    /// What the request just before was about.
    func source(at now: Date = Date()) -> Source? { lock.withLock { turns.last.flatMap { now.timeIntervalSince($0.at) < minutes * 60 ? $0.site : nil } } }

    /// What was asked just before.
    var last: String? { lock.withLock { turns.last?.request } }

    public func clear() { lock.withLock { turns = [] } }

    /// The recent turns as text, oldest first. nil when there's nothing recent.
    func earlier(at now: Date = Date()) -> String? {
        let recent = lock.withLock { turns.filter { now.timeIntervalSince($0.at) < minutes * 60 }.suffix(keep) }
        guard !recent.isEmpty else { return nil }
        return recent.map { turn in
            let ago = Int(now.timeIntervalSince(turn.at) / 60)
            // What was asked, and how it ended: the middle of a long job isn't worth its length.
            // While it's worked on, that's always changing, and it knows best itself.
            let lines = turn.line?.isOpen == true ? [turn.lines[0]] + turn.said : turn.lines.count > 9 ? [turn.lines[0], "…"] + turn.lines.suffix(7) : turn.lines
            return (["\(ago < 1 ? "Just now" : "\(ago) min ago"):"] + lines + (turn.over ? [] : ["(You're still working on this one.)"])
                + (turn.over && turn.canUndo ? ["(To put its files back exactly as they were, run `ditto-cli undo`, alone.)"] : [])).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

/// One of the things the user asked for, and how to reach it while it's being worked on.
struct Work: Sendable {
    var request: String
    /// nil = it's over.
    var line: Line?
}

/// Reaches a request that's still being worked on: "use shorter words", said while it plays.
final class Line: @unchecked Sendable {
    private let lock = NSLock()
    private var words: [String] = []
    private var open = true, asking = false, away: Set<String> = []
    private let onEvent: @Sendable (Runner.Event) async -> Void

    init(_ onEvent: @escaping @Sendable (Runner.Event) async -> Void) { self.onEvent = onEvent }

    var isOpen: Bool { lock.withLock { open } }
    var isListening: Bool { lock.withLock { open && !asking } }
    /// While a question is up.
    func isAsking(_ now: Bool) { lock.withLock { asking = now } }

    /// false = it's over already.
    func tell(_ said: String) async -> Bool {
        let (isOpen, isAnswer) = lock.withLock {
            if open, !asking { words.append(said) }
            return (open, asking)
        }
        if isOpen { await onEvent(.told(said, isAnswer: isAnswer)) }
        return isOpen
    }

    func stop() async -> Bool {
        guard isOpen else { return false }
        await onEvent(.stop)
        return true
    }

    /// These words weren't about it, so they don't come back.
    func sendAway(_ said: [String]) { lock.withLock { away.formUnion(said) } }
    func hasSentAway(_ said: String) -> Bool { lock.withLock { away.contains(said) } }

    /// What was said since the last time. Each only once.
    func take() -> [String] { lock.withLock { defer { words = [] }; return words } }
    /// Nothing gets through after this. What did and wasn't read yet comes back.
    func close() -> [String] { lock.withLock { defer { (words, open) = ([], false) }; return words } }
}

/// How the user answered a question.
public enum Answer: Sendable, Equatable {
    case yes, no
    /// In their own words.
    case said(String)

    private static func plain(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
    }

    /// "Undo that", and nothing more.
    static func isUndo(_ text: String) -> Bool {
        // "Oh no, wait, undo that."
        let words = plain(text).split(separator: " ").drop { ["oh", "no", "wait", "actually", "ok", "okay", "oops", "sorry", "please", "hey", "ay", "espera", "perdón", "perdon"].contains($0) }
        return ["undo", "undo that", "undo it", "undo this", "undo that please", "put it back", "put them back", "put that back", "put everything back",
         "deshacer", "deshazlo", "deshaz eso", "deshaz esto"].contains(words.joined(separator: " "))
    }

    /// Only a plain yes or no counts as one. Anything longer goes to the model.
    public init(spoken text: String) {
        switch Self.plain(text) {
        case "yes", "yeah", "yep", "yes please", "sure", "ok", "okay", "do it", "yes do it", "go ahead", "si", "si por favor", "dale", "claro", "hazlo", "si hazlo": self = .yes
        case "no", "nope", "no thanks", "don't", "don't do it", "cancel", "never mind", "no gracias", "cancela", "no lo hagas", "dejalo": self = .no
        default: self = .said(text)
        }
    }
}
