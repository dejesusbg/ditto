import Foundation

/// The text of a script for other apps, taken apart without running it, so that what a note says isn't mistaken for
/// what the script does, and nothing hides from `Guard` behind a quote.
struct Script {
    /// Without comments, and with a number in place of each text: `open location "0"`.
    var code = ""
    var texts: [String] = []
    /// What it sends a browser to. nil = that's only put together once it runs.
    var addresses: [String?] = []

    // MARK: AppleScript

    init(appleScript source: String) {
        // One by one, or an accent would hide the quote it follows.
        let s = source.unicodeScalars.map(Character.init)
        var i = 0, comments = 0
        func at(_ k: Int) -> Character? { s.indices.contains(k) ? s[k] : nil }
        while let c = at(i) {
            i += 1
            switch c {
            case "\"", "|":
                var text = ""
                while let t = at(i), t != c {
                    i += 1
                    if t == "\\", let e = at(i) { i += 1; text.append(["n": "\n", "r": "\r", "t": "\t"][e] ?? e) } else { text.append(t) }
                }
                i += 1
                if comments > 0 { break }
                // `|a name|` can have anything in it, quotes too.
                if c == "|" { code += " " + text.filter { $0.isLetter || $0.isNumber } + " " } else { code += "\"\(texts.count)\""; texts.append(text) }
            case "-" where at(i) == "-", "#" where comments == 0: while let t = at(i), t != "\n", t != "\r" { i += 1 }
            case "(" where at(i) == "*": (comments, i) = (comments + 1, i + 1)
            case "*" where comments > 0 && at(i) == ")": (comments, i) = (comments - 1, i + 1)
            case _ where comments > 0: break
            case "«":
                code.append(c)
                while let t = at(i), t != "»" { if t != "\"" { code.append(t) }; i += 1 }
            case "¬":  // the line goes on
                while let t = at(i), t == " " || t == "\t" || t == "\r" { i += 1 }
                if at(i) == "\n" { i += 1 }
                code += " "
            default: code.append(c == "\r" ? "\n" : c)
            }
        }
        // A quote or a comment that never ends: AppleScript wouldn't take it either.
        isReadable = comments == 0 && i <= s.count
        let goes = /\bset\b(?:(?!\bto\b)[^\n])*?\bp?URL\b[^\n]*?\bto\b|\bp?URL\s*:|\bopen\s+location\b|\bcopy\b(?=[^\n]*\bto\b[^\n]*\bp?URL\b)/.ignoresCase().wordBoundaryKind(.simple)
        addresses = code.matches(of: goes).flatMap { values(after: $0.range.upperBound) }
        if Guard.matches(#"\bref(erence)?\s+to\b[^\n]*\bp?URL\b"#, code) { addresses.append(nil) }
    }

    /// The texts that a value can be: written right there, or in a variable that's only ever given written-out ones.
    private func values(after start: String.Index, _ seen: Set<String> = []) -> [String?] {
        let line = String(code[start...].prefix { $0 != "\n" }).drop { $0.isWhitespace || $0 == "(" }
        if line.contains("'s") { return [nil] }
        // `"https://a.co/?q=" & x`: where it goes is in how it starts.
        let isJoined = line.contains("&")
        if let match = line.prefixMatch(of: /"(\d+)"/), let k = Int(match.1) { return [!isJoined || texts[k].contains("://") ? texts[k] : nil] }
        if isJoined { return [nil] }
        if let list = line.prefixMatch(of: /\{([\s\d",]*)\}\s*$/) { return list.1.matches(of: /"(\d+)"/).map { texts[Int($0.1)!] }.map { $0.contains("://") ? $0 : nil } }
        // The address of another tab.
        if line.prefixMatch(of: /(get\s+)?(the\s+)?URL\s+of\s/.ignoresCase()) != nil { return [] }
        guard let name = line.prefixMatch(of: /(?:(?:contents|item\s+\w+)\s+of\s+)?([a-z_]\w*)\s*(?:as\s+(?:text|string)\s*)?(?:$|[)},])/.ignoresCase()).map({ String($0.1) }), !seen.contains(name.lowercased()),
              !Guard.matches(#"\bset\s+(?!\#(name)\s+to\b)((?!\bto\b)[^\n])*\b\#(name)\b|\bcopy\b[^\n]*\bto\b[^\n]*\b\#(name)\b|(^|\n)\s*(on|to)\s[^\n]*\b\#(name)\b|\bproperty\s+\#(name)\b|\bref(erence)?\s+to\s+\#(name)\b"#, code),
              let gives = try? Regex(#"\bset\s+\#(name)\s+to\b|\brepeat\s+with\s+\#(name)\s+in\b"#).ignoresCase().wordBoundaryKind(.simple) else { return [nil] }
        let given = code.matches(of: gives)
        return given.isEmpty ? [nil] : given.flatMap { values(after: $0.range.upperBound, seen.union([name.lowercased()])) }
    }

    // MARK: JavaScript for Automation

    /// JavaScript has endless ways to spell a name. The usual ones are written plainly here, and `isReadable` is about the rest.
    init(javaScript source: String) {
        var all = source.replacing(/\\u([0-9a-fA-F]{4})|\\u\{([0-9a-fA-F]+)\}|\\x([0-9a-fA-F]{2})/) { m in
            (m.1 ?? m.2 ?? m.3).flatMap { UInt32($0, radix: 16) }.flatMap(Unicode.Scalar.init).map(String.init) ?? ""
        }
        all.replace(/\[\s*["'`](\w+)["'`]\s*\]/) { ".\($0.1)" }
        all.replace(/["'`](\w+)["'`]\s*:/) { "\($0.1):" }
        // With and without what looks like a comment, which could also be in the middle of a text.
        all += "\n" + all.replacing(/\/\*[\s\S]*?\*\//, with: " ").replacing(/(^|[^:])\/\/[^\n]*/, with: " ")
        // `for (let i = 0; …; i++)`: that `i` is a number, unless something else is put in it.
        for loop in all.matches(of: /for\s*\(\s*(?:let|var)\s+(\w+)\s*=\s*\d+\s*;[^;]*;[^){]*\)/) {
            let i = String(loop.1), rest = all.replacing(loop.0, with: "")
            if !Guard.matches(#"\b\#(i)\s*[-+*/%|&^?]*=(?!=)|\b\#(i)\b[^()\n]*\)\s*(=>|\{)|\b\#(i)\s+(of|in)\b|[\[{,]\s*\#(i)\s*[\]},][^;=\n]*\s=(?!=)"#, rest.replacing("[\(i)]", with: "")) { all.replace("[\(i)]", with: "[0]") }
        }
        all.replace(/\[[\w.()]*\.length\s*-\s*\d+\s*\]/, with: "[0]")
        texts = source.matches(of: /"((?:[^"\\]|\\.)*)"|'((?:[^'\\\n]|\\.)*)'/).map { String($0.1 ?? $0.2 ?? "") }
        let ways = #"\b(eval|Function|constructor|Reflect|Proxy|Library|globalThis|fromEntries|getOwnProperty\w*|__\w+)\b"#
        isReadable = !Guard.matches(#"[\w$)\]]\s*(\?\.)?\s*(?<!\b(return|of|in|case|typeof|else|const|let|var|new|await|yield) {0,3})\[(?!\s*\d+\s*\])|[{,]\s*\[[^\]\n]*\]\s*:|(?<![\w$])\$\s*(\.\s*[A-Za-z]|[(\[;\n])|\bObjC\b|\.\s*constructor\b|[=:?|&(]\s*\#(ways)|,\s*(eval|Function)\b|\#(ways)\s*[.(\[]|\bObject\s*\.\s*(values|entries|define\w+)\b"#, all)

        let goes = /\.\s*url\s*(?:=(?![=>])|\.\s*set\s*\(|,\s*\{\s*to\s*:|[\],}][^;=\n]*=(?![=>]))|\b(?:openLocation|open)\s*\(\s*(?:Path\s*\()?|\b(?:Tab|Document|BookmarkItem|make|assign)\s*\([^;\n]*?\burl\s*:/.wordBoundaryKind(.simple)
        func value(after start: String.Index) -> [String?] {
            let line = all[start...].prefix { $0 != "\n" && $0 != ";" }.drop { $0.isWhitespace }
            if let match = line.prefixMatch(of: /["'`]([^"'`]*)["'`]\s*(\+?)/) { return [match.2.isEmpty || match.1.contains("://") ? String(match.1) : nil] }
            if line.prefixMatch(of: /[\w.\[\]()]+\.url\(\)/) != nil { return [] }
            guard let name = line.prefixMatch(of: /(\w+)\s*(?:$|[)},])/), let gives = try? Regex(#"\bconst\s+\#(name.1)\s*="#).wordBoundaryKind(.simple), let given = all.firstMatch(of: gives) else { return [nil] }
            let written = all[given.range.upperBound...].drop { $0.isWhitespace }.prefixMatch(of: /["'`]([^"'`]*:\/\/[^"'`]*)["'`]/)
            return [written.map { String($0.1) }]
        }
        addresses = all.matches(of: goes).flatMap { value(after: $0.range.upperBound) }
        // Dictated words are left out, except those after a dot: a quote in the wrong place must not hide a `.send()`.
        code = source.replacing(/"(?:[^"\\]|\\.)*"/, with: "\"\"").replacing(/'(?:[^'\\\n]|\\.)*'/, with: "''")
            + "\n" + all.matches(of: /\.\s*([A-Za-z]\w*)/).map { "." + $0.1 }.joined(separator: " ")
        if Guard.matches(#"[{,]\s*(execute|doJavaScript)\b[^}\n]*\}\s*="#, all) { code += " .execute" }
    }

    /// False when it builds the names it uses, so nobody can tell what it does.
    var isReadable = true
}
