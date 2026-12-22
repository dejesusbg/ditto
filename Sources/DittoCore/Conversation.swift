import Foundation

/// What was said and done in the last few minutes, so "and tomorrow?" or "no, the other one" makes
/// sense. Every request is a new session; this is what it's told about the ones before. Kept in
/// memory only, never written down.
public final class Conversation: @unchecked Sendable {
    public enum Event: Sendable {
        case ran(String), printed(String), asked(String), heard(String), answered(String), stopped, declined, failed(String)
    }

    struct Turn {
        let id = UUID()
        var lines: [String]
        var at: Date
        var over = false
    }

    private let lock = NSLock()
    private var turns: [Turn] = []
    private let keep: Int
    private let minutes: Double

    public init(keep: Int = 5, minutes: Double = 10) { (self.keep, self.minutes) = (keep, minutes) }

    func start(_ request: String, at now: Date = Date()) -> UUID {
        let turn = Turn(lines: ["The user said: \"\(request)\""], at: now)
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
        case .answered(let s): (line, over) = ("You told the user: \"\(s)\"", true)
        case .stopped: (line, over) = ("The user stopped it.", true)
        case .declined: (line, over) = ("The user said no, so it wasn't done.", true)
        case .failed(let why): (line, over) = ("It didn't work: \(why)", true)
        }
        lock.withLock {
            guard let i = turns.firstIndex(where: { $0.id == id }) else { return }
            turns[i].lines.append(line)
            turns[i].at = now
            turns[i].over = over
        }
    }

    public func clear() { lock.withLock { turns = [] } }

    /// The recent turns as text, oldest first. nil when there's nothing recent.
    func earlier(at now: Date = Date()) -> String? {
        let recent = lock.withLock { turns.filter { now.timeIntervalSince($0.at) < minutes * 60 }.suffix(keep) }
        guard !recent.isEmpty else { return nil }
        return recent.map { turn in
            let ago = Int(now.timeIntervalSince(turn.at) / 60)
            // What was asked, and how it ended: the middle of a long job isn't worth its length.
            let lines = turn.lines.count > 9 ? [turn.lines[0], "…"] + turn.lines.suffix(7) : turn.lines
            return (["\(ago < 1 ? "Just now" : "\(ago) min ago"):"] + lines + (turn.over ? [] : ["(You're still working on this one.)"])).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

/// How the user answered a question.
public enum Answer: Sendable, Equatable {
    case yes, no
    /// In their own words.
    case said(String)

    /// Only a plain yes or no counts as one. Anything longer goes to the model.
    public init(spoken text: String) {
        let plain = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).joined(separator: " ").replacingOccurrences(of: "’", with: "'")
        switch plain {
        case "yes", "yeah", "yep", "yes please", "sure", "ok", "okay", "do it", "yes do it", "go ahead", "si", "si por favor", "dale", "claro", "hazlo", "si hazlo": self = .yes
        case "no", "nope", "no thanks", "don't", "don't do it", "cancel", "never mind", "no gracias", "cancela", "no lo hagas", "dejalo": self = .no
        default: self = .said(text)
        }
    }
}
