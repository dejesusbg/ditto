import AppKit
import Foundation

/// The web page the user has open. Ditto can do five things there (read, find, fill, press and open), and each is its own
/// code: the model picks one, and never writes any. It works through the browser's AppleScript, so the page can stay in the
/// background, and the mouse and the keyboard stay the user's.
public struct Page: Sendable {
    public enum Browser: String, CaseIterable, Sendable {
        case chrome, safari
        public var name: String { self == .chrome ? "Google Chrome" : "Safari" }
        /// What people call it.
        var short: String { self == .chrome ? "Chrome" : "Safari" }
    }

    /// The tab that was read. The rest goes to the same one, wherever the user is by then.
    public struct Tab: Equatable, Sendable {
        var browser: Browser
        var window: String
        /// Chrome's tabs have a number of their own. Safari's only have a place.
        var tab: String
        var address: String
        /// Only known for the one in front when the user spoke.
        var title = ""
        var host: String { Page.host(of: address) }
        public static func == (a: Tab, b: Tab) -> Bool { (a.browser, a.window, a.tab, a.address) == (b.browser, b.window, b.tab, b.address) }
    }

    /// What the model can ask for.
    public enum Order: Equatable, Sendable {
        case read(from: Int), find(String), fill([Entry]), press(Int, asks: Bool = false), open(String)
        /// A button by its name, above all for one that only comes after the press before it.
        case next(String)
        /// Before a look: it's somebody else's turn, or something takes a moment.
        case wait(Double)
        /// A button of the page they see now, by its name, or a word on the page's own letters.
        case spell(String)
    }

    public struct Entry: Equatable, Sendable {
        var n: Int
        var value: String
    }

    public enum Trouble: Error, Equatable {
        /// The browser doesn't take JavaScript from other apps yet.
        case off(Browser)
        /// Another reason, for the model.
        case no(String)
        /// What macOS said, for `Blocked`.
        case blocked(String)
        /// No answer: the page is busy, or waits for the user with a message of its own.
        case stuck(String)
    }

    var shell: Shell
    public init(shell: Shell) { self.shell = shell }

    // MARK: What was asked

    /// `page fill 3 "Ana"`, alone, or with one more after filling in. Anything else changes the page, and has to be looked at first.
    /// nil = it's another command.
    public static func orders(_ command: String) -> Result<[Order], Trouble>? {
        var found = Commands.read(command)
        func isPage(_ use: Commands.Use) -> Bool { use.program == "page" || use.program == "ditto-cli" && use.arguments.first == "page" }
        guard found.uses.contains(where: isPage) else { return nil }
        // `sleep 3 && page read`. After a press it's left out: Ditto waits by itself until the page has answered.
        let waits = found.uses.compactMap(Self.wait)
        found.uses.removeAll { Self.wait($0) != nil }
        guard found.uses.allSatisfy({ isPage($0) && !$0.isPiped && $0.input == nil }), found.writes.isEmpty, found.reads.isEmpty, found.assigned.isEmpty else { return .failure(.no(alone)) }
        return Result {
            var all = try found.uses.flatMap { use in
                let args = Array(use.program == "page" ? use.arguments[...] : use.arguments.dropFirst())
                // `page press 4 9 2` or `page press "word" 2`: one after another.
                let row = args.first == "press" && args.count > 2 && !args.contains("--ask") && args.dropFirst().contains { Int($0) != nil } ? args.dropFirst().map { ["press", $0] } : [args]
                return try row.map { try order($0).get() }
            }
            // A press shows the page by itself.
            if all.count > 1, all.last == .read(from: 0), case .press = all[all.count - 2] { all.removeLast() }
            // Before the first number, a name is for something that's there already.
            for k in all.indices where all.count > 1 {
                if case .next(let name) = all[k] { all[k] = .spell(name) } else if case .press = all[k] { break }
            }
            var hasPressed = false, hasNamed = false
            for (k, one) in all.enumerated() {
                switch one {
                // A button that was looked for by its name comes with a page of its own, and other numbers.
                case .press where !hasNamed, .spell where !hasNamed: hasPressed = true
                case .fill where !hasPressed: break
                case .next where hasPressed || all.count == 1: hasNamed = true
                default: guard all.count == 1, k == 0 else { throw Trouble.no(alone) }
                }
            }
            if !waits.isEmpty, all.count == 1 {
                switch all[0] {
                case .read, .find: all.insert(.wait(min(waits.reduce(0, +), 10)), at: 0)
                default: break
                }
            }
            guard all.reduce(0, { if case .spell(let word) = $1 { $0 + word.count } else { $0 + 1 } }) <= 60, all.count <= 20 else { throw Trouble.no("Not run: at most twenty presses at a time.") }
            return all
        }.mapError { $0 as! Trouble }
    }

    /// `sleep 3`, in seconds.
    static func wait(_ use: Commands.Use) -> Double? {
        guard use.program == "sleep", use.arguments.count == 1, !use.isPiped, let seconds = Double(use.arguments[0].replacing(/s$/, with: "")), seconds >= 0, seconds.isFinite else { return nil }
        return seconds
    }

    private static let alone = "Not run: `page` goes alone, with nothing before or after it, except `page press` after `page fill`, or more presses in a row (a button that only comes after the first goes by its name: `page press 9 && page press \"Next\"`). You see what it prints, and go on from there."

    /// The words after `page`.
    public static func order(_ args: [String]) -> Result<Order, Trouble> {
        guard !args.contains(where: { $0.contains(Commands.unknown) }) else { return .failure(.no("Not run: write everything after `page` out in full.")) }
        let rest = Array(args.dropFirst())
        switch args.first ?? "" {
        case "read" where rest.isEmpty: return .success(.read(from: 0))
        case "read" where rest.count == 2 && rest[0] == "--from": if let from = Int(rest[1]) { return .success(.read(from: from)) }
        case "find" where !rest.isEmpty: return .success(.find(rest.joined(separator: " ")))
        case "press" where !rest.isEmpty && rest.allSatisfy({ Int($0) == nil && !$0.hasPrefix("-") }): return .success(.next(rest.joined(separator: " ")))
        case "press" where rest.count == 1 || rest.count == 2 && rest.contains("--ask"):
            if let n = rest.first(where: { $0 != "--ask" }).flatMap({ Int($0) }) { return .success(.press(n, asks: rest.count == 2)) }
        case "open" where rest.count == 1:
            // Anything but a web address could be code.
            let address = rest[0].contains("://") ? rest[0] : "https://" + rest[0]
            guard address.wholeMatch(of: /(?i)https?:\/\/[^\s\/@]+(\/\S*)?/) != nil, URL(string: address)?.host() != nil else { return .failure(.no("Not run: `page open` takes a web address, written out in full.")) }
            return .success(.open(address))
        case "fill" where !rest.isEmpty && rest.count.isMultiple(of: 2):
            // In the order they were given: choosing a country can bring its cities.
            let entries = stride(from: 0, to: rest.count, by: 2).compactMap { k in Int(rest[k]).map { Entry(n: $0, value: rest[k + 1]) } }
            if entries.count * 2 == rest.count, Set(entries.map(\.n)).count == entries.count { return .success(.fill(entries)) }
        default: break
        }
        return .failure(.no(how))
    }

    static let how = "Not run. It's one of: `page read`, `page read --from <n>`, `page find \"words\"`, `page fill <n> \"value\" <n> \"value\"`, `page press <n>`, `page press <n> <n> <n>`, `page press \"word\" <n>` for a word on the page's letters, `page press \"its name\"`, `page press <n> --ask`, `page open <address>`. The numbers are the ones in [ ] that `page read` printed."

    // MARK: The browser

    /// The browser that's meant: the one in front, or else one that's open.
    public static func browser(front: String?, open: [String]) -> Browser? {
        Browser.allCases.first { $0.name == front } ?? Browser.allCases.first { open.contains($0.name) && $0 == usual } ?? Browser.allCases.first { open.contains($0.name) }
    }

    /// The one that opens the user's links.
    private static var usual: Browser? {
        let id = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!).flatMap { Bundle(url: $0)?.bundleIdentifier }
        return id == "com.google.Chrome" ? .chrome : id == "com.apple.Safari" ? .safari : nil
    }

    /// Runs one of the script's own actions in a tab, and gives back where that was and what it said.
    func call(_ input: [String: Any], in browser: Browser, tab: Tab? = nil, patience: Int = 12) async throws -> (tab: Tab, answer: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]) else { throw Trouble.no("Not run.") }
        // Two characters that JSON allows in a string and older JavaScript doesn't.
        let json = String(decoding: data, as: UTF8.self).replacing("\u{2028}", with: "\\u2028").replacing("\u{2029}", with: "\\u2029")
        let out = try await run("(\(PageCode.source))(\(json))", in: browser, tab, patience)
        let parts = out.split(separator: "\n", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4 else { throw Trouble.no("The browser gave no answer. Try `page read` once more.") }
        let now = Tab(browser: browser, window: parts[0], tab: parts[1], address: parts[2])
        guard ["http", "https"].contains(URL(string: now.address)?.scheme?.lowercased()) else { throw Trouble.no("That tab isn't a web page Ditto can use (a file, an empty tab or one of the browser's own pages). `page open <address>` opens one.") }
        guard let answer = (try? JSONSerialization.jsonObject(with: Data(parts[3].utf8))) as? [String: Any] else { throw Trouble.no("Ditto can't use this page: it didn't answer. It may be a PDF, or still loading.") }
        return (now, answer)
    }

    /// A new tab. It may take a moment to load.
    func open(_ address: String, in browser: Browser) async throws -> Tab {
        let parts = try await tell(browser, Self.opening(browser), [address]).split(separator: "\n").map(String.init)
        guard parts.count >= 2 else { throw Trouble.no("The browser didn't open it.") }
        return Tab(browser: browser, window: parts[0], tab: parts[1], address: address)
    }

    /// Which tab is in front, and nothing about what's in it.
    func front(in browser: Browser) async -> Tab? {
        let tab = browser == .chrome ? "id of active tab" : "index of current tab"
        guard let out = try? await tell(browser, "tell application \"\(browser.name)\" to return (id of front window as text) & linefeed & (\(tab) of front window as text) & linefeed & (\(browser == .chrome ? "title of active tab" : "name of current tab") of front window)", []) else { return nil }
        let parts = out.split(separator: "\n").map(String.init)
        return parts.count >= 2 ? Tab(browser: browser, window: parts[0], tab: parts[1], address: "", title: parts.dropFirst(2).joined(separator: " ")) : nil
    }

    /// Whether the browser takes JavaScript from Ditto. For the setup card, which waits for it.
    public func isOn(_ browser: Browser) async -> Bool {
        guard let out = try? await run("String(6 * 7)", in: browser, nil, 5) else { return false }
        return out.hasSuffix("\n42")
    }

    /// The code goes in a file that only this user can read: macOS takes its time to hand over a long argument.
    private func run(_ code: String, in browser: Browser, _ tab: Tab?, _ patience: Int) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appending(path: "ditto-page-\(UUID().uuidString).js")
        FileManager.default.createFile(atPath: file.path, contents: Data(code.utf8), attributes: [.posixPermissions: 0o600])
        defer { try? FileManager.default.removeItem(at: file) }
        return try await tell(browser, Self.running(browser, patience), [tab?.window ?? "", tab?.tab ?? "", file.path])
    }

    private func tell(_ browser: Browser, _ script: String, _ arguments: [String]) async throws -> String {
        var quick = shell
        quick.timeout = 15  // More than AppleScript's own.
        let out = try await quick.run((["osascript", "-e", script] + arguments).map(Shell.quote).joined(separator: " "), limit: 600_000)
        if out.ok { return out.text }
        // By number: the words are in the user's language.
        let number = out.text.firstMatch(of: /\((-?\d+)\)\s*$/).flatMap { Int($0.1) }
        if out.timedOut || number == -1712 { throw Trouble.stuck("\(browser.short) didn't answer. The page may be showing a message that has to be closed first, or still be loading.") }
        if browser == .chrome ? number == 12 : number == 8 || number == -10004 || out.text.localizedCaseInsensitiveContains("allow javascript from apple events") { throw Trouble.off(browser) }
        if browser == .chrome, number == 13 { throw Trouble.no("Whoever manages this Mac's Chrome has closed this page to other apps. Answer CANT and say so.") }
        if Blocked(out) != nil { throw Trouble.blocked(out.text) }
        if out.text.contains("private window") { throw Trouble.no("That's a private window, and Ditto stays out of those. Answer CANT and say so.") }
        throw Trouble.no("There's no page open in \(browser.short), or that tab was closed. `page open <address>` opens one.")
    }

    /// Prints the window, the tab, the address and what the code gave back.
    private static func running(_ browser: Browser, _ patience: Int) -> String {
        browser == .chrome ? """
        on run {w, t, f}
            set code to read (POSIX file f) as «class utf8»
            with timeout of \(patience) seconds
                tell application "Google Chrome"
                    if w is "" then
                        set win to front window
                        set one to active tab of win
                    else
                        set win to window id (w as integer)
                        set one to tab id (t as integer) of win
                    end if
                    if mode of win is "incognito" then error "private window"
                    set out to execute one javascript code
                    return (id of win as text) & linefeed & (id of one as text) & linefeed & (URL of one) & linefeed & out
                end tell
            end timeout
        end run
        """ : """
        on run {w, t, f}
            set code to read (POSIX file f) as «class utf8»
            with timeout of \(patience) seconds
                tell application "Safari"
                    if w is "" then
                        set win to front window
                        set one to current tab of win
                    else
                        set win to window id (w as integer)
                        set one to tab (t as integer) of win
                    end if
                    set out to do JavaScript code in one
                    return (id of win as text) & linefeed & (index of one as text) & linefeed & (URL of one) & linefeed & out
                end tell
            end timeout
        end run
        """
    }

    private static func opening(_ browser: Browser) -> String {
        browser == .chrome ? """
        on run {a}
            tell application "Google Chrome"
                if (count of windows) is 0 then make new window
                set win to front window
                if mode of win is "incognito" then
                    set win to make new window
                    set one to active tab of win
                    set URL of one to a
                else
                    set one to make new tab at end of tabs of win with properties {URL:a}
                end if
                return (id of win as text) & linefeed & (id of one as text)
            end tell
        end run
        """ : """
        on run {a}
            tell application "Safari"
                if (count of windows) is 0 then make new document
                set win to front window
                set one to make new tab at end of tabs of win with properties {URL:a}
                set current tab of win to one
                return (id of win as text) & linefeed & (index of one as text)
            end tell
        end run
        """
    }

    // MARK: Words from a page

    /// The site, as the browser says it. Letters that look like others stay in their coded form ("xn--…"), so a copycat shows.
    static func host(of address: String) -> String {
        let host = URL(string: address)?.host(percentEncoded: true)?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// A site's name for a question. The end is what says whose it is, so a long one loses its beginning.
    static func shown(_ host: String) -> String { host.count > 40 ? "…" + host.suffix(39) : host }

    /// Something the page says, for a question: one short line, which can't pass for Ditto's own words.
    static func said(_ text: String, _ most: Int = 40) -> String {
        let plain = String(text.unicodeScalars.map { s in
            CharacterSet.whitespacesAndNewlines.contains(s) ? " " : s.properties.generalCategory == .control || s.properties.generalCategory == .format ? "" : s == "|" ? "/" : "“”\"".unicodeScalars.contains(s) ? "'" : String(s)
        }.joined()).split(separator: " ").joined(separator: " ")
        return "“" + (plain.count > most ? plain.prefix(most - 1) + "…" : plain) + "”"
    }

    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Whether the user said this themselves, in any order: "ana at example dot com" is ana@example.com. What they didn't say may
    /// have come from a file, or from the page itself.
    static func isTheirs(_ value: String, in said: String) -> Bool {
        let theirs = words(said), all = theirs.joined(), these = words(value), joined = these.joined()
        if these.isEmpty { return said.contains(value) }
        return these.allSatisfy { theirs.contains($0) || $0.count > 3 && all.contains($0) } || joined.count > 3 && all.contains(joined)
    }

    /// A quantity, a date or an hour gives nothing away by itself. A few hundred of them can spell a letter, so only the first ones count.
    static func isSmall(_ value: String) -> Bool {
        value.wholeMatch(of: /\d{1,4}|(19|20)\d{2}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])(T([01]\d|2[0-3]):[0-5]\d)?|(0?[1-9]|[12]\d|3[01])[\/.\-](0?[1-9]|[12]\d|3[01])[\/.\-](19|20)\d{2}|([01]?\d|2[0-3])[:.][0-5]\d( ?[ap]\.?m\.?)?/.ignoresCase()) != nil
    }

    /// The check digit that every card number has.
    static func isCard(_ value: String) -> Bool {
        let digits = value.compactMap(\.wholeNumberValue)
        guard (13...19).contains(digits.count), value.allSatisfy({ $0.isNumber || $0 == " " || $0 == "-" }) else { return false }
        return digits.reversed().enumerated().reduce(0) { $0 + ($1.offset.isMultiple(of: 2) ? $1.element : $1.element * 2 - ($1.element > 4 ? 9 : 0)) }.isMultiple(of: 10)
    }

    /// Whether the user gave this address: the site in one piece, and nothing after it that they didn't say.
    static func isTheirAddress(_ address: String, in said: String) -> Bool {
        let spoken = said.lowercased().replacing(#/ (dot|punto|ponto|point|punkt) /#, with: ".").replacing(#/ (slash|barra) /#, with: "/")
        let sites = spoken.split(whereSeparator: \.isWhitespace).filter { !$0.contains("@") }.map { word in
            word.trimmingCharacters(in: .punctuationCharacters).replacing(/^(https?:\/\/)?(www\.)?/, with: "").prefix { $0 != "/" && $0 != "?" && $0 != ":" }
        }
        return sites.contains { $0 == host(of: address) } && isTheirs(address.replacing(/^(?i)https?:\/\/(www\.)?/, with: ""), in: spoken + " " + said)
    }

    /// Beginning and end, and how much is in between: what matters may be at the end.
    static func both(_ text: String, _ most: Int) -> String {
        text.count <= most ? text : text.prefix(most * 3 / 5) + "… (\(text.count) letters) …" + text.suffix(most * 2 / 5)
    }
}

/// Where someone else's words came from, once the model has seen them. From then on it may be doing what they want.
public enum Source: Sendable, Equatable {
    /// A web page, by its host.
    case page(String)
    /// A window, by its app.
    case window(String)

    /// "reading shop.example", for a question.
    var what: String {
        switch self {
        case .page(let host): "reading \(Page.shown(host))"
        case .window(let app): "looking at \(Page.cut(app, 40))"
        }
    }
}

/// What one request knows about the page it's working on, and the window in front.
public final class Visit: @unchecked Sendable {
    struct Control: Sendable, Equatable {
        var kind: String
        var name: String
        var key: String
        var address: String?
        /// A link that only shows another page of the same site.
        var isPlain = false
        var isPrivate = false
        /// Switched off by the page, so it's of no use for now.
        var isOff = false
        /// What it is and where, to find it again after another press.
        var like = "", at: [Int] = []
        /// It does something as soon as it's changed, like a switch in the settings.
        var acts = false
    }

    private let lock = NSLock()
    private var _tab: Page.Tab?
    private var _controls: [Int: Control] = [:]
    private var _heard: [String]
    private var _site: Source?
    private var _small = 0
    private var _files: Set<String> = []
    /// What was read or looked at in one of the last few requests, which this one knows about.
    let before: Source?
    /// The app that was in front.
    let front: String?
    /// Its window. nil = there was none, or Ditto can't look at it.
    let window: Window?
    /// The tab they had open when they pressed the key. They may be in another one by now.
    let start: Task<Page.Tab?, Never>?
    let turn: UUID
    /// Decides whether the user has to be asked.
    let judge: Judge

    public init(_ request: String, front: String? = nil, window: Window? = nil, start: Task<Page.Tab?, Never>? = nil, turn: UUID = UUID(), before: Source? = nil, last: Source? = nil, judge: Judge = Judge()) {
        (self.judge, self.start) = (judge, start)
        (_heard, self.front, self.window, self.turn, self.before) = ([request], front, window, turn, before)
        isFollowUp = window.map { last == .window($0.app) } == true && Prompt.goesOn(request)
    }

    /// Whether this request comes to that file for the first time.
    func isNew(_ file: String) -> Bool { lock.withLock { _files.insert(file).inserted } }

    var tab: Page.Tab? { get { lock.withLock { _tab } } set { lock.withLock { _tab = newValue } } }
    var controls: [Int: Control] { get { lock.withLock { _controls } } set { lock.withLock { _controls = newValue } } }
    /// Everything the user said in this request.
    var said: String { lock.withLock { _heard.joined(separator: "\n") } }
    func heard(_ words: String) { lock.withLock { _heard.append(words) } }
    /// There's a window in front, and what the user said is about it.
    var canLook: Bool { window != nil && (isFollowUp || Prompt.pointsAtWindow(said)) }
    /// The request just before was about the same window, and this one goes on with it.
    private let isFollowUp: Bool
    /// Its window is the only way to know what they mean: there's no command for it that every app has.
    var hasToLook: Bool { canLook && site == nil && front != "Finder" && front != "Figma" && !Page.Browser.allCases.contains { $0.name == front } }
    private var _mayLook = false
    /// The user said yes to looking at the window, at least for this request.
    var mayLook: Bool { get { lock.withLock { _mayLook } } set { lock.withLock { _mayLook = newValue } } }
    /// Set once the model has seen what a page or a window says. From then on it may be doing what that wants.
    var site: Source? { lock.withLock { _site } }
    func saw(_ source: Source) { lock.withLock { _site = source } }
    /// Whether this is one of the first few small things that go on a page without having been said.
    func isAnotherSmallOne() -> Bool { lock.withLock { _small += 1; return _small <= 4 } }
    private var _goesOn = false
    /// What the user wants is only over once something is reached, like a game. The model says so (see `Reply.Mark`).
    var goesOn: Bool { get { lock.withLock { _goesOn } } set { lock.withLock { _goesOn = newValue } } }
    private var _spelled = 0
    /// How many letters the presses in a row have spelled so far. -1 = something else was pressed too.
    var spelled: Int { get { lock.withLock { _spelled } } set { lock.withLock { _spelled = newValue } } }
    private var _typed = ""
    /// What the letters pressed since the last other button say. The next one may send it.
    var typed: String { get { lock.withLock { _typed } } set { lock.withLock { _typed = String(newValue.suffix(200)) } } }
    private var _givesLetter: Bool?
    /// A word game where the first letter is already there. nil = no word was spelled yet.
    var givesLetter: Bool? { get { lock.withLock { _givesLetter } } set { lock.withLock { _givesLetter = newValue } } }
    private var _shown: Page.Look?
    /// What the page looked like when the model last saw it, or Ditto after a press.
    var shown: Page.Look? { get { lock.withLock { _shown } } set { lock.withLock { _shown = newValue } } }
    private var _names: Set<String>?
    /// What the buttons were called before the last press.
    var names: Set<String>? { get { lock.withLock { _names } } set { lock.withLock { _names = newValue } } }
    private var _isQuick = false
    /// The model presses such a button in the same step already, and needs no reminder.
    var isQuick: Bool { get { lock.withLock { _isQuick } } set { lock.withLock { _isQuick = newValue } } }
    private var _lines: Set<Substring> = []
    /// The lines of the page that was read last.
    var lines: Set<Substring> { get { lock.withLock { _lines } } set { lock.withLock { _lines = newValue } } }
    private var _passed: [String] = []
    /// What the pages between two presses in a row said, which the model hasn't seen.
    var passed: [String] { get { lock.withLock { _passed } } set { lock.withLock { _passed = newValue } } }
    private var _moves = 0
    /// How often something on a page changed because of Ditto.
    var moves: Int { lock.withLock { _moves } }
    func moved() { lock.withLock { _moves += 1 } }
}
