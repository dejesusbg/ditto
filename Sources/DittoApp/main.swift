import AppKit
import DittoCore
import Speech
import SwiftUI

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let jobs = Jobs()
    private let key = HoldKey()
    private let choices = ChoiceKeys()
    private lazy var updates = Updates(jobs)
    private var panel: OverlayPanel?
    private var item: NSStatusItem?
    private var locales: [Locale] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dev, showing nothing on screen: `--render <folder>` draws every state to a PNG,
        // `--film <folder>` records the demo as frames.
        let args = CommandLine.arguments
        for (flag, run) in [("--render", Demo.render), ("--film", Demo.film)] {
            guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { continue }
            NSApp.setActivationPolicy(.prohibited)
            let folder = URL(filePath: args[i + 1])
            Task { await run(folder); exit(0) }
            return
        }
        NSApp.setActivationPolicy(.accessory)
        let panel = OverlayPanel(jobs: jobs)
        self.panel = panel
        jobs.changed = { [weak panel] in panel?.refresh() }
        // `--demo` plays every state on screen, with no microphone and no commands.
        if args.contains("--demo") {
            Task { await Demo.play(jobs, scene: Demo.scene); try? await Task.sleep(for: .seconds(1)); NSApp.terminate(nil) }
            return
        }
        key.onHold = { [jobs] in jobs.startListening() }
        key.onRelease = { [jobs] in jobs.stopListening() }
        key.onCancel = { [jobs] in jobs.cancelListening() }
        key.onTap = { [jobs] in jobs.tapped() }
        key.key = jobs.talkKey
        jobs.keyChanged = { [key] in key.key = $0 }
        key.start()
        choices.keys = { [jobs] in jobs.choiceKeys }
        choices.onDown = { [jobs] in jobs.holding($0) }
        choices.onChosen = { [jobs] in jobs.chose($0) }
        choices.start()
        for news in Settings.News.allCases {
            DistributedNotificationCenter.default().addObserver(forName: jobs.settings.signal(news), object: nil, queue: .main) { [jobs] _ in
                Task { @MainActor in await jobs.heard(news) }
            }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = PixelO.menuBarImage()
        item.button?.setAccessibilityLabel("Ditto")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item

        jobs.lookForUpdate = { [updates] in await updates.look() }
        updates.start()

        Task {
            // `--setup` plays the first run again.
            if args.contains("--setup") || !jobs.settings.isSetUp {
                await Setup.run(jobs)
            } else {
                await jobs.setUp()
                // After an update in the background, only a problem is worth saying.
                if let problem = jobs.setupProblem { jobs.show(.error(problem)) } else if !args.contains("--quiet") { jobs.show(.ready) }
            }
            let wanted = Set((Locale.preferredLanguages + ["en-US"]).compactMap { Locale(identifier: $0).language.languageCode?.identifier })
            locales = await SpeechTranscriber.supportedLocales
                .filter { wanted.contains($0.language.languageCode?.identifier ?? "") }
                .sorted { $0.identifier < $1.identifier }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        jobs.stopEverything()
        updates.finish()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(label(jobs.setupProblem ?? "Hold \(jobs.talkKey.name) and speak"))
        jobs.lookAgain()
        menu.addItem(label("\(jobs.box.tools.count) tools and \(jobs.box.apps.count) apps found"))
        menu.addItem(.separator())
        let languages = NSMenu()
        let chosen = jobs.settings.localeName
        for l in locales {
            let id = l.identifier(.bcp47)
            let entry = MenuAction(Locale.current.localizedString(forIdentifier: l.identifier) ?? id) { [jobs] in
                jobs.settings.setLocale(id)
                Task { await jobs.setUpSpeech() }
            }
            entry.state = id == chosen ? .on : .off
            languages.addItem(entry)
        }
        let language = NSMenuItem(title: "Spoken Language", action: nil, keyEquivalent: "")
        language.submenu = languages
        menu.addItem(language)
        if Whisper.find(in: jobs.path) != nil {
            let ears = NSMenu()
            for ear in Settings.Ears.allCases {
                let entry = MenuAction(ear.name) { [jobs] in jobs.settings.setEars(ear) }
                entry.subtitle = ear == .apple ? "Quicker, and uses little memory" : "Better with names and accents"
                entry.state = ear == jobs.settings.ears ? .on : .off
                ears.addItem(entry)
            }
            let item = NSMenuItem(title: "Speech Recognition", action: nil, keyEquivalent: "")
            item.submenu = ears
            menu.addItem(item)
        }
        let keys = NSMenu()
        for key in TalkKey.allCases {
            let entry = MenuAction(key.name) { [jobs] in jobs.use(key) }
            entry.state = key == jobs.talkKey ? .on : .off
            keys.addItem(entry)
        }
        let key = NSMenuItem(title: "Key to Hold", action: nil, keyEquivalent: "")
        key.submenu = keys
        menu.addItem(key)
        let models = NSMenu()
        for provider in Provider.allCases where Provider.offered.contains(provider) || provider.binary(in: jobs.path) != nil { models.addItem(modelItem(provider)) }
        let model = NSMenuItem(title: "Model", action: nil, keyEquivalent: "")
        model.submenu = models
        menu.addItem(model)
        let tools = NSMenuItem(title: "Tools", action: nil, keyEquivalent: "")
        tools.submenu = toolsMenu()
        menu.addItem(tools)
        if let looks = looksMenu() {
            let windows = NSMenuItem(title: "Windows It May Look At", action: nil, keyEquivalent: "")
            windows.submenu = looks
            menu.addItem(windows)
        }
        if let learned = learnedMenu() {
            let item = NSMenuItem(title: "What Ditto Has Learned", action: nil, keyEquivalent: "")
            item.submenu = learned
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(updates.item())
        let rate = MenuAction("Ask How Ditto Is Doing") { [jobs] in jobs.settings.asksToRate.toggle() }
        rate.state = jobs.settings.asksToRate ? .on : .off
        menu.addItem(rate)
        menu.addItem(MenuAction("Report a Problem…") { [jobs] in NSWorkspace.shared.open(jobs.last.form) })
        menu.addItem(MenuAction("Quit Ditto") { NSApp.terminate(nil) })
    }

    /// One CLI: its models, then how hard they think. Picking either one switches to it.
    private func modelItem(_ provider: Provider) -> NSMenuItem {
        let entry = MenuAction(provider.name) { [jobs] in Task { await jobs.pick(provider) } }
        entry.state = provider == jobs.provider ? .on : .off
        guard provider.binary(in: jobs.path) != nil else { entry.subtitle = "Not installed"; return entry }
        let all = jobs.models(of: provider)
        let id = jobs.settings.model(for: provider) ?? provider.cheapest, effort = jobs.settings.effort(for: provider) ?? Provider.lowest
        let now = all.first { $0.id == id }
        entry.subtitle = Provider.offered.contains(provider) ? "\(now?.name ?? id), \(effort) effort" : "Google’s terms may not allow this"
        let menu = NSMenu()
        for m in all {
            let item = MenuAction(m.name) { [jobs] in Task { await jobs.pick(provider, model: m.id) } }
            if m.id == provider.cheapest { item.subtitle = "Cheapest" }
            item.state = m.id == id ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.sectionHeader(title: "Effort"))
        for e in now?.efforts ?? [Provider.lowest] {
            let item = MenuAction(e == "xhigh" ? "Extra High" : e.capitalized) { [jobs] in Task { await jobs.pick(provider, effort: e) } }
            item.state = e == effort ? .on : .off
            menu.addItem(item)
        }
        entry.submenu = menu
        return entry
    }

    /// The trusted list. Picking a tool installs it, or goes through its setup again.
    private func toolsMenu() -> NSMenu {
        let menu = NSMenu(), store = SetupStore(), box = jobs.box
        menu.addItem(.sectionHeader(title: "Trusted"))
        for tool in box.trusted {
            let item = MenuAction(tool.name) { [jobs] in jobs.setUp(tool) }
            let here = box.installed.contains(tool.id), ready = here && (tool.setup == nil || store.isReady(tool))
            item.subtitle = !here ? "Not installed" : ready ? store.choice(for: tool)?.name ?? "Ready" : "Set up when it’s first used"
            item.state = ready ? .on : .off
            if Suggestion.entry(tool.id) != nil {
                item.subtitle = "Your own"
                item.submenu = NSMenu()
                item.submenu?.addItem(MenuAction("Set Up…") { [jobs] in jobs.setUp(tool) })
                item.submenu?.addItem(MenuAction("Suggest for Everyone…") { [jobs] in jobs.suggest(tool.id) })
            }
            menu.addItem(item)
        }
        let allowed = store.allowed.filter { box.trusted($0) == nil }
        if !allowed.isEmpty {
            menu.addItem(.sectionHeader(title: "Allowed by You"))
            for name in allowed {
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: ""), more = NSMenu()
                more.addItem(MenuAction("Suggest for Everyone…") { [jobs] in jobs.suggest(name) })
                more.addItem(MenuAction("Make Ditto Ask Again") { store.forget(name) })
                item.submenu = more
                item.state = .on
                menu.addItem(item)
            }
        }
        return menu
    }

    /// The apps the user said yes to with "Whenever I Ask". nil = none.
    private func looksMenu() -> NSMenu? {
        let store = SetupStore(), looks = store.looks.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
        guard !looks.isEmpty else { return nil }
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Only When You Ask"))
        for (bundle, name) in looks {
            let item = MenuAction(name) { store.forgetLook(at: bundle) }
            item.subtitle = "Click to make Ditto ask again"
            item.state = .on
            menu.addItem(item)
        }
        return menu
    }

    /// Requests that worked, so similar ones go quicker. nil = none yet.
    private func learnedMenu() -> NSMenu? {
        let recipes = Recipes(), all = recipes.learned(), most = 20
        guard !all.isEmpty else { return nil }
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: "Click One to Forget It"))
        for (request, atOnce) in all.prefix(most) {
            let item = MenuAction(request.count > 52 ? request.prefix(50).trimmingCharacters(in: .whitespaces) + "…" : request) { recipes.forget([request]) }
            if atOnce { item.subtitle = "Done at once, without the AI" }
            menu.addItem(item)
        }
        if all.count > most { menu.addItem(label("And \(all.count - most) older ones")) }
        menu.addItem(.separator())
        menu.addItem(MenuAction("Forget All") { recipes.forgetAll() })
        return menu
    }

    private func label(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}

final class MenuAction: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { run() }
}
