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

    /// "I can't read files here": it hasn't tried, and it can.
    var givesUp: Bool {
        guard case .say(let words) = self else { if case .cant(let why) = self { return Self.noHands(why) }; return false }
        return Self.noHands(words)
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

    private static func noHands(_ words: String) -> Bool {
        words.replacing("’", with: "'").firstMatch(of: /(?i)\b(can't|cannot|can not|unable to|don't have (access|a way))\b.*\b(run|read|open|access|reach|execute|see|view|inspect|look|commands?|files?|directly|determine|check(ing)?)\b|(?i)\b(commands?|command execution|shell|terminal|file access)\b[^.]* (unavailable|not available|isn't available|disabled)\b|(?i)\bno puedo (ejecutar|leer|abrir|acceder|comprobar)\b/) != nil
    }

    /// "Made trip.gif | in Downloads" → what, and the detail shown dimmed after it.
    public static func parts(_ words: String) -> (main: String, detail: String?) {
        guard let bar = words.range(of: " | ") else { return (words, nil) }
        let detail = words[bar.upperBound...].trimmingCharacters(in: .whitespaces)
        return (words[..<bar.lowerBound].trimmingCharacters(in: .whitespaces), detail.isEmpty ? nil : detail)
    }

    /// In a conversation, the model ends the header with this when the request makes sense on its own.
    /// Only those are remembered as recipes: "do it again" is no use to the next one.
    static let mark = "(new)"

    static func isNew(_ text: String) -> Bool {
        text.components(separatedBy: .newlines).contains { raw in
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " *`"))
            return ["RUN:", "LOOK:", "LAST:", "ASK:", "SAY:", "CANT:", "GET:"].contains(where: line.hasPrefix) && line.lowercased().hasSuffix(mark)
        } || (text.contains("SAY:") && text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(mark))
    }

    private static func unmarked(_ words: String) -> String {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.lowercased().hasSuffix(mark) ? words.dropLast(mark.count).trimmingCharacters(in: .whitespaces) : words
    }

    public static func parse(_ text: String) -> Reply? {
        let lines = text.components(separatedBy: .newlines)
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " *`"))
            if line == "APART" { return .apart }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let verb = line[..<colon]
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
