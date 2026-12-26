import AppKit

/// Makes a CapCut project out of an edited film: the same cuts, captions and music, each still there to change.
/// The project itself is written by `capcut-cli`, in the format of the CapCut that's on this Mac.
public struct CapCut: Sendable {
    let shell: Shell
    public init(path: String) { shell = Shell(path: path, timeout: 120) }

    static let app = "com.lemon.lvoverseas"

    /// Before any work, so nobody waits for a video and then hears it can't be done.
    public func check() throws {
        guard Shell.find("capcut-cli", in: shell.path) != nil else { throw SessionError.failed("Nothing was made: Ditto needs the trusted tool CapCut for this. GET it first") }
    }

    /// CapCut only sees a new project when it starts, and writes over what changed while it was open. It saves by itself, and closing it is asking it to quit, as ⌘Q does.
    public func close() async throws {
        func open() -> [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: Self.app).filter { !$0.isTerminated } }
        // While trying things out, the user's own CapCut stays as it is.
        guard Sandbox.only == nil, !open().isEmpty else { return }
        Film.Step.closing.tell()
        open().forEach { $0.terminate() }
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(200))
            if open().isEmpty { return }
        }
        throw SessionError.failed("Nothing was made: CapCut is still open, and may be asking the user something. It has to be closed for this")
    }

    /// Returns the project's name.
    public func save(_ film: Film.Cuts, named name: String) async throws -> String {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ditto-capcut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let spec = folder.appending(path: "project.json")
        // A project never replaces another one.
        for n in 1...50 {
            let called = n == 1 ? name : "\(name) \(n)"
            try JSONSerialization.data(withJSONObject: Self.project(film, named: called)).write(to: spec)
            let out = try await shell.run("capcut-cli compile \(Shell.quote(spec.path))", limit: 2000)
            if out.ok { return called }
            guard out.text.contains("already exists") else { throw SessionError.failed("CapCut's project couldn't be made: \(out.text.suffix(300))") }
        }
        throw SessionError.failed("CapCut has too many projects called \(name)")
    }

    /// What `capcut-cli compile` reads. Times are in seconds.
    static func project(_ film: Film.Cuts, named name: String) -> [String: Any] {
        var at = 0.0
        let clips = film.parts.map { part -> [String: Any] in
            defer { at += part.time.upperBound - part.time.lowerBound }
            return ["path": part.clip.standardizedFileURL.path, "start": at, "sourceStart": part.time.lowerBound, "duration": part.time.upperBound - part.time.lowerBound]
        }
        var tracks: [[String: Any]] = [["type": "video", "name": "Video", "items": clips]]
        // One text for each line, so it's easy to change there.
        let lines = Film.lines(film.words).map { line -> [String: Any] in
            ["text": line.text, "start": line.time.lowerBound, "duration": line.time.upperBound - line.time.lowerBound, "fontSize": 10, "color": "#FFFFFF", "x": 0, "y": film.size.height > film.size.width ? -0.45 : -0.75]
        }
        if !lines.isEmpty { tracks.append(["type": "text", "name": "Captions", "items": lines]) }
        guard let song = film.song, song.length > 0 else { return ["name": name, "width": Int(film.size.width), "height": Int(film.size.height), "fps": film.rate, "tracks": tracks] }
        // A clip of its own, again and again if it's short, and the last one fades out.
        let plays = stride(from: 0, to: at - 0.01, by: song.length).map { start -> [String: Any] in
            ["path": song.file.standardizedFileURL.path, "start": start, "sourceStart": 0, "duration": min(song.length, at - start), "volume": Double(song.volume), "ref": "music \(start)"]
        }
        tracks.append(["type": "audio", "name": "Music", "items": plays])
        let fade: [String: Any] = ["op": "audio-fade", "target": plays.last?["ref"] ?? "", "fadeOut": min(song.fade, plays.last?["duration"] as? Double ?? 0)]
        return ["name": name, "width": Int(film.size.width), "height": Int(film.size.height), "fps": film.rate, "tracks": tracks, "operations": [fade]]
    }
}
