import Foundation

/// Reads a zsh command line the way the shell would, without running it: which programs it starts,
/// with what, what it feeds them and which files it writes. `Guard` decides on what this finds, so
/// anything it can't work out is marked as unknown instead of guessed.
enum Commands {
    struct Use: Equatable {
        /// The program's name, without its folder.
        var program: String
        /// As the program gets them. `unknown` stands for a part that only exists once it runs.
        var arguments: [String]
        /// The program as written, when that was a path.
        var file: String?
        /// Text handed to it in the command itself: a heredoc or `<<<`.
        var input: String?
        /// Another program's output goes into it.
        var isPiped = false
        /// `xargs` or `find` puts something into its arguments.
        var isFed = false
        /// One of its words turns into names of files, or into more words: `*` and `{a,b}`.
        var isOpen = false
    }

    /// `> file`
    struct Write: Equatable {
        var file: String
        /// `>|` writes over a file that's already there.
        var over: Bool
        /// `>>` goes on in one.
        var adds = false
    }

    struct Found: Equatable {
        var uses: [Use] = []
        var writes: [Write] = []
        /// Files read with `<`.
        var reads: [String] = []
        /// `NAME=value`, on its own or before a program.
        var assigned: [String] = []
    }

    /// Stands for `$(…)`, `$name` and anything else that's decided when it runs.
    static let unknown: Character = "\u{FFFC}"

    static func uses(in command: String) -> [Use] { read(command).uses }

    static func read(_ command: String) -> Found {
        var reader = Reader(command, depth: 0)
        reader.list()
        return reader.found
    }

    /// Words that start something else, and which of their flags take a value: the program comes after them.
    private static let before: [String: Set<String>] = [
        "if": [], "then": [], "elif": [], "else": [], "while": [], "until": [], "do": [], "!": [], "{": [], "}": [], "done": [], "fi": [], "esac": [],
        "time": [], "nohup": [], "command": [], "builtin": [], "coproc": [], "repeat": [], "arch": ["-arch", "-d", "-e"], "noglob": [], "nocorrect": [], "-": [], "exec": ["-a"], "env": ["-u", "-P", "-C"],
        "xargs": ["-I", "-J", "-L", "-n", "-P", "-R", "-S", "-s", "-E", "-d"], "nice": ["-n"], "caffeinate": ["-t", "-w"],
        "timeout": ["-s", "-k"], "gtimeout": ["-s", "-k"], "npx": ["-p", "--package"], "bunx": [], "stdbuf": ["-i", "-o", "-e"],
    ]
    /// macOS finds `OSASCRIPT` too, so these are known by any spelling.
    private static func name(_ word: String) -> String {
        let name = (word as NSString).lastPathComponent, low = name.lowercased()
        return shells.contains(low) || ["osascript", "osacompile", "defaults", "security", "sudo", "screencapture"].contains(low) ? low : name
    }
    static let shells: Set<String> = ["sh", "zsh", "bash", "dash", "ksh", "fish", "csh", "tcsh"]
    /// They download a package and run it.
    static let fetchers: Set<String> = ["npx", "bunx"]

    private struct Reader {
        let text: [Character]
        let depth: Int
        var i = 0
        var found = Found()
        /// Variables whose value is written out in the command: `f=~/a.txt; cat "$f"`.
        var values: [String: String]
        var functions: Set<String>
        /// Heredocs whose text starts on the next line.
        private var waiting: [(use: Int?, end: String, tabs: Bool, literal: Bool)] = []

        // The simple command being read.
        private var words: [String] = []
        private var word = "", inWord = false, quoted = false, isOpen = false
        private var input: String?
        private var isPiped = false
        private var heredocs: [(end: String, tabs: Bool, literal: Bool)] = []

        init(_ command: String, depth: Int, values: [String: String] = [:], functions: Set<String> = []) {
            // One by one, as the shell reads them: an accent after a quote doesn't make it another letter.
            (text, self.depth, self.values, self.functions) = (command.unicodeScalars.map(Character.init), depth, values, functions)
        }

        private func at(_ k: Int) -> Character? { text.indices.contains(k) ? text[k] : nil }

        /// What `$(…)` and its like contain is a command too.
        private mutating func nested(_ body: String) {
            guard depth < 6 else { found.uses.append(Use(program: String(unknown), arguments: [])); return }
            var inner = Reader(body, depth: depth + 1, values: values, functions: functions)
            inner.list()
            add(inner.found)
        }

        private mutating func add(_ more: Found) {
            found.uses += more.uses
            found.writes += more.writes
            found.reads += more.reads
            found.assigned += more.assigned
        }

        /// Text in which only `$`, backticks and a backslash before one of them mean something, like a heredoc's. What's inside
        /// them runs, and its result is unknown.
        @discardableResult
        private mutating func filled(_ body: String) -> String {
            var inner = Reader(body, depth: depth + 1, values: values, functions: functions)
            inner.quoted = true
            while let c = inner.at(inner.i) {
                switch c {
                case "\\":
                    guard let e = inner.at(inner.i + 1), ["$", "`", "\\", "\n"].contains(e) else { inner.word.append(c); break }
                    if e != "\n" { inner.word.append(e) }
                    inner.i += 1
                case "$": inner.word += inner.dollar()
                case "`": inner.backtick()
                default: inner.word.append(c)
                }
                inner.i += 1
            }
            add(inner.found)
            return inner.word
        }

        /// The text up to the bracket that closes the one before `open`, and where that is.
        private func inside(_ open: Int, _ left: Character = "(", _ right: Character = ")") -> (String, Int) {
            var level = 1, j = open, quote: Character?
            while j < text.count {
                let c = text[j]
                // A heredoc's text has quotes and brackets of its own: "I'll be late".
                if quote == nil, c == "<", at(j + 1) == "<", at(j + 2) != "<", let after = pastHeredoc(j) { j = after; continue }
                if let q = quote { if c == "\\", q == "\"" { j += 1 } else if c == q { quote = nil } }
                else if c == "'" || c == "\"" { quote = c }
                else if c == "\\" { j += 1 }
                else if c == left { level += 1 }
                else if c == right { level -= 1; if level == 0 { break } }
                j += 1
            }
            return (String(text[min(open, text.count)..<min(j, text.count)]), min(j, text.count))
        }

        /// Where the heredoc that's announced at `open` ends. nil if it never does.
        private func pastHeredoc(_ open: Int) -> Int? {
            var j = open + 2, end = ""
            if at(j) == "-" { j += 1 }
            while at(j) == " " { j += 1 }
            while let c = at(j), !" \t\n;|&()<>".contains(c) { if !"'\"\\".contains(c) { end.append(c) }; j += 1 }
            while let c = at(j), c != "\n" { j += 1 }
            while j < text.count {
                j += 1
                var line = ""
                while let c = at(j), c != "\n" { line.append(c); j += 1 }
                if line.drop(while: { $0 == "\t" }) == end { return j }
            }
            return nil
        }

        /// `$…` at `i`: what it stands for. Leaves `i` on its last character.
        private mutating func dollar() -> String {
            guard let next = at(i + 1) else { return "$" }
            if next == "(" {
                if at(i + 2) == "(" {  // arithmetic: a number
                    let (body, end) = inside(i + 2)
                    filled(body)
                    i = end
                    return "0"
                }
                let (body, end) = inside(i + 2)
                nested(body)
                i = end
                return String(unknown)
            }
            if next == "{" {
                let (body, end) = inside(i + 2, "{", "}")
                i = end
                if body.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil { return value(body) }
                filled(body)
                return String(unknown)
            }
            if next == "'", !quoted {  // $'…'
                i += 2
                var out = ""
                while let c = at(i), c != "'" {
                    if c == "\\", let e = at(i + 1) {
                        i += 1
                        switch e {
                        case "n": out.append("\n")
                        case "t": out.append("\t")
                        case "'", "\"", "\\": out.append(e)
                        default: out.append(unknown)
                        }
                    } else { out.append(c) }
                    i += 1
                }
                return out
            }
            var j = i + 1
            while let c = at(j), c == "_" || c.isASCII && (c.isLetter || c.isNumber && j > i + 1) { j += 1 }
            if j == i + 1 {
                guard "?#!$@*-0123456789".contains(next) else { return "$" }
                i += 1
                return String(unknown)
            }
            let name = String(text[(i + 1)..<j])
            i = j - 1
            return value(name)
        }

        private func value(_ name: String) -> String { name == "HOME" ? "~" : values[name] ?? String(unknown) }

        private mutating func backtick() {
            var j = i + 1, body = ""
            while let c = at(j), c != "`" { if c == "\\", let e = at(j + 1) { body.append(e); j += 2 } else { body.append(c); j += 1 } }
            nested(body)
            word.append(unknown)
            i = j
        }

        /// One quoted or bare piece of a word at `i`. False if this isn't part of a word.
        private mutating func piece() -> Bool {
            guard let c = at(i) else { return false }
            switch c {
            case "\\":
                if let next = at(i + 1), next != "\n" { word.append(next); inWord = true }
                i += 1
            case "'":
                inWord = true
                i += 1
                while let q = at(i), q != "'" { word.append(q); i += 1 }
            case "\"":
                (inWord, quoted) = (true, true)
                i += 1
                while let q = at(i), q != "\"" {
                    switch q {
                    case "\\":
                        guard let e = at(i + 1) else { break }
                        if e != "\n" { if !"$`\"\\".contains(e) { word.append("\\") }; word.append(e) }
                        i += 1
                    case "$": word += dollar()
                    case "`": backtick()
                    default: word.append(q)
                    }
                    i += 1
                }
                quoted = false
            case "$":
                inWord = true
                word += dollar()
            case "`":
                inWord = true
                backtick()
            case "<" where at(i + 1) == "(", ">" where at(i + 1) == "(", "=" where at(i + 1) == "(" && !inWord:
                inWord = true
                let (body, end) = inside(i + 2)
                nested(body)
                word.append(unknown)
                i = end
            case " ", "\t", "\n", ";", "|", "&", "(", ")", "<", ">": return false
            default:
                word.append(c)
                inWord = true
                if "*?[{".contains(c) { isOpen = true }
            }
            i += 1
            return true
        }

        /// The next word, for a redirect.
        private mutating func nextWord() -> String {
            let kept = (word, inWord)
            (word, inWord) = ("", false)
            while at(i) == " " || at(i) == "\t" { i += 1 }
            while piece() {}
            defer { (word, inWord) = kept }
            return word
        }

        private mutating func endWord() {
            if inWord { words.append(word) }
            (word, inWord) = ("", false)
        }

        private mutating func endCommand(intoPipe: Bool = false) {
            endWord()
            let first = found.uses.count
            if !words.isEmpty || input != nil || !heredocs.isEmpty { start(words[...], input: input, isPiped: isPiped) }
            for h in heredocs { waiting.append((found.uses.count > first ? first : nil, h.end, h.tabs, h.literal)) }
            (words, input, heredocs, isPiped, isOpen) = ([], nil, [], intoPipe, false)
        }

        /// The text of the heredocs announced on the line that just ended.
        private mutating func bodies() {
            for h in waiting {
                var lines: [String] = []
                while i < text.count {
                    var line = ""
                    while let c = at(i), c != "\n" { line.append(c); i += 1 }
                    i += 1
                    if h.tabs { line = String(line.drop { $0 == "\t" }) }
                    if line == h.end { break }
                    lines.append(line)
                }
                let text = lines.joined(separator: "\n"), body = h.literal ? text : filled(text)
                guard let use = h.use else { continue }
                found.uses[use].input = (found.uses[use].input ?? "") + body
                // `sh <<'X'`: the text is a command too.
                if shells.contains(found.uses[use].program), !body.contains(unknown) { nested(body) }
            }
            waiting = []
        }

        mutating func list() {
            while i < text.count {
                let c = text[i]
                // `[[ a && b ]]` and `(( … ))` are tests, not commands.
                if !inWord, words.isEmpty || words.allSatisfy({ before[$0]?.isEmpty == true }) {
                    if c == "[", at(i + 1) == "[" {
                        i += 2
                        var tested = ["[["]
                        while i < text.count, !(at(i) == "]" && at(i + 1) == "]") {
                            if piece() { continue }
                            if inWord { tested.append(word); (word, inWord) = ("", false) }
                            i += 1
                        }
                        i += 2
                        words += tested
                        continue
                    }
                    if c == "(", at(i + 1) == "(" {
                        let (body, end) = inside(i + 1)
                        filled(body)
                        words.append("[[")
                        i = end + 1
                        continue
                    }
                }
                // `a=(one two)`
                if c == "(", inWord, word.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*\+?=/) != nil {
                    let (body, end) = inside(i + 1)
                    if body.contains("$(") || body.contains("`") { nested(": " + body) }
                    word.append(unknown)
                    i = end + 1
                    continue
                }
                // `name() { … }`
                if c == "(", inWord, words.isEmpty, at(i + 1) == ")" {
                    functions.insert(word)
                    (word, inWord) = ("", false)
                    i += 2
                    continue
                }
                // `*.png(om[1])`: the newest one. Only the letters that sort and filter, since others run code.
                if c == "(", inWord, let close = text[i...].firstIndex(of: ")"),
                   String(text[(i + 1)..<close]).wholeMatch(of: /[.\/ND]*([oO][nLmac])?[.\/ND]*(\[\d+(,-?\d+)?\])?/) != nil {
                    i = close + 1
                    continue
                }
                if c == "#", !inWord {
                    while let n = at(i), n != "\n" { i += 1 }
                    continue
                }
                if c == "&", at(i + 1) == ">" { endWord(); i += 1; redirect(); continue }
                if piece() { continue }
                switch c {
                case "<", ">":
                    // `2>file`: the number belongs to the redirect.
                    if inWord, word.allSatisfy(\.isNumber) { (word, inWord) = ("", false) } else { endWord() }
                    redirect()
                case "\n":
                    i += 1
                    endCommand()
                    if !waiting.isEmpty { bodies() }
                case "|":
                    let both = at(i + 1) == "|"
                    i += both || at(i + 1) == "&" ? 2 : 1
                    endCommand(intoPipe: !both)
                case ";", "&", "(", ")":
                    i += 1
                    endCommand()
                default:
                    i += 1
                    endWord()
                }
            }
            endCommand()
            if !waiting.isEmpty { bodies() }
        }

        /// `<`, `>` and everything that starts with them, at `i`.
        private mutating func redirect() {
            let out = at(i) == ">"
            i += 1
            if !out, at(i) == "<" {
                i += 1
                if at(i) == "<" { i += 1; input = (input ?? "") + nextWord() + "\n"; return }
                let tabs = at(i) == "-"
                if tabs { i += 1 }
                while at(i) == " " { i += 1 }
                let from = i
                let end = nextWord()
                heredocs.append((end, tabs, text[from..<min(i, text.count)].contains { "'\"\\".contains($0) }))
                return
            }
            var over = false, adds = false
            while let c = at(i), ">|!&".contains(c) {
                if c == ">" { adds = true }
                if c == "|" || c == "!" { over = true }
                i += 1
                if c == "&", let n = at(i), n.isNumber || n == "-" { while let d = at(i), d.isNumber || d == "-" { i += 1 }; return }  // 2>&1
            }
            let file = nextWord()
            if out { found.writes.append(Write(file: file, over: over, adds: out && adds)) } else { found.reads.append(file) }
        }

        /// The program a list of words starts, past assignments and words like `xargs`.
        private mutating func start(_ all: ArraySlice<String>, input: String?, isPiped: Bool, isFed: Bool = false) {
            var rest = all, wrapped = false, isFed = isFed, alone: [(String, String)] = []
            while let first = rest.first {
                if let match = first.wholeMatch(of: /([A-Za-z_][A-Za-z0-9_]*)\+?=([\s\S]*)/) {
                    found.assigned.append(String(match.1))
                    alone.append((String(match.1), String(match.2)))
                    rest = rest.dropFirst()
                } else if let valued = before[(first as NSString).lastPathComponent] {
                    wrapped = true
                    if (first as NSString).lastPathComponent == "xargs" { isFed = true }
                    let name = (first as NSString).lastPathComponent
                    rest = rest.dropFirst()
                    if Commands.fetchers.contains(name) { found.uses.append(Use(program: name, arguments: Array(rest))) }
                    // `env -S 'rm x'` is a command in one word.
                    if name == "env", let s = rest.firstIndex(where: { $0.hasPrefix("-S") }) { nested(rest[s...].joined(separator: " ").replacingOccurrences(of: "-S", with: "", options: .anchored)); return }
                    while let flag = rest.first, flag.count > 1 && flag.hasPrefix("-") || ["timeout", "gtimeout", "repeat"].contains(name) && flag.first?.isNumber == true {
                        rest = rest.dropFirst()
                        if valued.contains(flag) { rest = rest.dropFirst() }
                    }
                } else { break }
            }
            // `=ls` is where `ls` is.
            guard let first = rest.first.map({ $0.count > 1 && $0.hasPrefix("=") ? String($0.dropFirst()) : $0 }) else {
                // `f=~/a.txt` on its own: later words may use it.
                if !wrapped { for (name, value) in alone { values[name] = value.contains(unknown) ? nil : value } }
                if wrapped, let alone = all.first, ["env", "arch"].contains(alone) { found.uses.append(Use(program: alone, arguments: [])) }
                return
            }
            let program = Commands.name(first), arguments = Array(rest.dropFirst())
            // `while IFS= read -r line`: it only counts for that one `read`.
            if program == "read", alone.last?.0 == "IFS" { found.assigned.removeLast() }
            if program == "for" || program == "select" || program == "read", let name = arguments.first(where: { !$0.hasPrefix("-") }) { values[name] = nil }
            if ["export", "local", "typeset", "declare", "readonly"].contains(program) {
                for a in arguments { if let match = a.wholeMatch(of: /([A-Za-z_][A-Za-z0-9_]*)=([\s\S]*)/) {
                    found.assigned.append(String(match.1))
                    values[String(match.1)] = match.2.contains(unknown) ? nil : String(match.2)
                } }
            }
            if functions.contains(program) { return }
            found.uses.append(Use(program: program, arguments: arguments, file: first.contains("/") ? first : nil, input: input, isPiped: isPiped, isFed: isFed, isOpen: isOpen))

            if shells.contains(program), let flag = arguments.firstIndex(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.hasSuffix("c") }),
               arguments.indices.contains(flag + 1), !arguments[flag + 1].contains(unknown) { nested(arguments[flag + 1]) }
            if shells.contains(program), let input, !input.contains(unknown) { nested(input) }
            if program == "eval", !arguments.contains(where: { $0.contains(unknown) }) { nested(arguments.joined(separator: " ")) }
            // `find … -exec tool {} \;`
            if program == "find" || program == "fd" {
                for k in arguments.indices where (program == "fd" ? ["-x", "-X", "--exec", "--exec-batch"] : ["-exec", "-execdir", "-ok", "-okdir"]).contains(arguments[k]) {
                    start(arguments[(k + 1)...].prefix { $0 != ";" && $0 != "+" }, input: nil, isPiped: false, isFed: true)
                }
            }
            // A tool started by its file: `node …/node_modules/figma-ds-cli/src/index.js connect`.
            if program == "node", let script = arguments.firstIndex(where: { !$0.hasPrefix("-") }),
               let package = arguments[script].firstMatch(of: /node_modules\/((?:@[^\/]+\/)?[^\/]+)/) {
                found.uses.append(Use(program: String(package.1), arguments: Array(arguments[(script + 1)...])))
            }
        }
    }
}
