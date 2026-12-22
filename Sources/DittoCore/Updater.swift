import CryptoKit
import Foundation
import Security

/// This copy of Ditto: where it is, which version, and whether it came from a release.
public enum Ditto {
    public static let repository = "https://github.com/dejesusbg/ditto"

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

/// Gets new versions from Ditto's releases on GitHub. A new one has to be signed with the same key as
/// the copy it replaces, so a stolen GitHub account isn't enough to put something else on people's Macs.
public struct Updater: Sendable {
    public struct Release: Sendable, Equatable {
        public var version: String
        /// Of the packed app.
        var sha256: String
    }

    public struct Problem: LocalizedError, Equatable {
        public var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    public var app: URL
    var releases: URL
    var current: String

    public init(app: URL, releases: URL = URL(string: Ditto.repository + "/releases")!) {
        (self.app, self.releases) = (app, releases)
        current = Ditto.info(of: app)["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let parts = [a, b].map { $0.wholeMatch(of: /(\d{1,6})\.(\d{1,6})\.(\d{1,6})/).map { [Int($0.1)!, Int($0.2)!, Int($0.3)!] } }
        guard let a = parts[0], let b = parts[1] else { return false }
        return b.lexicographicallyPrecedes(a)
    }

    /// The published version, if it's newer than this one. Nothing about the user or the Mac is sent.
    public func look() async throws -> Release? {
        // scripts/release.sh puts it beside the app in each release.
        struct Latest: Decodable { var version: String; var sha256: String }
        let data = try await get("latest/download/latest.json", limit: 10_000)
        guard let latest = try? JSONDecoder().decode(Latest.self, from: data) else { throw Problem("GitHub’s answer can’t be read") }
        return Self.isNewer(latest.version, than: current) ? Release(version: latest.version, sha256: latest.sha256) : nil
    }

    /// Downloads a release and checks it. The copy in use isn't touched until `swap`.
    public func download(_ release: Release) async throws -> URL {
        let data = try await get("download/v\(release.version)/Ditto.tgz", limit: 80_000_000)
        guard release.sha256 == SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() else { throw Problem("The download is damaged") }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        let file = folder.appending(path: "ditto.tgz")
        try data.write(to: file)
        let tar = Process()
        tar.executableURL = URL(filePath: "/usr/bin/tar")
        tar.arguments = ["-xzf", file.path, "-C", folder.path, "Ditto.app"]
        tar.standardError = FileHandle.nullDevice
        try tar.run()
        tar.waitUntilExit()
        try? FileManager.default.removeItem(at: file)
        let new = folder.appending(path: "Ditto.app")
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

    private func get(_ path: String, limit: Int) async throws -> Data {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: releases.appending(path: path), timeoutInterval: 60))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Problem("GitHub didn’t answer") }
        guard data.count <= limit else { throw Problem("The download is too big") }
        return data
    }
}
