import Foundation

/// The last request, as far as a problem report needs it. Kept in memory only.
public struct Report: Sendable {
    public enum End: Sendable, Equatable { case fine, declined, cant, failed(String) }

    public var provider = "", model = "", effort = "", language = ""
    /// Each command's programs, and how it ended.
    public private(set) var commands: [String] = []
    public var end: End?
    public init() {}

    public mutating func ran(_ command: String) { commands.append(Self.programs(command)) }
    public mutating func ended(_ code: Int32) {
        guard let last = commands.popLast() else { return }
        commands.append(last + (code == 0 ? "" : " (failed with \(code))"))
    }

    /// Only the names: what comes after them can hold anything.
    static func programs(_ command: String) -> String {
        var seen = Set<String>()
        let names = Commands.read(command).uses.map { String($0.program.split(separator: "/").last ?? "") }
            .filter { $0.wholeMatch(of: /[A-Za-z0-9._-]{1,30}/) != nil && seen.insert($0).inserted }
        return names.isEmpty ? "a shell command" : names.joined(separator: ", ")
    }

    /// What goes on the form. Opening it already sends this to GitHub, so what was said, the commands and
    /// what they printed are left out: the user adds what they're happy to share.
    public var details: String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var lines = ["Ditto \(Ditto.version)\(Ditto.isRelease ? "" : ", built from source"), macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"]
        if !provider.isEmpty { lines.append("\(provider), \(model), \(effort) effort, listening in \(language)") }
        if !commands.isEmpty { lines.append("Ran: " + commands.suffix(8).joined(separator: " → ")) }
        switch end {
        case .fine: lines.append("Ended: as if it had worked")
        case .declined: lines.append("Ended: nobody said yes")
        case .cant: lines.append("Ended: Ditto said it can’t")
        case .failed(let why): lines.append("Ended: \(Self.clean(why))")
        case nil: break
        }
        return lines.joined(separator: "\n")
    }

    static func clean(_ text: String) -> String {
        let clean = text.replacing(/[\w.+-]+@[\w-]+\.[\w.]+/, with: "(email)").replacing(/[a-z]+:\/\/\S+/, with: "(link)")
            .replacing(/(~|\/Users|\/Volumes|\/private|\/var|\/tmp)\/.*/, with: "(path)").replacing(/[“"‘'].*?[”"’']/, with: "“…”")
        return String(clean.prefix(200))
    }

    /// GitHub's form, filled in as far as Ditto can. Nothing is posted until the user presses the button there.
    public var form: URL {
        var url = URLComponents(string: Ditto.repository + "/issues/new")!
        url.queryItems = [.init(name: "template", value: "problem.yml"), .init(name: "details", value: details)]
        return url.url!
    }
}
