import Foundation

/// Better ears: the user's own MLX Whisper, if it's on this Mac. Apple's transcriber is quick enough to show the
/// words while they're said, but it gets names and accents wrong, and it ignores any names it's given. So once
/// the key is let go, Whisper hears the whole recording again, with a short list of names. It runs here, with a
/// model that's already downloaded: nothing goes online, and the recording is never saved.
public final class Whisper: @unchecked Sendable {
    /// Where the user has it.
    public struct Place: Sendable, Equatable {
        public var python: String
        public var model: URL
    }

    struct Heard: Sendable, Equatable {
        var text: String
        /// How well the text can be compressed. Above 2.4, it's repeating itself.
        var repeats: Double
        /// When each word is said, if that was asked for.
        var words: [Film.Word] = []
    }

    /// `mlx_whisper` with a large-v3-turbo model. The smaller models are no better than Apple's.
    public static func find(in path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Place? {
        guard let program = Shell.find("mlx_whisper", in: path), let script = try? String(contentsOfFile: program, encoding: .utf8),
              let python = script.prefix(1000).firstMatch(of: /\/[^\n"']*\/python[0-9.]*/).map({ String($0.0) }), FileManager.default.isExecutableFile(atPath: python) else { return nil }
        func list(_ folder: URL) -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path } }
        for saved in list(home.appending(path: ".cache/huggingface/hub")) where saved.lastPathComponent.hasPrefix("models--mlx-community--whisper-large-v3-turbo") {
            for model in list(saved.appending(path: "snapshots")) {
                func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: model.appending(path: name).path) }
                if has("config.json"), has("weights.safetensors") || has("model.safetensors") || has("weights.npz") { return Place(python: python, model: model) }
            }
        }
        return nil
    }

    /// Reads a line about each recording and then the recording, and answers with a line.
    private static let script = """
        import json, os, select, sys
        answers = os.fdopen(os.dup(1), "w")
        os.dup2(2, 1)  # whatever a library prints isn't an answer
        import mlx.core as mx, mlx_whisper, numpy as np
        from mlx_whisper.transcribe import ModelHolder
        model = sys.argv[1]
        def hear(sound, language=None, prompt=None, words=False):
            return mlx_whisper.transcribe(sound, path_or_hf_repo=model, language=language, initial_prompt=prompt, condition_on_previous_text=False, temperature=(0.0, 0.4), word_timestamps=words)
        ModelHolder.get_model(model, mx.float16)
        # The first one is always slower. With time to spare, that's a second of silence.
        if not select.select([sys.stdin], [], [], 0)[0]: hear(np.zeros(16000, np.float32), "en")
        while line := sys.stdin.buffer.readline():
            ask = json.loads(line)
            sound = np.frombuffer(sys.stdin.buffer.read(ask["bytes"]), np.float32)
            try:
                heard = hear(sound, ask.get("language"), ask.get("prompt"), ask.get("words", False))
                answer = {"text": heard["text"], "repeats": max([s["compression_ratio"] for s in heard["segments"]], default=0),
                          "words": [{"text": w["word"].strip(), "start": float(w["start"]), "end": float(w["end"])} for s in heard["segments"] for w in s.get("words", [])]}
            except Exception as error: answer = {"text": "", "repeats": 0, "error": str(error)}
            answers.write(json.dumps({"id": ask["id"], **answer}) + "\\n")
            answers.flush()
            mx.clear_cache()
        """

    private let lock = NSLock()
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var waiting: [Int: CheckedContinuation<Heard?, Never>] = [:]
    private var count = 0
    private var rest: Task<Void, Never>?
    private let writing = DispatchQueue(label: "dev.ditto.whisper")
    /// It holds about 1.6 GB, so it goes when it isn't used.
    private let idle: Duration

    public init(idle: Duration = .seconds(300)) { self.idle = idle }
    deinit { stop() }

    /// Loads it, which takes about a second: called when the key goes down, so it's there when it comes up.
    public func wake(_ place: Place) {
        stayAwake()
        lock.withLock {
            guard process?.isRunning != true else { return }
            let p = Process(), into = Pipe(), out = Pipe()
            p.executableURL = URL(filePath: place.python)
            p.arguments = ["-I", "-c", Self.script, place.model.path]
            p.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "HF_HUB_OFFLINE": "1"]
            (p.standardInput, p.standardOutput, p.standardError) = (into, out, FileHandle.nullDevice)
            _ = fcntl(into.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            out.fileHandleForReading.readabilityHandler = { [weak self] h in
                let data = h.availableData
                if data.isEmpty { h.readabilityHandler = nil } else { self?.received(data) }
            }
            p.terminationHandler = { [weak self] ended in self?.ended(ended) }
            guard (try? p.run()) != nil else { return }
            (process, input, buffer) = (p, into.fileHandleForWriting, Data())
        }
    }

    /// What was said, or nil if it isn't running or takes too long. `sound` is 16 kHz.
    func hear(_ sound: [Float], language: String?, names: [String], words: Bool = false, within limit: Duration = .seconds(4)) async -> Heard? {
        stayAwake()
        let id = lock.withLock { count += 1; return count }
        let late = Task { [weak self] in
            try? await Task.sleep(for: limit)
            self?.answer(id, nil)
        }
        defer { late.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                let pipe = lock.withLock { () -> FileHandle? in
                    guard process?.isRunning == true, !Task.isCancelled else { return nil }
                    waiting[id] = c
                    return self.input
                }
                guard let pipe else { c.resume(returning: nil); return }
                let data = sound.withUnsafeBytes { Data($0) }
                var about: [String: Any] = ["id": id, "bytes": data.count]
                about["language"] = language
                about["prompt"] = Names.hint(names)
                if words { about["words"] = true }
                let line = ((try? JSONSerialization.data(withJSONObject: about)) ?? Data()) + Data("\n".utf8) + data
                // It only reads once it has loaded, so this may take a moment.
                writing.async { [weak self] in
                    do { try pipe.write(contentsOf: line) } catch { self?.answer(id, nil) }
                }
            }
        } onCancel: { answer(id, nil) }
    }

    public func stop() {
        let p = lock.withLock { () -> Process? in defer { (process, input) = (nil, nil) }; rest?.cancel(); return process }
        if p?.isRunning == true { p?.terminate() }
    }

    private func stayAwake() {
        lock.withLock {
            rest?.cancel()
            rest = Task { [weak self, idle] in
                guard (try? await Task.sleep(for: idle)) != nil else { return }
                self?.stop()
            }
        }
    }

    private func received(_ data: Data) {
        struct Line: Decodable { var id: Int; var text: String; var repeats: Double; var words: [Film.Word]? }
        let lines = lock.withLock { () -> [Line] in
            buffer.append(data)
            var lines: [Line] = []
            while let end = buffer.firstIndex(of: 0x0A) {
                if let line = try? JSONDecoder().decode(Line.self, from: buffer[buffer.startIndex..<end]) { lines.append(line) }
                buffer = Data(buffer[buffer.index(after: end)...])
            }
            return lines
        }
        for line in lines { answer(line.id, Heard(text: line.text.trimmingCharacters(in: .whitespacesAndNewlines), repeats: line.repeats, words: line.words ?? [])) }
    }

    private func answer(_ id: Int, _ heard: Heard?) { lock.withLock { waiting.removeValue(forKey: id) }?.resume(returning: heard) }

    private func ended(_ p: Process) {
        let left = lock.withLock { () -> [CheckedContinuation<Heard?, Never>] in
            guard process == nil || process === p else { return [] }
            defer { waiting = [:] }
            return Array(waiting.values)
        }
        for c in left { c.resume(returning: nil) }
    }

    /// Whisper's words, unless they can't be what was said: on noise it repeats itself or makes things up, and it can miss a soft ending
    /// ("but keep the ones from today").
    static func pick(_ apple: String, _ whisper: Heard?) -> String {
        guard let whisper, !whisper.text.isEmpty, whisper.repeats <= 2.4 else { return apple }
        func words(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }
        let (more, less) = (words(whisper.text), words(apple))
        return more > less * 2 + 6 || more * 3 < less * 2 && less - more > 2 ? apple : whisper.text
    }
}

/// Names worth hearing right that Ditto has learned: artists, people, projects. One per line in
/// `~/.ditto/names.txt`, newest last, for the user to read and edit.
public struct Names: Sendable {
    static let most = 40
    let file: URL
    public init(file: URL = Toolbox.home.appending(path: "names.txt")) { self.file = file }

    public func all() -> [String] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "Play it by Misky", done with `spotify-find … "Mitski"`: a name in what was used that sounds like a word that was
    /// said and then wasn't used. Endings don't count ("note", "Notes"), nor does the first word the user is `shown` ("Made a gif").
    static func corrected(_ said: String, in commands: [String], shown: String = "") -> [String] {
        func plain(_ s: some StringProtocol) -> String { s.lowercased().folding(options: .diacriticInsensitive, locale: nil) }
        func words(_ s: String) -> [Substring] { s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) }
        let sentences = shown.split(whereSeparator: { ".!?|:\n".contains($0) }).flatMap { words(String($0)).dropFirst() }
        let used = commands.flatMap(words) + sentences, spelled = Set(used.map(plain)), heard = Set(words(said).map(plain))
        let gone = heard.subtracting(spelled).filter { $0.count > 2 }
        var found: [String] = []
        for word in used where word.count > 3 && word.first!.isUppercase && word.dropFirst().contains(where: \.isLowercase) && !heard.contains(plain(word)) && !found.contains(String(word)) {
            let name = plain(word)
            if gone.contains(where: { $0.first == name.first && !name.hasPrefix($0) && !$0.hasPrefix(name) && distance($0, name) <= max(1, name.count / 3) }) { found.append(String(word)) }
        }
        return found
    }

    /// How many letters to add, drop or change to get from one to the other.
    static func distance(_ a: String, _ b: String) -> Int {
        let b = Array(b)
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() { (corner, row[j + 1]) = (row[j + 1], min(corner + (x == y ? 0 : 1), row[j] + 1, row[j + 1] + 1)) }
        }
        return row[b.count]
    }

    /// Returns whether it's a name: short, and with letters in it.
    @discardableResult
    public func add(_ name: String) -> Bool {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'“”.,"))
        guard (2...40).contains(name.count), name.contains(where: \.isLetter), !name.contains(where: \.isNewline), name.split(separator: " ").count <= 6 else { return false }
        save(all().filter { $0.lowercased() != name.lowercased() } + [name])
        return true
    }

    @discardableResult
    public func remove(_ name: String) -> Bool {
        let before = all(), after = before.filter { $0.lowercased() != name.lowercased() }
        if after.count < before.count { save(after) }
        return after.count < before.count
    }

    private func save(_ names: [String]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (names.suffix(Self.most).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// The learned ones, and Ditto's own tools and models. Short, because a long list helps less.
    public func worthHearing(in box: Toolbox) -> [String] {
        let tools = box.trusted.filter { box.installed.contains($0.id) }.map(\.name) + box.own.sorted()
        var seen = Set<String>()
        // The last ones count most.
        return Array((["Claude", "Codex", "Haiku", "Sonnet", "Opus", "Ditto"] + tools + all()).reversed().filter { seen.insert($0.lowercased()).inserted }.reversed())
    }

    static func hint(_ names: [String]) -> String? { names.isEmpty ? nil : "Names: " + names.joined(separator: ", ") + "." }
}
