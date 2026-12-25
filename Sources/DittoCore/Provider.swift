import Foundation

/// The command-line AI apps Ditto can think with. Each runs on the user's own account, with its
/// cheapest model at its lowest effort. In the order Ditto prefers them.
public enum Provider: String, CaseIterable, Sendable {
    case claude, codex, agy

    /// What Ditto suggests by itself. Google's terms don't clearly allow what Ditto does with
    /// Antigravity, so that one is only used by people who pick it themselves.
    public static let offered: [Provider] = [.claude, .codex]

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .agy: "Antigravity"
        }
    }

    /// Who gets what is sent, as people know them.
    public var reader: String { self == .codex ? "ChatGPT" : self == .agy ? "Gemini" : name }

    /// The app to install.
    public var product: String { self == .claude ? "Claude Code" : name }

    /// The cheapest model each one offers (checked on 2026-12-22): the default, at the lowest effort.
    public var cheapest: String {
        switch self {
        case .claude: "haiku"
        case .codex: "gpt-6-luna"
        case .agy: "gemini-helium"
        }
    }
    public static let lowest = "low"
    /// All there are, in order. Each model takes some of them.
    public static let efforts = ["none", "low", "medium", "high", "xhigh", "max", "ultra"]

    public struct Model: Sendable, Equatable {
        public var id: String
        public var name: String
        public var efforts: [String]
        public init(id: String, name: String, efforts: [String]) { self.id = id; self.name = name; self.efforts = efforts }
    }

    /// What there is to choose from before the CLI has been asked. Claude's names always mean the newest of each.
    public var knownModels: [Model] {
        let all = [Self.lowest, "medium", "high", "xhigh", "max"]
        return switch self {
        case .claude: [Model(id: "haiku", name: "Haiku", efforts: all), Model(id: "sonnet", name: "Sonnet", efforts: all), Model(id: "opus", name: "Opus", efforts: all)]
        case .codex: [Model(id: "gpt-6-luna", name: "GPT-6-Luna", efforts: all)]
        case .agy: [Model(id: "gemini-helium", name: "Gemini Helium", efforts: Array(all.dropLast()))]
        }
    }

    /// Asked from the CLI itself, so new models show up by themselves. Takes a second or two.
    public func models(path: String) async -> [Model] {
        var found: [Model] = []
        switch self {
        case .claude: break  // it can't list them
        case .codex:
            guard let session = try? ModelSession(listing: path) else { break }
            defer { session.close() }
            let late = Task { try await Task.sleep(for: .seconds(15)); session.close() }
            defer { late.cancel() }
            found = CodexModels.read((try? await session.ask("")) ?? "")
        case .agy:
            guard binary(in: path) != nil, let out = try? await Shell(path: path, timeout: 15).run("agy models"), out.ok else { break }
            found = Self.agyModels(out.text)
        }
        return found.isEmpty ? knownModels : found
    }

    /// agy lists each model once per effort: "gemini-helium-low⇥Gemini Helium (Low)".
    static func agyModels(_ text: String) -> [Model] {
        var found: [Model] = []
        for line in text.components(separatedBy: .newlines) {
            guard let m = line.wholeMatch(of: /(\S+)-(none|low|medium|high|xhigh|max)\s+(.+?)\s*(\([^)]*\))?/) else { continue }
            let id = String(m.1)
            if let i = found.firstIndex(where: { $0.id == id }) { found[i].efforts.append(String(m.2)) } else {
                found.append(Model(id: id, name: String(m.3), efforts: [String(m.2)]))
            }
        }
        for i in found.indices { let has = found[i].efforts; found[i].efforts = efforts.filter(has.contains) }
        return found
    }

    public var website: URL {
        switch self {
        case .claude: URL(string: "https://claude.com/claude-code")!
        case .codex: URL(string: "https://developers.openai.com/codex/cli")!
        case .agy: URL(string: "https://antigravity.google/docs/install")!
        }
    }

    // MARK: The user's account

    public enum Account: Sendable { case missing, signedOut, ready }

    public func binary(in path: String) -> String? { Shell.find(rawValue, in: path) }

    /// Whether the CLI is there and signed in. Only a clear "no" counts as signed out.
    public func account(path: String) async -> Account {
        guard binary(in: path) != nil else { return .missing }
        let check = switch self {
        case .claude: "claude auth status --json"
        case .codex: "codex login status"
        case .agy: "agy login --status"
        }
        guard let out = try? await Shell(path: path, timeout: 15).run(check) else { return .ready }
        return account(from: out)
    }

    func account(from status: Shell.Output) -> Account {
        let signedOut = switch self {
        case .claude: status.text.contains(/"loggedIn"\s*:\s*false/)
        case .codex: status.text.localizedCaseInsensitiveContains("not logged in")
        // An older agy that doesn't know the question answers with its usage text.
        case .agy: status.code == 1 && !status.timedOut && !status.text.localizedCaseInsensitiveContains("usage")
        }
        return signedOut ? .signedOut : .ready
    }

    /// The first one that's installed and signed in.
    public static func firstReady(path: String) async -> Provider? {
        for provider in offered where await provider.account(path: path) == .ready { return provider }
        return nil
    }

    /// The CLI's own installer (checked on 2026-12-22), then signing in, where the user can follow it.
    public func installScript() -> URL? {
        let installer = switch self {
        case .claude: "curl -fsSL https://claude.ai/install.sh | bash && ~/.local/bin/claude auth login"
        case .codex: "curl -fsSL https://chatgpt.com/codex/install.sh | sh && ~/.local/bin/codex login"
        case .agy: "open \(website.absoluteString)"
        }
        return Shell.terminalScript(installer, named: "Install \(product)")
    }

    /// A small script for Terminal, so signing in happens in the CLI itself and not in Ditto.
    public func signInScript() -> URL? {
        let command = switch self {
        case .claude: "claude auth login"
        case .codex: "codex login"
        case .agy: "agy login"
        }
        return Shell.terminalScript(command, named: "Sign in to \(name)")
    }
}
