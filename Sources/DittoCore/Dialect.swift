import Foundation

/// How one CLI is started and spoken to: JSON, one object per line, in both directions.
protocol Dialect {
    var arguments: [String] { get }
    var environment: [String: String] { get }
    /// Sent as soon as the CLI starts.
    var opening: [[String: Any]] { get }
    /// Whether it takes a message before saying it's ready.
    var isEager: Bool { get }
    mutating func message(_ text: String, _ pictures: [Picture]) -> [String: Any]
    mutating func read(_ line: [String: Any]) -> [Heard]
}

/// What a line from the CLI means.
enum Heard {
    case ready
    case reply(String)
    case failed(String)
    /// It wants to hear this back.
    case send([String: Any])
    /// The name it saved this conversation under.
    case savedAs(String)
}

// MARK: Claude

/// No tools and no MCP servers: it only writes commands, and Ditto runs them.
struct ClaudeDialect: Dialect {
    let model: String
    let effort: String
    let system: String
    var arguments: [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", model, "--effort", effort, "--tools", "", "--strict-mcp-config",
         "--disable-slash-commands", "--setting-sources", "project", "--no-session-persistence",
         "--system-prompt", system]
    }
    /// Meant to stop it from thinking first, for speed. Haiku 5.5 doesn't listen and decides for itself. Really made to stop (with
    /// CLAUDE_CODE_EXTRA_BODY) it's faster, but gets more requests wrong.
    var environment: [String: String] { effort == Provider.lowest ? ["MAX_THINKING_TOKENS": "0"] : [:] }
    var opening: [[String: Any]] { [] }
    var isEager: Bool { true }

    func message(_ text: String, _ pictures: [Picture]) -> [String: Any] {
        let seen: [[String: Any]] = pictures.map { ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": $0.jpeg.base64EncodedString()]] }
        return ["type": "user", "message": ["role": "user", "content": seen + [["type": "text", "text": text]]] as [String: Any]]
    }

    func read(_ line: [String: Any]) -> [Heard] {
        guard line["type"] as? String == "result" else { return [] }
        let text = line["result"] as? String ?? ""
        guard line["is_error"] as? Bool == true else { return [.reply(text)] }
        return [.failed(text.isEmpty ? (line["subtype"] as? String ?? "claude failed") : text)]
    }
}

// MARK: Codex

/// `codex app-server`: a thread that's never saved. Everything that could act is off, the user's MCP
/// servers included, and a read-only sandbox that can't ask for more stands behind that.
struct CodexDialect: Dialect {
    let model: String
    let effort: String
    let system: String
    let folder: String
    private var thread = ""
    private var turns = 0
    private var words = ""
    private var problem = ""

    init(model: String, effort: String, system: String, folder: String) { (self.model, self.effort, self.system, self.folder) = (model, effort, system, folder) }

    /// Codex is used to running things itself. Without this it looks for its tools, finds none, and gives up.
    static let note = """


        How this works: you never run anything yourself, and you don't call tools or functions. You write a command \
        below RUN, LOOK, LAST or ASK as plain text; Ditto runs it on the user's Mac, with their apps, files and \
        internet, and sends you what it printed. LOOK is how you see: it sends you the picture, the PDF or the design itself. So never say \
        that you can't run commands, can't see something, or can't reach an app, a file or a website, and never ask the \
        user to show you anything: write the command. And look before you ask: if a command can find it (the newest file, \
        the last project, a contact, what's selected), RUN that instead of asking the user.
        """

    private static let off = ["shell_tool", "unified_exec", "apps", "plugins", "remote_plugin", "multi_agent", "hooks", "image_generation",
                              "browser_use", "browser_use_external", "computer_use", "in_app_browser", "goals", "skill_search", "tool_suggest",
                              "view_image", "sleep_tool", "shell_snapshot", "code_mode_host", "worktrees", "workspace_dependencies"]
    var arguments: [String] {
        // Its own notes about a sandbox would make it think Ditto's commands can't work either.
        let settings = Self.off.map { "features.\($0)=false" } + ["web_search=\"disabled\"", "project_doc_max_bytes=0"]
            + ["permissions", "environment_context", "apps", "collaboration_mode"].map { $0 == "environment_context" ? "include_\($0)=false" : "include_\($0)_instructions=false" }
        return ["app-server"] + settings.flatMap { ["-c", $0] }
    }
    var environment: [String: String] { [:] }
    nonisolated(unsafe) static let hello: [[String: Any]] = [["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "ditto", "title": "Ditto", "version": "0.1"]]]]
    var opening: [[String: Any]] { Self.hello }
    var isEager: Bool { false }

    mutating func message(_ text: String, _ pictures: [Picture]) -> [String: Any] {
        turns += 1
        (words, problem) = ("", "")
        return ["id": 100 + turns, "method": "turn/start",
                "params": ["threadId": thread, "effort": effort, "input": pictures.map { ["type": "image", "url": "data:image/jpeg;base64," + $0.jpeg.base64EncodedString()] } + [["type": "text", "text": text]]] as [String: Any]]
    }

    mutating func read(_ line: [String: Any]) -> [Heard] {
        let params = line["params"] as? [String: Any] ?? [:]
        guard let method = line["method"] as? String else { return answered(line) }
        // It's asking for something (an approval, an answer). Ditto has none of that to give.
        if let id = line["id"] { return [.send(["id": id, "error": ["code": -32601, "message": "Not available"]])] }
        switch method {
        case "item/completed":
            let item = params["item"] as? [String: Any] ?? [:]
            if item["type"] as? String == "agentMessage", let text = item["text"] as? String { words = text }
        case "error":
            problem = (params["error"] as? [String: Any])?["message"] as? String ?? problem
        case "turn/completed":
            let turn = params["turn"] as? [String: Any] ?? [:]
            if turn["status"] as? String == "completed" { return [.reply(words)] }
            let why = (turn["error"] as? [String: Any])?["message"] as? String ?? problem
            return [.failed(why.isEmpty ? "codex stopped" : why)]
        default: break
        }
        return []
    }

    /// The replies to what Ditto sent: hello, then the settings, then the thread.
    private mutating func answered(_ line: [String: Any]) -> [Heard] {
        if let error = line["error"] as? [String: Any] { return [.failed(error["message"] as? String ?? "codex failed")] }
        let result = line["result"] as? [String: Any] ?? [:]
        switch line["id"] as? Int {
        case 1:
            return [.send(["method": "initialized"]), .send(["id": 2, "method": "config/read", "params": ["includeLayers": false]])]
        case 2:
            let servers = (result["config"] as? [String: Any])?["mcp_servers"] as? [String: Any] ?? [:]
            return [.send(["id": 3, "method": "thread/start", "params": [
                "model": model, "ephemeral": true, "cwd": folder, "sandbox": "read-only", "approvalPolicy": "never", "baseInstructions": system + Self.note,
                "config": ["mcp_servers": servers.mapValues { _ in ["enabled": false] }],
            ] as [String: Any]])]
        case 3:
            thread = (result["thread"] as? [String: Any])?["id"] as? String ?? ""
            return thread.isEmpty ? [.failed("codex didn't start")] : [.ready]
        default: return []
        }
    }
}

/// Asks `codex app-server` only which models it has. The answer comes back as the text of a reply.
struct CodexModels: Dialect {
    var arguments: [String] { ["app-server"] }
    var environment: [String: String] { [:] }
    var opening: [[String: Any]] { CodexDialect.hello }
    var isEager: Bool { false }
    func message(_ text: String, _ pictures: [Picture]) -> [String: Any] { ["id": 2, "method": "model/list", "params": [String: Any]()] }

    func read(_ line: [String: Any]) -> [Heard] {
        if let error = line["error"] as? [String: Any] { return [.failed(error["message"] as? String ?? "codex failed")] }
        switch line["id"] as? Int {
        case 1: return [.send(["method": "initialized"]), .ready]
        case 2:
            let data = (try? JSONSerialization.data(withJSONObject: line["result"] ?? [:])) ?? Data()
            return [.reply(String(decoding: data, as: UTF8.self))]
        default: return []
        }
    }

    static func read(_ reply: String) -> [Provider.Model] {
        let o = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? [String: Any]
        return (o?["data"] as? [[String: Any]] ?? []).compactMap { m in
            guard let id = m["id"] as? String, m["hidden"] as? Bool != true else { return nil }
            let efforts = (m["supportedReasoningEfforts"] as? [[String: Any]] ?? []).compactMap { $0["reasoningEffort"] as? String }
            return Provider.Model(id: id, name: m["displayName"] as? String ?? id, efforts: efforts)
        }
    }
}

// MARK: Antigravity

/// `agy` with an agent of Ditto's own: its instructions replaced, its tools removed, and every action denied
/// in case one is left. It saves each conversation, so Ditto deletes them.
struct AgyDialect: Dialect {
    let model: String
    var arguments: [String] {
        let denied = ["command", "read_file", "write_file", "read_url", "execute_url", "download_url", "mcp"].map { "\"\($0)(*)\"" }.joined(separator: ",")
        return ["--input-format", "stream-json", "--output-format", "stream-json", "--agent", "ditto", "--model", model,
                "--disable-slash-commands", "--settings", "{\"permissions\":{\"deny\":[\(denied)]},\"historySize\":0}", "--print="]
    }
    var environment: [String: String] { [:] }
    var opening: [[String: Any]] { [] }
    var isEager: Bool { false }

    /// The agent, where `agy` looks for a folder's own ones.
    static func write(system: String, in folder: URL) throws {
        let file = folder.appending(path: ".agents/agents/ditto.md")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        ---
        name: ditto
        description: Writes the commands Ditto runs.
        tools: []
        excludeDefaultComponents: true
        subagent: false
        ---
        \(system)
        """.write(to: file, atomically: true, encoding: .utf8)
    }

    /// `agy` takes only words this way.
    func message(_ text: String, _ pictures: [Picture]) -> [String: Any] {
        ["event": "user", "message": ["content": text + (pictures.isEmpty ? "" : "\n\nYou can't be shown the pictures themselves. If the request needs them, answer CANT: This model can't see pictures.")]]
    }

    func read(_ line: [String: Any]) -> [Heard] {
        switch line["event"] as? String {
        case "init":
            return [(line["conversation_id"] as? String).map(Heard.savedAs), .ready].compactMap(\.self)
        case "result":
            let result = line["result"] as? [String: Any] ?? [:]
            if result["status"] as? String == "SUCCESS" { return [.reply(result["response"] as? String ?? "")] }
            let why = result["error"] as? String ?? ""
            return [.failed(why.isEmpty ? "agy failed" : why)]
        default: return []
        }
    }

    /// Deletes one saved conversation once `agy` has let go of it. `conversations clean` leaves the
    /// transcript behind in `brain`, so that goes too. Runs by itself, even if Ditto quits.
    static func forget(_ id: String, after process: Int32, path: String) {
        guard UUID(uuidString: id) != nil else { return }
        let cleaner = Process()
        cleaner.executableURL = URL(filePath: "/bin/zsh")
        cleaner.arguments = ["-f", "-c", """
            for i in {1..100}; do kill -0 $2 2>/dev/null || break; sleep 0.1; done
            agy conversations clean --yes "$1"
            rm -rf "$HOME/.gemini/antigravity-cli/brain/$1"
            """, "ditto-forget", id, String(process)]
        cleaner.environment = Shell.environment(path: path)
        cleaner.standardInput = FileHandle.nullDevice
        cleaner.standardOutput = FileHandle.nullDevice
        cleaner.standardError = FileHandle.nullDevice
        try? cleaner.run()
    }
}
