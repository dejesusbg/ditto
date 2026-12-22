import CryptoKit
import Foundation
import Security

/// This copy of Ditto: where it is, which version, and whether it came from a release.
public enum Ditto {
    public static let repository = "https://github.com/dejesusbg/ditto"
    /// Its name on npm.
    public static let package = "ditto-voice"

    /// The app this program is in. nil during development. (`ditto-cli` may be started through a link.)
    public static let app: URL? = {
        guard let program = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let app = program.appending(path: "../../..").standardizedFileURL
        return app.pathExtension == "app" ? app : nil
    }()

    private static var info: [String: Any] { app.map(info(of:)) ?? [:] }
    static func info(of app: URL) -> [String: Any] {
        NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")) as? [String: Any] ?? [:]
    }

    public static let version = info["CFBundleShortVersionString"] as? String ?? "development"
    /// `scripts/release.sh` marks its builds. Anything else was built from source, and only its owner updates it.
    public static let isRelease = info["DittoRelease"] as? Bool ?? false
}

/// Gets new versions from npm, where Ditto is published. A new one has to be signed with the same key as
/// the copy it replaces, so a stolen npm account isn't enough to put something else on people's Macs.
public struct Updater: Sendable {
    public struct Release: Sendable, Equatable {
        public var version: String
        var file: URL
        /// npm's "sha512-…".
        var integrity: String
    }

    public struct Problem: LocalizedError, Equatable {
        public var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    public var app: URL
    var registry: URL
    var current: String

    public init(app: URL, registry: URL = URL(string: "https://registry.npmjs.org")!) {
        (self.app, self.registry) = (app, registry)
        current = Ditto.info(of: app)["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let parts = [a, b].map { $0.wholeMatch(of: /(\d{1,6})\.(\d{1,6})\.(\d{1,6})/).map { [Int($0.1)!, Int($0.2)!, Int($0.3)!] } }
        guard let a = parts[0], let b = parts[1] else { return false }
        return b.lexicographicallyPrecedes(a)
    }

    /// The published version, if it's newer than this one. Nothing about the user or the Mac is sent.
    public func look() async throws -> Release? {
        struct Published: Decodable {
            struct Dist: Decodable { var tarball: URL; var integrity: String }
            var version: String
            var dist: Dist
        }
        let published = try JSONDecoder().decode(Published.self, from: try await get(registry.appending(path: "\(Ditto.package)/latest"), limit: 1_000_000))
        guard Self.isNewer(published.version, than: current) else { return nil }
        guard published.dist.tarball.host() == registry.host(), published.dist.tarball.scheme == registry.scheme else { throw Problem("The update is somewhere else than expected") }
        return Release(version: published.version, file: published.dist.tarball, integrity: published.dist.integrity)
    }

    /// Downloads a release and checks it. The copy in use isn't touched until `swap`.
    public func download(_ release: Release) async throws -> URL {
        let data = try await get(release.file, limit: 80_000_000)
        guard release.integrity == "sha512-" + Data(SHA512.hash(data: data)).base64EncodedString() else { throw Problem("The download is damaged") }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let file = folder.appending(path: "ditto.tgz")
        try data.write(to: file)
        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-xzf", file.path, "-C", folder.path, "package/Ditto.app"]
        tar.standardError = FileHandle.nullDevice
        try tar.run()
        tar.waitUntilExit()
        try? FileManager.default.removeItem(at: file)
        let new = folder.appending(path: "package/Ditto.app")
        do {
            guard tar.terminationStatus == 0 else { throw Problem("The download is damaged") }
            try check(new, is: release.version)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return new
    }

    /// The same app, signed by the same person, and really newer: an old release can't be passed off as a new one.
    func check(_ new: URL, is version: String) throws {
        var mine: SecStaticCode?, theirs: SecStaticCode?, identity: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &identity) == errSecSuccess, let identity,
              SecStaticCodeCreateWithPath(new as CFURL, [], &theirs) == errSecSuccess, let theirs else { throw Problem("The update’s signature can’t be read") }
        let everything = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(theirs, everything, identity) == errSecSuccess else { throw Problem("The update isn’t signed by Ditto’s maker") }
        let inside = Ditto.info(of: new)["CFBundleShortVersionString"] as? String ?? ""
        guard inside == version, Self.isNewer(inside, than: current) else { throw Problem("The update isn’t the version it says") }
    }

    /// Puts it where the old one was. macOS keeps the running copy going until it quits.
    public func swap(for new: URL) throws { _ = try FileManager.default.replaceItemAt(app, withItemAt: new) }

    /// Opens the app again once this process is gone.
    public static func reopen(_ app: URL, arguments: [String] = []) throws {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        wait.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; app=$1; shift; exec /usr/bin/open \"$app\" --args \"$@\"", "ditto", app.path] + arguments
        try wait.run()
    }

    private func get(_ url: URL, limit: Int) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 60))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Problem("npm didn’t answer") }
        guard data.count <= limit else { throw Problem("The download is too big") }
        return data
    }
}
