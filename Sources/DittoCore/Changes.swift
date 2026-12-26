import Foundation

/// What a command did to the user's files, kept so "undo that" can take back exactly that. The folders a command
/// names are looked at before and after it runs. A file keeps its number (its inode) wherever it goes, even in the
/// Trash, so it doesn't matter how it was moved or renamed. New files get higher numbers than any before them.
struct Changes: Sendable, Equatable {
    struct File: Sendable, Hashable {
        var id: UInt64
        /// Where it was before it was moved, or where it was made.
        var path: String
        var name: String { (path as NSString).lastPathComponent }
        /// It's there, but in another folder than it was.
        var isAway: Bool { Changes.path(of: id).map { ($0 as NSString).deletingLastPathComponent != (path as NSString).deletingLastPathComponent } ?? false }
    }

    /// Moved, renamed or put in the Trash.
    var moved: [File] = []
    var made: [File] = []
    /// It changed files in place that are Ditto's own, or whose originals it kept. Then nothing else to see is fine.
    var isKept = false
    var isEmpty: Bool { moved.isEmpty && made.isEmpty }

    /// Those of a later command in the same request. Where a file was first is where it goes back to.
    mutating func add(_ later: Changes) {
        let known = Set((moved + made).map(\.id))
        moved += later.moved.filter { !known.contains($0.id) }
        made += later.made
        isKept = isKept || later.isKept
    }

    // MARK: Looking

    /// Programs that only read, make and move files. A command with anything else in it does more than this can take back.
    private static let programs = Guard.harmless.union([
        "find", "xargs", "sort", "uniq", "date", "sed", "awk", "tee", "ln", "zip", "unzip", "tar", "gzip", "gunzip", "ditto", "sips", "textutil", "trash", "rm", "rmdir",
        "ffmpeg", "ffprobe", "magick", "gs", "yt-dlp", "pdf-text", "pdf-pages", "video-edit", "capcut-edit", "officecli", "exiftool", "qrencode",
    ])
    static func isAll(of command: String) -> Bool { Set(Commands.uses(in: command).map(\.program)).isSubset(of: programs) }

    /// The folders a command names, as far as they're written out: `~/Desktop/*.png` is about the Desktop. Only these, so
    /// macOS never asks the user about a folder the command doesn't need.
    static func folders(in command: String, from home: String) -> [String] {
        var here = Sandbox.real(home), found: [String] = []
        let read = Commands.read(command)
        for (program, name) in read.uses.flatMap({ use in use.arguments.map { (use.program, $0) } }) + read.writes.map({ (">", $0.file) }) where !name.hasPrefix("-") && !name.contains("://") {
            var path = String(name.prefix { !"*?[{\(Commands.unknown)".contains($0) })
            if path.hasPrefix("~") { path = NSString(string: path).expandingTildeInPath } else if !path.hasPrefix("/") { path = here + "/" + path }
            path = (path as NSString).standardizingPath
            var isFolder: ObjCBool = false
            while !FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) { path = (path as NSString).deletingLastPathComponent }
            path = Sandbox.real(path)
            if isFolder.boolValue { found.append(path) }
            if program == "cd", isFolder.boolValue { here = path }
            // The folder it's in too: it may be what's moved. Not the one the command works in.
            if path != here { found.append((path as NSString).deletingLastPathComponent) }
        }
        // Nothing moves in or out of a folder that can't be written to.
        return Set(found + [here]).filter { access($0, W_OK) == 0 }.sorted()
    }

    /// How things were before a command.
    struct Before: Sendable {
        private var folders: [File] = []
        private var files: [UInt64: (name: String, folder: File)] = [:]
        private let first: UInt64
        private let began = Date()

        /// nil = a folder is on another disk, where numbers may be used again.
        init?(_ command: String, from home: URL) {
            let new = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString)").path
            guard FileManager.default.createFile(atPath: new, contents: nil), let id = Changes.id(new) else { return nil }
            unlink(new)
            first = id
            for path in Changes.folders(in: command, from: home.path) {
                guard let id = Changes.id(path) else { return nil }
                if folders.contains(where: { $0.id == id }) { continue }  // ~/desktop and ~/Desktop
                let folder = File(id: id, path: Changes.path(of: id) ?? path)
                folders.append(folder)
                for file in Self.list(path) { files[file.id] = (file.name, folder) }
            }
        }

        /// nil = something can't be taken back, or can't be told: better none of it than half of it.
        /// `kept`: files whose originals Ditto put away, or that it made. A new one in their place is what was asked for.
        func changes(kept: Set<String> = []) -> Changes? {
            var out = Changes()
            let places = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, Changes.path(of: $0.id)) })
            for (id, file) in files {
                guard let now = Changes.path(of: id) else {
                    if kept.contains(file.folder.path + "/" + file.name) { continue }
                    return nil  // deleted for good
                }
                // In a folder that was moved, the files haven't moved themselves. One with several names (hard links) may answer with another.
                if let place = places[file.folder.id] ?? nil, case let there = place + "/" + file.name, now == there || Changes.hasNames(there) && Changes.id(there) == id { continue }
                out.moved.append(File(id: id, path: file.folder.path + "/" + file.name))
            }
            for case let place? in places.values {
                for file in Self.list(place) where files[file.id] == nil {
                    guard isNew(file.id), isNew(everythingIn: file.path) else { return nil }
                    out.made.append(file)
                }
            }
            // During a long command, the user may have moved something themselves.
            guard out.moved.isEmpty || Date().timeIntervalSince(began) < 30 else { return nil }
            out.moved.sort { $0.path < $1.path }
            out.made.sort { $0.path < $1.path }
            return out
        }

        private func isNew(_ id: UInt64) -> Bool { id > first }

        /// A new folder may hold files that came from somewhere Ditto didn't look.
        private func isNew(everythingIn folder: String) -> Bool {
            guard let inside = FileManager.default.enumerator(atPath: folder) else { return true }
            return inside.allSatisfy { name in Changes.id("\(folder)/\(name)").map { isNew($0) || files[$0] != nil } ?? false }
        }

        /// What Finder would show, without a browser's unfinished downloads: those get their real name by themselves.
        private static func list(_ folder: String) -> [File] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                .filter { !$0.hasPrefix(".") && !["crdownload", "download", "part"].contains(($0 as NSString).pathExtension) }
                .compactMap { name in Changes.id("\(folder)/\(name)").map { File(id: $0, path: "\(folder)/\(name)") } }
        }
    }

    /// The disk the user's home is on.
    private static let disk: fsid_t = {
        var about = statfs()
        statfs(NSHomeDirectory(), &about)
        return about.f_fsid
    }()

    /// nil = it isn't there, or it's on another disk.
    static func id(_ path: String) -> UInt64? {
        var about = stat()
        return lstat(path, &about) == 0 && about.st_dev == disk.val.0 ? about.st_ino : nil
    }

    private static func hasNames(_ path: String) -> Bool {
        var about = stat()
        return lstat(path, &about) == 0 && about.st_mode & S_IFMT == S_IFREG && about.st_nlink > 1
    }

    /// Where it is now. nil = deleted.
    static func path(of id: UInt64) -> String? {
        var disk = disk, path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = fsgetpath(&path, path.count, &disk, id)
        return length > 0 ? String(decoding: path.prefix(length).prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self) : nil
    }

    // MARK: Changing a file in place

    /// The files that trusted tools in this command change in place, as far as they're there. Never a folder: what's in it isn't known.
    static func edited(by command: String, trusted: [Trusted], from home: String) -> [String] {
        var here = home, found: [String] = []
        for use in Commands.uses(in: command) {
            func whole(_ path: String) -> String { ((path.hasPrefix("~") ? NSString(string: path).expandingTildeInPath : path.hasPrefix("/") ? path : here + "/" + path) as NSString).standardizingPath }
            if use.program == "cd", let to = use.arguments.last { here = whole(to) }
            guard let tool = trusted.first(where: { $0.commands.contains(use.program) }) else { continue }
            found += tool.edited(use.arguments).map(whole).flatMap { FileManager.default.fileExists(atPath: $0) ? [$0] : matches($0) }.map(Sandbox.real)  // a link's own file is the one that changes
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0).inserted }
    }

    static func isFolder(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }

    /// What `*` and `?` stand for, in capitals or not, as in the shell that runs it.
    private static func matches(_ pattern: String) -> [String] {
        guard pattern.contains(where: { "*?[".contains($0) }) else { return [] }
        let either = pattern.contains("[") ? pattern : pattern.map { $0.isLetter && $0.lowercased() != $0.uppercased() ? "[\($0.lowercased())\($0.uppercased())]" : String($0) }.joined()
        var out = glob_t()
        defer { globfree(&out) }
        guard glob(either, 0, nil, &out) == 0 else { return [] }
        return (0..<Int(out.gl_pathc)).compactMap { out.gl_pathv[$0].map { String(cString: $0) } }
    }

    /// The original goes to the Trash, and an identical copy takes its place. It's the copy that gets changed.
    static func keep(_ path: String, trash: (String) throws -> Void) throws {
        let copy = (path as NSString).deletingLastPathComponent + "/.ditto-\(UUID().uuidString.prefix(8))"
        try FileManager.default.copyItem(atPath: path, toPath: copy)  // on a Mac's own disk this takes no time and no space
        do { try trash(path) } catch { unlink(copy); throw error }
        guard rename(copy, path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    // MARK: Taking it back

    /// Every file back where it was, wherever it is by now. Returns those that made it, and leaves the others in `moved`.
    mutating func putBack() -> [File] {
        var back: [File] = [], again = true
        let ours = Set((moved + made).map(\.id))
        // In rounds: a folder has to be back before what was in it.
        while again {
            again = false
            moved.removeAll { file in
                guard let now = Self.path(of: file.id) else { return false }
                if now != file.path {
                    // Never over another file. If one of these has its place, they change places.
                    let isOurs = Self.id(file.path).map { $0 != file.id && ours.contains($0) } ?? false
                    guard renamex_np(now, file.path, UInt32(isOurs ? RENAME_SWAP : RENAME_EXCL)) == 0 else { return false }
                }
                back.append(file)
                again = true
                return true
            }
        }
        return back
    }

    private static func isInTrash(_ file: File) -> Bool { path(of: file.id).map { $0 != file.path && !$0.hasPrefix((file.path as NSString).deletingLastPathComponent + "/") } ?? false }

    /// What was made and is still there. Folders with nothing in them go right away: there's nothing to lose.
    func leftovers() -> [String] {
        // One that changed places with its original is in the Trash already.
        made.filter { file in !Self.isInTrash(file) }.compactMap { Self.path(of: $0.id) }.filter { path in
            guard let inside = FileManager.default.enumerator(atPath: path), (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory else { return true }
            while let name = inside.nextObject() as? String {
                if inside.fileAttributes?[.type] as? FileAttributeType != .typeDirectory, !name.hasSuffix(".DS_Store") { return true }
            }
            return (try? FileManager.default.removeItem(atPath: path)) == nil
        }
    }
}
