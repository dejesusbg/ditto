import Foundation

/// A conversation with a model. One per request, so requests can run side by side.
public protocol Session: Sendable {
    func ask(_ text: String, seeing pictures: [Picture]) async throws -> String
    func close()
    /// It tends to answer, or ask the user, before it has looked or done anything.
    var speaksTooSoon: Bool { get }
    /// Who gets what is sent, as people know them.
    var reader: String { get }
    /// Goes on with an empty memory. false = this one can't.
    func startOver() -> Bool
}

extension Session {
    public var speaksTooSoon: Bool { false }
    public func startOver() -> Bool { false }
    public var reader: String { Provider.claude.reader }
    func ask(_ text: String) async throws -> String { try await ask(text, seeing: []) }
}

public enum SessionError: LocalizedError {
    case notInstalled(Provider), ended(String), failed(String)
    public var errorDescription: String? {
        switch self {
        case .notInstalled(let provider): "The \(provider.rawValue) CLI isn't installed"
        case .ended(let why): why.isEmpty ? "The model stopped" : why
        case .failed(let why): why
        }
    }
}

/// Starts on the words there are when the voice stops, before the key is up and Whisper is done. If they turn out right, the answer is
/// already on its way. If not, nobody reads it, and a session that never heard them gets the right ones. Either way nothing runs before that.
public final class HeadStart: Session, @unchecked Sendable {
    private let lock = NSLock()
    private var session: any Session
    private var early: (text: String, reply: Task<String, Error>, spare: any Session)?
    /// The request itself has begun, or was given up.
    private var isOver = false
    public var speaksTooSoon: Bool { lock.withLock { session.speaksTooSoon } }
    public var reader: String { lock.withLock { session.reader } }

    public init(_ session: any Session) { self.session = session }

    /// Again with other words, only those count, and what came of the ones before is thrown away.
    public func begin(_ text: String, spare: () throws -> any Session) {
        lock.withLock {
            guard !isOver, early?.text != text, let new = try? spare() else { return }
            if let early { session.close(); session = early.spare }
            early = (text, Task { [session] in try await session.ask(text) }, new)
        }
    }

    public func ask(_ text: String, seeing pictures: [Picture]) async throws -> String {
        let (session, reply) = lock.withLock { () -> (any Session, Task<String, Error>?) in
            defer { (self.early, isOver) = (nil, true) }
            guard let begun = self.early else { return (self.session, nil) }
            if begun.text == text, pictures.isEmpty { begun.spare.close(); return (self.session, begun.reply) }
            self.session.close()
            self.session = begun.spare
            return (self.session, nil)
        }
        guard let reply else { return try await session.ask(text, seeing: pictures) }
        return try await withTaskCancellationHandler { try await reply.value } onCancel: { reply.cancel() }
    }

    public func startOver() -> Bool {
        guard let new = try? (lock.withLock { session } as? ModelSession)?.another() else { return false }
        lock.withLock { () -> any Session in defer { session = new }; return session }.close()
        return true
    }

    public func close() {
        let (session, spare) = lock.withLock { isOver = true; return (self.session, early?.spare) }
        session.close()
        spare?.close()
    }
}

/// One of the user's own CLIs, started ahead of time and left waiting for its first message, so a
/// request doesn't pay for the CLI's startup. It only writes commands, and Ditto runs them.
public final class ModelSession: Session, @unchecked Sendable {
    private let provider: Provider
    private let path: String
    private let process = Process()
    private let input = Pipe()
    private let lock = NSLock()
    private var dialect: any Dialect
    private var buffer = Data()
    private var errors = Data()
    private var waiting: CheckedContinuation<String, Error>?
    /// Said before the CLI was ready for it.
    private var early: (text: String, pictures: [Picture])?
    private var ready: Bool
    private var ended = false
    private var problem = ""
    private var savedAs: String?
    /// Itself, while it still has a conversation to find and delete after being closed.
    private var stays: ModelSession?

    /// Now and then a connection hangs, and the CLI waits for minutes.
    var patience = Duration.seconds(300)

    public var speaksTooSoon: Bool { provider == .codex }
    public var reader: String { provider.reader }

    /// Without a model or an effort: the cheapest model, at the lowest effort.
    public convenience init(_ provider: Provider, path: String, model: String? = nil, effort: String? = nil, system: String) throws {
        let (model, effort) = (model ?? provider.cheapest, effort ?? Provider.lowest)
        try self.init(provider, path: path, again: { try ModelSession(provider, path: path, model: model, effort: effort, system: system) }) { folder in
            switch provider {
            case .claude: return ClaudeDialect(model: model, effort: effort, system: system)
            case .codex: return CodexDialect(model: model, effort: effort, system: system, folder: folder.path)
            case .agy:
                try AgyDialect.write(system: system, in: folder)
                return AgyDialect(model: "\(model)-\(effort)")  // it names each pair
            }
        }
        if effort == Provider.lowest { patience = .seconds(60) }
    }

    /// Only to ask Codex which models it has.
    convenience init(listing path: String) throws { try self.init(.codex, path: path) { _ in CodexModels() } }

    /// The same model with the same instructions, and nothing said yet.
    private let again: (@Sendable () throws -> ModelSession)?
    func another() throws -> ModelSession? { try again?() }

    private init(_ provider: Provider, path: String, again: (@Sendable () throws -> ModelSession)? = nil, dialect make: (URL) throws -> any Dialect) throws {
        guard let binary = provider.binary(in: path) else { throw SessionError.notInstalled(provider) }
        (self.provider, self.path, self.again) = (provider, path, again)
        // A folder of Ditto's own, so no project's instructions or hooks are picked up.
        let folder = Toolbox.home.appending(path: "session/\(provider.rawValue)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        dialect = try make(folder)
        ready = dialect.isEager
        process.executableURL = URL(filePath: binary)
        process.currentDirectoryURL = folder
        process.arguments = dialect.arguments
        process.environment = Shell.environment(path: path).merging(dialect.environment) { $1 }
        let output = Pipe(), error = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = error
        // Writing to a CLI that has quit is an error to handle, not a signal that ends Ditto.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil } else { self?.received(data) }
        }
        error.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil } else { self?.lock.withLock { self?.errors.append(data) } }
        }
        process.terminationHandler = { [weak self] _ in self?.finished() }
        try process.run()
        for line in dialect.opening { send(line) }
    }

    public func ask(_ text: String, seeing pictures: [Picture]) async throws -> String {
        let late = Task { [weak self, patience, provider] in
            guard (try? await Task.sleep(for: patience)) != nil else { return }
            self?.resume(.failure(SessionError.failed("\(provider.name) didn’t answer. Try again.")))
            self?.close()
        }
        defer { late.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                enum Next { case dead, wait, send([String: Any]) }
                let next = lock.withLock { () -> Next in
                    if ended || !problem.isEmpty { return .dead }
                    waiting = c
                    if ready { return .send(dialect.message(text, pictures)) }
                    early = (text, pictures)
                    return .wait
                }
                switch next {
                case .dead: c.resume(throwing: SessionError.ended(errorText()))
                case .wait: break
                case .send(let line): send(line)
                }
            }
        } onCancel: {
            resume(.failure(CancellationError()))
            close()
        }
    }

    public func close() {
        guard process.isRunning else { return }
        // agy saves the conversation under a name it gives when it's ready. Until then, let it finish
        // starting: with nothing left to read, it quits by itself.
        if provider == .agy, lock.withLock({ () -> Bool in
            guard !ready, !ended else { return false }
            stays = self
            return true
        }) { try? input.fileHandleForWriting.close(); return }
        process.terminate()
        forget()
    }

    deinit {
        guard process.isRunning else { return }
        process.terminate()
        forget()
    }

    private func forget() {
        guard let id = lock.withLock({ () -> String? in defer { savedAs = nil }; return savedAs }) else { return }
        AgyDialect.forget(id, after: process.processIdentifier, path: path)
    }

    private func send(_ line: [String: Any]) {
        do {
            try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: line) + Data("\n".utf8))
        } catch { resume(.failure(SessionError.ended(errorText()))) }
    }

    private func received(_ data: Data) {
        let heard = lock.withLock { () -> [Heard] in
            var heard: [Heard] = []
            buffer.append(data)
            while let end = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<end]
                buffer = Data(buffer[buffer.index(after: end)...])
                if let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { heard += dialect.read(o) }
            }
            return heard
        }
        for thing in heard {
            switch thing {
            case .ready:
                let first = lock.withLock { () -> [String: Any]? in
                    ready = true
                    defer { early = nil }
                    return early.map { dialect.message($0.text, $0.pictures) }
                }
                if let first { send(first) }
            case .reply(let text): resume(.success(text))
            case .failed(let why):
                // Kept, because it can go wrong before anything is asked.
                lock.withLock { if !ready { problem = why } }
                resume(.failure(SessionError.failed(why)))
            case .send(let line): send(line)
            case .savedAs(let id): lock.withLock { savedAs = id }
            }
        }
    }

    private func finished() {
        lock.withLock { ended = true }
        forget()
        resume(.failure(SessionError.ended(errorText())))
        lock.withLock { stays = nil }
    }

    private func resume(_ result: Result<String, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<String, Error>? in
            defer { waiting = nil }
            return waiting
        }
        c?.resume(with: result)
    }

    private func errorText() -> String {
        let (problem, data) = lock.withLock { (self.problem, errors) }
        guard problem.isEmpty else { return problem }
        return String(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
    }
}
