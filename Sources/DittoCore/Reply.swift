import Foundation

/// What the model answers each turn: a header line, then (for the first three) the command.
/// Plain lines instead of JSON, so shell quoting never has to be escaped twice.
public enum Reply: Equatable, Sendable {
    /// Run it and show the model the output.
    case run(status: String, command: String)
    /// Run it, and show the model the pictures and documents whose paths it printed.
    case look(status: String, command: String)
    /// Run it; if it works, the task is over and `say` is shown ("{output}" is filled in).
    case last(say: String, command: String)
    /// Like `last`, but the user must agree first.
    case ask(question: String, command: String)
    /// The task is over; nothing to run.
    case say(String)
    /// It can't be done, and why.
    case cant(String)
    /// Install a tool from the trusted list, then carry on.
    case get(String)
    /// What the user said while a question waited is a request of its own.
    case apart
    /// What the user said is about something that's being worked on, by its number in the list. It goes there, or ends it.
    case to(Int, isEnd: Bool)

    /// "I can't read files here": it hasn't tried, and it can.
    var givesUp: Bool {
        guard case .say(let words) = self else { if case .cant(let why) = self { return Self.noHands(why) }; return false }
        return Self.noHands(words)
    }

    /// "Score is 3,000; it hasn't passed 4,000 yet."
    var isNotThere: Bool {
        guard case .say(let words) = self else { return false }
        return words.replacing("’", with: "'").firstMatch(of: /(?i)\b(not yet|(hasn't|haven't|didn't|isn't|not) [^.]*\b(yet|reached?|passed?|there)|still (need|short|below|under)|(below|short of|under) (your|the) (goal|target)|todav[ií]a no|a[uú]n no|pas encore|noch nicht|non ancora|ainda n[aã]o)\b/) != nil
    }

    /// "The page tool isn't available here": the same about the page that's open.
    var givesUpOnPage: Bool {
        let words: String
        switch self { case .say(let said): words = said; case .cant(let why): words = why; default: return false }
        return words.replacing("’", with: "'").firstMatch(of: /(?i)\b(page|chrome|safari|browser|tab)\b[^.]*\b(unavailable|not available|isn't available|aren't available|couldn't (access|reach|read))\b|(?i)\b(can't|cannot|couldn't|unable to) (run|read|use|access|open|reach|see) (the |this |that |your )?(open |current )?(web ?)?(page|chrome|safari|browser|tab)\b|(?i)\bneed the page('s)? (text|content)/) != nil
    }

    /// "Which address is home? I'll open Uber there." waits for an answer too. "Where Is My Mind? by Pixies" doesn't.
    static func isQuestion(_ words: String) -> Bool {
        words.hasSuffix("?") || words.prefixMatch(of: /[^.!?\n"“]+\?\s+\p{Lu}/) != nil
    }

    var isOnlyWords: Bool {
        switch self { case .say, .cant: true; default: false }
    }

    /// "I can describe it once I see it": it hasn't looked, and it can.
    var isBlind: Bool {
        let words = switch self { case .say(let s), .cant(let s): s; default: "" }
        return words.replacing("’", with: "'").firstMatch(of: /(?i)\b(can't|cannot|unable to|once|need to|have to|please|without|don't)\b.*\b(see|seeing|view|inspect|show|share|attach|upload|image|picture|photo|screenshot)\b/) != nil
    }

    /// "I'll inspect the window." That's what it's going to do, and then it would be over.
    var isOnlyAPlan: Bool {
        guard case .say(let words) = self else { return false }
        return words.replacing("’", with: "'").firstMatch(of: /(?i)^(ok(ay)?[,.!]? )?(i'll|i will|i'm going to|let me|voy a|déjame) (now |first |quickly )?(inspect|check|look|read|open|see|find|get|search|run|use|do|take|start|try|revisar|mirar|ver|leer|buscar|abrir)\b/) != nil && !Self.isQuestion(words)
    }

    /// It asks for, or gives up on, something it could see for itself.
    var wantsToSee: Bool {
        switch self {
        case .say(let words): Self.isQuestion(words) || isBlind || Self.noHands(words)
        case .cant(let why): why.firstMatch(of: /(?i)\b(windows?|screen|see|view(ing)?|visible|look|images?|pictures?|read|contents?|which|what|unclear|identify)\b/) != nil
        default: false
        }
    }

    private static func noHands(_ words: String) -> Bool {
        words.replacing("’", with: "'").firstMatch(of: /(?i)\b(can't|cannot|can not|unable to|don't have (access|a way))\b.*\b(run|read|open|access|reach|execute|see|view|inspect|look|commands?|files?|directly|determine|check(ing)?)\b|(?i)\b(commands?|command execution|shell|terminal|file access)\b[^.]* (unavailable|not available|isn't available|disabled)\b|(?i)\bno puedo (ejecutar|leer|abrir|acceder|comprobar)\b/) != nil
    }

    /// "Made trip.gif | in Downloads" → what, and the detail shown dimmed after it.
    public static func parts(_ words: String) -> (main: String, detail: String?) {
        guard let bar = words.range(of: " | ") else { return (words, nil) }
        let detail = words[bar.upperBound...].trimmingCharacters(in: .whitespaces)
        return (words[..<bar.lowerBound].trimmingCharacters(in: .whitespaces), detail.isEmpty ? nil : detail)
    }

    /// What the model says about the request itself, at the end of its header. Ditto doesn't guess these from the user's words, because
    /// there's always another way to say it, and another language.
    enum Mark: String, CaseIterable {
        /// In a conversation: it makes sense on its own. Only those are remembered as recipes: "do it again" is no use to the next one.
        case new = "(new)"
        /// It goes on until something is reached, like a game.
        case long = "(long)"
        /// They asked for more than one thing: models forget the rest once there's a yes, or say that all of it is done.
        case parts = "(parts)"
        /// What Ditto did last was wrong, so it's nothing to start from next time.
        case fix = "(fix)"
    }

    static func marks(_ text: String) -> Set<Mark> {
        var found = Set<Mark>()
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " *`"))
            if ["RUN:", "LOOK:", "LAST:", "ASK:", "SAY:", "CANT:", "GET:"].contains(where: line.hasPrefix) { found.formUnion(split(line).marks) }
        }
        return text.contains("SAY:") ? found.union(split(text).marks) : found
    }

    private static func split(_ words: String) -> (words: String, marks: Set<Mark>) {
        var words = words.trimmingCharacters(in: .whitespacesAndNewlines), found = Set<Mark>()
        while let mark = Mark.allCases.first(where: { words.lowercased().hasSuffix($0.rawValue) }) {
            found.insert(mark)
            words = words.dropLast(mark.rawValue.count).trimmingCharacters(in: .whitespaces)
        }
        return (words, found)
    }

    private static func unmarked(_ words: String) -> String { split(words).words }

    public static func parse(_ text: String) -> Reply? {
        let lines = text.components(separatedBy: .newlines)
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " *`"))
            if line == "APART" { return .apart }
            if let m = line.wholeMatch(of: /(TO|STOP) (\d{1,2})\.?/), let n = Int(m.2) { return .to(n, isEnd: m.1 == "STOP") }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let verb = line[..<colon]
            if let m = verb.wholeMatch(of: /(TO|STOP) (\d{1,2})/), let n = Int(m.2) { return .to(n, isEnd: m.1 == "STOP") }
            let rest = unmarked(String(line[line.index(after: colon)...]))
            switch verb {
            case "SAY":
                let words = unmarked(([rest] + lines[(i + 1)...]).joined(separator: "\n"))
                return ["APART", "APART:"].contains(words) ? .apart : .say(words)
            case "CANT": return .cant(rest)
            case "APART": return .apart
            case "GET": return rest.split(whereSeparator: { $0 == " " || $0 == "|" }).first.map { .get(String($0)) }
            case "RUN", "LOOK", "LAST", "ASK":
                let command = body(lines[(i + 1)...])
                guard !command.isEmpty else { return nil }
                switch verb {
                case "RUN": return .run(status: rest, command: command)
                case "LOOK": return .look(status: rest, command: command)
                case "LAST": return .last(say: rest, command: command)
                default: return .ask(question: rest, command: command)
                }
            default: continue
            }
        }
        return nil
    }

    /// The command: everything after the header, without a code fence if the model added one.
    private static func body(_ lines: ArraySlice<String>) -> String {
        var kept = Array(lines)
        if let open = kept.firstIndex(where: { $0.hasPrefix("```") }) {
            let after = kept[(open + 1)...]
            let close = after.firstIndex(where: { $0.hasPrefix("```") }) ?? after.endIndex
            kept = Array(after[..<close])
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
