import Foundation
import Testing
@testable import DittoCore

@Suite struct UpdaterTests {
    @Test func onlyNewerVersionsCount() {
        for (a, b) in [("0.2.0", "0.1.0"), ("0.10.0", "0.9.9"), ("1.0.0", "0.99.99")] {
            #expect(Updater.isNewer(a, than: b))
            #expect(!Updater.isNewer(b, than: a))
        }
        for other in ["0.1.0", "", "1.0", "1.0.0-beta", "latest", "99999999999999999999.0.0"] { #expect(!Updater.isNewer(other, than: "0.1.0")) }
    }

    /// Without the key that signed the copy in use, nothing gets in: not even the same app.
    @Test func aCopySignedByNobodyIsRefused() throws {
        let folder = temporary("update")
        defer { try? FileManager.default.removeItem(at: folder) }
        func app(_ name: String, _ version: String) throws -> URL {
            let app = folder.appending(path: name)
            try FileManager.default.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: app.appending(path: "Contents/MacOS/Ditto"))
            NSDictionary(dictionary: ["CFBundleIdentifier": "dev.ditto.voice", "CFBundleExecutable": "Ditto", "CFBundleShortVersionString": version])
                .write(to: app.appending(path: "Contents/Info.plist"), atomically: true)
            let sign = Process()
            sign.executableURL = URL(filePath: "/usr/bin/codesign")
            sign.arguments = ["--force", "--sign", "-", app.path]
            sign.standardError = FileHandle.nullDevice
            try sign.run()
            sign.waitUntilExit()
            return app
        }
        let old = try app("Old.app", "0.1.0"), new = try app("New.app", "0.2.0")
        #expect(throws: Updater.Problem.self) { try Updater(app: old).check(new, is: "0.2.0") }
    }
}

@Suite struct ReportTests {
    /// The form is on the internet as soon as it opens, so nothing the user said or did may be on it.
    @Test func holdsNothingPrivate() {
        var report = Report()
        report.ran("cd ~/Documents/Divorce && grep -r 'Laura Gómez' . | head -3")
        report.ended(2)
        report.ran("osascript -e 'tell application \"Messages\" to send \"I quit\" to buddy \"+1 555 0100\"'")
        report.end = .failed("Couldn't open “salary 2026.pdf” in /Users/laura/Secret plans/x for laura@example.com, see https://x.co/token=1")
        let form = report.form.absoluteString.removingPercentEncoding ?? ""
        for secret in ["Divorce", "Laura", "laura", "555", "quit", "salary", "Secret", "token", "example.com"] { #expect(!form.contains(secret), "\(secret) is in \(form)") }
        #expect(form.contains("cd, grep, head (failed with 2) → osascript"))
    }
}

@Suite struct AnswerTests {
    @Test func lookingIsntDoing() {
        for command in ["find ~/a -iname '*.pdf' | wc -l", "ditto-cli learned", "awk -F, '{s+=$3} END {print s}' a.csv", "cat a.txt 2>/dev/null", "ls -t ~/Downloads | head -1", "textutil -convert txt -stdout a.docx | wc -w"] { #expect(Guard().onlyLooks(command), "\(command)") }
        for command in ["mv -n a b", "echo hi > a.txt", "ditto-cli learned remove all", "ditto-cli forget", "sed -i '' s/a/b/ x", "find . -name x -delete", "osascript -e 'set volume 3'", "find . -exec mv {} b \\;"] { #expect(!Guard().onlyLooks(command), "\(command)") }
    }

    @Test func bareAppleScriptGoesBack() {
        guard case .fix(let how) = Guard().check("tell application \"System Events\" to tell appearance preferences to set dark mode to true\nend") else { Issue.record("not sent back"); return }
        #expect(how.contains("osascript"))
    }

    @Test func itCanSoItHasToTry() {
        for words in ["SAY: I can’t read files directly here.", "CANT: I can't run the unzip command here", "SAY: I don't have access to your files", "SAY: I can’t view the picture here.", "SAY: I can’t determine the time there without checking a live clock."] { #expect(Reply.parse(words)?.givesUp == true, "\(words)") }
        for words in ["SAY: 43.2", "CANT: There's no trusted tool for Instagram yet", "SAY: It can't rain today"] { #expect(Reply.parse(words)?.givesUp == false, "\(words)") }
    }
}
