import Foundation

/// What the user has set up and allowed: `~/.ditto/setup.json`.
public struct SetupStore: Sendable {
    private struct Saved: Codable {
        /// Trusted tools that are set up, with the choice made ("" when there was none).
        var ready: [String: String] = [:]
        /// Tools that aren't on the list, which the user said yes to.
        var allowed: [String] = []
        /// Trusted tools where Ditto guessed how the user works and they said "Not now". Next time it asks.
        var unsure: [String]?
        /// Apps whose windows Ditto may look at whenever the user asks about what's in front: their names, by bundle identifier.
        var looks: [String: String]?
    }

    public var file: URL
    public init(file: URL = Toolbox.home.appending(path: "setup.json")) { self.file = file }

    private func load() -> Saved {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    private func save(_ change: (inout Saved) -> Void) {
        var saved = load()
        change(&saved)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? encoder.encode(saved).write(to: file, options: .atomic)
    }

    public func isReady(_ tool: Trusted) -> Bool { load().ready[tool.id] != nil }
    public func choice(for tool: Trusted) -> Trusted.Choice? {
        let id = load().ready[tool.id]
        return tool.setup?.choices?.first { $0.id == id }
    }
    public func isAllowed(_ command: String) -> Bool { load().allowed.contains(command) }
    public var allowed: [String] { load().allowed }

    public func setReady(_ tool: Trusted, choice: String?) { save { $0.ready[tool.id] = choice ?? ""; $0.unsure?.removeAll { $0 == tool.id } } }
    func isUnsure(_ tool: Trusted) -> Bool { load().unsure?.contains(tool.id) == true }
    func setUnsure(_ tool: Trusted) { save { $0.unsure = ($0.unsure ?? []).filter { $0 != tool.id } + [tool.id] } }
    public func allow(_ command: String) { save { if !$0.allowed.contains(command) { $0.allowed.append(command) } } }
    func mayLook(at window: Window) -> Bool { load().looks?[window.bundle] != nil }
    func allowLook(at window: Window) { save { $0.looks = ($0.looks ?? [:]).merging([window.bundle: window.app]) { $1 } } }
    /// Their names, by bundle identifier.
    public var looks: [String: String] { load().looks ?? [:] }
    public func forgetLook(at bundle: String) { save { $0.looks?[bundle] = nil } }
    /// Ditto asks again the next time.
    public func forget(_ name: String) { save { $0.ready[name] = nil; $0.allowed.removeAll { $0 == name } } }
}

/// Setting up a trusted tool, one card at a time. The app draws the cards, `ditto-cli` prints them.
public struct Onboarding: Sendable {
    public enum Card: Sendable, Equatable {
        case choice(title: String, line: String, options: [Option])
        /// `note`: what the user should know before they do it.
        case step(title: String, line: String, button: String, at: Int, of: Int, note: String? = nil)
        /// May it look at this app's window? `to`: who gets the picture.
        case look(app: String, to: String)

        /// What can be chosen on it.
        public var options: [Option] {
            switch self {
            case .choice(_, _, let options): options
            case .look: [Option(id: "once", name: "Just Once"), Option(id: Self.always, name: "Whenever I Ask")]
            case .step: []
            }
        }

        static let always = "always"
        /// macOS keeps a list of its own.
        public static let screenAccess = Card.step(title: "One last thing for macOS", line: "In System Settings, turn on Ditto under\nScreen & System Audio Recording.", button: "Open Settings", at: 0, of: 1,
                                            note: "macOS calls it recording. Ditto takes one picture of one window, and only when you say so.")
    }

    public struct Option: Sendable, Equatable {
        public var id: String
        public var name: String
        public init(id: String, name: String) { self.id = id; self.name = name }
    }

    public enum Press: Sendable, Equatable {
        case chose(String)
        case button
        /// It became true without a press.
        case met
        case notNow
    }

    /// Shows a card until something is pressed or `met` says yes.
    public typealias Show = @Sendable (_ card: Card, _ met: @escaping @Sendable () async -> Bool) async -> Press

    public enum Result: Sendable, Equatable {
        /// Whether the user had to do anything for it.
        case ready(asked: Bool)
        case notNow
    }

    public var store: SetupStore
    public var shell: Shell
    public init(store: SetupStore = SetupStore(), shell: Shell) { (self.store, self.shell) = (store, shell) }

    /// `to`: a choice that's already made ("use the desktop app"). `again`: ask even if one was made before.
    public func run(_ tool: Trusted, to wanted: String? = nil, again: Bool = false, show: Show) async -> Result {
        guard let setup = tool.setup else {
            store.setReady(tool, choice: nil)
            return .ready(asked: false)
        }
        var asked = false, guessed = false
        var choice: Trusted.Choice?
        if let choices = setup.choices {
            choice = choices.first { $0.id == wanted } ?? (again ? nil : store.choice(for: tool))
            if choice == nil, !again { choice = await only(choices) { await holds($0.steps) } }
            if choice == nil, !again, !store.isUnsure(tool) {
                choice = await only(choices) { await succeeds($0.likely) }
                guessed = choice != nil
            }
            if choice == nil {
                asked = true
                let card = Card.choice(title: setup.question ?? tool.name, line: "You can change it in the menu bar.", options: choices.map { Option(id: $0.id, name: $0.name) })
                guard case .chose(let id) = await show(card, { false }), let picked = choices.first(where: { $0.id == id }) else { return .notNow }
                choice = picked
            }
        }
        let steps = choice?.steps ?? setup.steps ?? []
        let cards = steps.filter { $0.title != nil }
        for step in steps {
            if Task.isCancelled { return .notNow }
            if await passes(step) { continue }
            guard let title = step.title else {
                if let run = step.run { _ = try? await quick(60).run(run) }
                continue
            }
            asked = true
            var line = step.line ?? ""
            let trouble = Trouble()
            // Each press starts it afresh: a sign-in that was closed halfway can be opened again.
            var running: Task<Void, Never>?
            defer { running?.cancel() }
            steps: while true {
                let card = Card.step(title: title, line: line, button: step.button ?? "Continue", at: cards.firstIndex(of: step) ?? 0, of: cards.count, note: step.note)
                switch await show(card, { if await passes(step) { return true }; return trouble.why != nil }) {
                case .met:
                    guard let why = trouble.why, await !passes(step) else { break steps }
                    // Its command failed: say why on the same card.
                    trouble.why = nil
                    line = why + "\n" + (step.line ?? "")
                case .button, .chose:
                    running?.cancel()
                    await running?.value  // so it has let go of its port or file before it starts again
                    if let command = step.terminal { Shell.openInTerminal(command, named: "Set up \(tool.name)") }
                    if let command = step.run { running = Task {
                        let out = try? await quick(600).run(command)
                        if out?.ok != true, !Task.isCancelled { trouble.why = Self.why(out?.text ?? "") }
                    } }
                case .notNow:
                    if guessed { store.setUnsure(tool) }
                    return .notNow
                }
            }
        }
        store.setReady(tool, choice: choice?.id)
        return .ready(asked: asked)
    }

    /// Whether every step that needed the user still holds.
    public func works(_ tool: Trusted) async -> Bool {
        guard let setup = tool.setup else { return true }
        return await holds(store.choice(for: tool)?.steps ?? setup.steps ?? [])
    }

    private func holds(_ steps: [Trusted.Step]) async -> Bool {
        for step in steps where step.title != nil { if await !passes(step) { return false } }
        return true
    }

    /// The one choice this is true for. With none or several there's something to ask.
    private func only(_ choices: [Trusted.Choice], _ isTrue: (Trusted.Choice) async -> Bool) async -> Trusted.Choice? {
        var found: [Trusted.Choice] = []
        for choice in choices { if await isTrue(choice) { found.append(choice) } }
        return found.count == 1 ? found[0] : nil
    }

    /// The last thing a failed command said, short enough for the card.
    static func why(_ text: String) -> String {
        guard let last = text.split(separator: "\n").last(where: { !$0.allSatisfy(\.isWhitespace) })?.trimmingCharacters(in: .whitespaces) else { return "That didn’t work. Try again." }
        return last.count > 90 ? last.prefix(89) + "…" : last
    }

    private func quick(_ timeout: TimeInterval) -> Shell { var s = shell; s.timeout = timeout; return s }

    private func passes(_ step: Trusted.Step) async -> Bool { await succeeds(step.check) }

    private func succeeds(_ check: String?) async -> Bool {
        guard let check else { return false }
        return (try? await quick(12).run(check))?.ok == true
    }
}

private final class Trouble: @unchecked Sendable {
    private let lock = NSLock()
    private var text: String?
    var why: String? {
        get { lock.withLock { text } }
        set { lock.withLock { text = newValue } }
    }
}
