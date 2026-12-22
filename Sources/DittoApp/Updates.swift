import AppKit
import DittoCore

/// Keeps Ditto up to date without asking for attention: it looks a few times a day, gets the new version
/// ready beside the old one, and changes over once Ditto hasn't been used for a while.
@MainActor
final class Updates {
    private let jobs: Jobs
    private let updater = Ditto.isRelease ? Ditto.app.map { Updater(app: $0) } : nil
    private let started = Date()
    private var ready: (version: String, app: URL)?
    private var looking = false
    private var status = "Not checked yet"
    /// As long as Ditto remembers a conversation, so changing over never cuts one short.
    private let quiet: TimeInterval = 10 * 60

    init(_ jobs: Jobs) { self.jobs = jobs }

    func start() {
        guard updater != nil else { return }
        Task {
            try? await Task.sleep(for: .seconds(60), tolerance: .seconds(20))
            while true {
                if jobs.settings.updates { await look() }
                let next = Date().addingTimeInterval(6 * 3600)
                while Date() < next {
                    if ready != nil, jobs.settings.updates, jobs.isQuiet(for: quiet) { restart(quietly: true) }
                    try? await Task.sleep(for: ready == nil ? .seconds(1800) : .seconds(60), tolerance: .seconds(30))
                }
            }
        }
    }

    func look() async {
        guard let updater, !looking, ready == nil else { return }
        looking = true
        defer { looking = false }
        status = "Checking…"
        do {
            guard let release = try await updater.look() else { status = "Up to date"; return }
            status = "Getting \(release.version)…"
            ready = (release.version, try await updater.download(release))
        } catch { status = (error as? Updater.Problem)?.errorDescription ?? "Couldn’t check. Is this Mac online?" }
    }

    /// A build made while this one was running.
    private var isReplaced: Bool {
        guard let program = Bundle.main.executableURL, let made = (try? FileManager.default.attributesOfItem(atPath: program.path))?[.modificationDate] as? Date else { return false }
        return made > started
    }

    private func restart(quietly: Bool) {
        guard let app = Ditto.app else { return }
        guard finish() else { return }
        try? Updater.reopen(app, arguments: quietly ? ["--quiet"] : [])
        NSApp.terminate(nil)
    }

    /// Changes over to the new version if one is ready. Also when Ditto quits.
    @discardableResult
    func finish() -> Bool {
        guard let updater, let new = ready else { return true }
        ready = nil
        do { try updater.swap(for: new.app); return true } catch {
            status = "Couldn’t replace Ditto in \(updater.app.deletingLastPathComponent().lastPathComponent)"
            return false
        }
    }

    /// "Ditto 0.1.0" in the menu.
    func item() -> NSMenuItem {
        let item = NSMenuItem(title: "Ditto \(Ditto.version)", action: nil, keyEquivalent: ""), menu = NSMenu()
        func label(_ text: String) { let l = NSMenuItem(title: text, action: nil, keyEquivalent: ""); l.isEnabled = false; menu.addItem(l) }
        if let ready {
            label("\(ready.version) is ready")
            menu.addItem(MenuAction("Restart to Update") { [weak self] in self?.restart(quietly: false) })
        } else if isReplaced {
            label("There’s a newer build")
            menu.addItem(MenuAction("Restart to Use It") { [weak self] in self?.restart(quietly: false) })
        } else if updater != nil {
            label(status)
            menu.addItem(MenuAction("Check Now") { [weak self] in Task { await self?.look() } })
        } else { label("Built from source") }
        if updater != nil {
            let auto = MenuAction("Update Automatically") { [jobs] in jobs.settings.updates.toggle() }
            auto.state = jobs.settings.updates ? .on : .off
            menu.addItem(auto)
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction("What’s New") { NSWorkspace.shared.open(URL(string: Ditto.repository + "/blob/main/CHANGELOG.md")!) })
        item.submenu = menu
        return item
    }
}
