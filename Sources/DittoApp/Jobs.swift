import AppKit
import AVFoundation
import DittoCore
import Observation

/// One thing the user asked for, as the overlay shows it.
@MainActor @Observable
final class Job: Identifiable {
    /// The states of the Figma component, one for one.
    enum State: Equatable {
        case ready
        case listening, transcribing, processing
        case working(String)
        /// It has taken a picture of this app's window, and the model is reading it.
        case looking(String)
        case confirm(question: String, details: String?)
        case question(String)
        case result(String, detail: String?)
        case answer(String)
        case copied, done
        case error(String)
        case noTool(String)
        /// Something Ditto never looks at: an app, or "private windows".
        case hidden(String)
        case stopped
        case needsAction(Need)
        case downloading(String, Double)
        case limit(of: String, back: String?)
        case setup(Setup.Step, at: Int, of: Int)
        /// Setting up a tool before its first use.
        case tool(Onboarding.Card)
        /// "How is Ditto doing?", and what follows a "Bad".
        case rate, sorry(forgot: Bool)
    }

    enum Action { case yes, no, stop, copy, open(URL?), next, pick(String) }

    /// One of a card's choices, made by holding its key.
    struct Choice: Equatable {
        var id: String
        var title: String
        var key: ModifierKey
    }

    let id = UUID()
    var state: State { didSet { if state != oldValue { since = Date() } } }
    var settled = ""
    var guess = ""
    /// What the user said, which stays up until there's something to say about it.
    var said = ""
    var level = 0.0
    /// The choice whose key is down, and the one that was made.
    var holding: Int?
    var chosen: Int?
    @ObservationIgnored var request = ""
    @ObservationIgnored fileprivate(set) var report = Report()
    @ObservationIgnored var since = Date()
    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored var session: HeadStart?
    @ObservationIgnored var provider = Provider.claude
    /// What the user had in front when they let go of the key.
    @ObservationIgnored fileprivate var front: (app: String?, window: Window?)?
    /// The browser tab they had open when they pressed it. They can go to another one while they're still talking.
    @ObservationIgnored fileprivate var tab: Task<Page.Tab?, Never>?
    /// Something only the user can fix, noticed while a command ran.
    @ObservationIgnored var need: Need?
    /// Where it goes back to instead of leaving (the setup card).
    @ObservationIgnored var home: State?
    /// The question it goes back to if the spoken answer comes to nothing.
    @ObservationIgnored fileprivate var asked: (state: State, since: Date)?
    /// The last button pressed on a card.
    @ObservationIgnored var pressed: Action?
    var isAllSet: Bool { state == .allSet }
    @ObservationIgnored private var answer: CheckedContinuation<Answer, Never>?

    init(_ state: State = .listening) { self.state = state }

    func choices(_ talk: TalkKey) -> [Choice] {
        let options: [(String, String)]
        switch state {
        case .setup(.welcome, _, _): return TalkKey.allCases.map { Choice(id: $0.rawValue, title: $0.symbol, key: ModifierKey($0)) }
        case .setup(.chooseAI(let all), _, _): options = all.map { ($0.rawValue, $0 == .codex ? "ChatGPT" : $0.name) }
        case .setup(.language(let all), _, _): options = all.map { ($0.id, $0.name) }
        case .tool(let card): options = card.options.map { ($0.id, $0.name) }
        case .rate: options = Ratings.Rating.allCases.map { ($0.rawValue, $0.rawValue.capitalized) }
        default: return []
        }
        return zip(options, ModifierKey.choices(talk)).map { Choice(id: $0.0, title: $0.1, key: $1) }
    }

    fileprivate var isWaiting: Bool { answer != nil }

    /// A card with nothing to choose: one button to press.
    var hasOneButton: Bool {
        switch state {
        case .setup(let step, _, _): step.button != nil
        case .tool(.step), .sorry: true
        default: false
        }
    }

    fileprivate func ask(_ question: State) async -> Answer {
        await withCheckedContinuation { c in
            answer = c
            state = question
        }
    }

    fileprivate func reply(_ words: Answer) {
        guard let answer else { return }
        (self.answer, asked) = (nil, nil)
        if case .said(let words) = words { said = words } else { said = "" }
        if words != .no { state = .processing }
        answer.resume(returning: words)
    }

    /// Waits for one of a card's buttons, or for something to become true without one.
    @discardableResult
    func press(orUntil met: () async -> Bool = { false }) async -> Action? {
        pressed = nil
        var checked = Date()
        while !Task.isCancelled {
            if let action = pressed { pressed = nil; return action }
            if Date().timeIntervalSince(checked) > 1.5 {
                if await met() { return nil }
                checked = Date()
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Back to the question, as long on screen as it already was.
    fileprivate func askAgain() {
        guard let asked else { return }
        (state, since, self.asked, said) = (asked.state, asked.since, nil, "")
    }
}

/// Something Ditto can't fix by itself, and the button that takes the user there.
struct Need: Equatable {
    var icon: LucideName
    var message: String
    var button: String
    var url: URL?

    private static func privacy(_ pane: String) -> URL? { URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") }

    static let microphone = Need(icon: .micOff, message: "Ditto can’t hear you", button: "Open Settings", url: privacy("Privacy_Microphone"))
    static let files = Need(icon: .circleAlert, message: "Ditto can’t open that folder", button: "Open Settings", url: privacy("Privacy_FilesAndFolders"))
    static let fullDisk = Need(icon: .circleAlert, message: "Ditto needs Full Disk Access", button: "Open Settings", url: privacy("Privacy_AllFiles"))
    static let otherApps = Need(icon: .circleAlert, message: "Ditto can’t change other apps", button: "Open Settings", url: privacy("Privacy_AppBundles"))
    static func app(_ name: String) -> Need { Need(icon: .circleAlert, message: "Ditto can’t use \(name)", button: "Open Settings", url: privacy("Privacy_Automation")) }
    static func install(_ provider: Provider) -> Need { Need(icon: .unplug, message: "Ditto needs \(provider.product)", button: "Get It", url: provider.website) }
    static func signIn(_ provider: Provider) -> Need { Need(icon: .unplug, message: "\(provider.name) is signed out", button: "Sign In", url: provider.signInScript()) }

    static func get(_ tool: Trusted) -> Need { Need(icon: .download, message: "\(tool.name) isn’t installed", button: "Get It", url: URL(string: tool.website)) }

    init(_ blocked: Blocked) {
        switch blocked {
        case .app(let name): self = .app(name ?? "that app")
        case .folder: self = .files
        case .fullDisk: self = .fullDisk
        case .otherApps: self = .otherApps
        }
    }

    init(icon: LucideName, message: String, button: String, url: URL?) {
        self.icon = icon; self.message = message; self.button = button; self.url = url
    }
}

extension Job.State {
    /// Which look it is, whatever its words (a new look morphs the pill).
    var kind: Int {
        switch self {
        case .ready: 0
        case .listening: 1
        case .transcribing: 2
        case .processing: 3
        case .working: 4
        case .confirm: 5
        case .result: 6
        case .answer: 7
        case .copied: 8
        case .done: 9
        case .error: 10
        case .noTool: 11
        case .stopped: 12
        case .needsAction: 13
        case .downloading: 14
        case .limit: 15
        case .setup: 16
        case .question: 17
        case .tool: 18
        case .rate: 19
        case .sorry: 20
        case .looking: 21
        case .hidden: 22
        }
    }

    var words: String {
        switch self {
        case .working(let s), .answer(let s), .error(let s), .noTool(let s), .question(let s): s
        case .looking(let app): "Looking at \(app)"
        case .hidden(let what): "Ditto never looks at \(what)"
        case .confirm(let q, let d): q + (d ?? "")
        case .result(let s, let d): s + (d ?? "")
        case .downloading(let s, _): s
        case .needsAction(let n): n.message
        case .setup(let step, _, _): step.title
        case .tool(let card): card.title
        case .rate: "How is Ditto doing?"
        case .sorry: "Sorry about that"
        default: ""
        }
    }

    var isRating: Bool {
        switch self {
        case .rate, .sorry: true
        default: false
        }
    }

    var isRunning: Bool {
        switch self {
        case .processing, .working, .looking: true
        default: false
        }
    }

    /// How long it stays. nil = until something happens.
    var life: TimeInterval? {
        switch self {
        case .listening, .transcribing, .processing, .working, .looking, .confirm, .downloading, .tool: nil
        case .ready: 6
        case .result(let s, let d): 2.2 + Double(s.count + (d?.count ?? 0)) / 30
        case .answer(let s): 4 + Double(s.count) / 18
        case .copied: 1.6
        case .done: 0.9
        case .stopped: 1.5
        case .error(let s), .noTool(let s): 2.5 + Double(s.count) / 30
        case .hidden: 3.5
        case .needsAction: 10
        case .limit: 5
        case .setup(let step, _, _): step == .allSet ? 12 : nil
        case .question: 60
        case .rate, .sorry: 12
        }
    }

    /// As in the prototype: a result shrinks into a check before it leaves.
    var next: Job.State? {
        switch self {
        case .result, .copied: .done
        default: nil
        }
    }

    var isOver: Bool {
        if case .question = self { return false }
        return life != nil
    }
}

/// Listens, starts jobs (several can run at once) and holds what the overlay and the menu show.
@MainActor @Observable
final class Jobs {
    var list: [Job] = [] { didSet { emptiedAt = list.isEmpty ? Date() : nil } }
    var hovered: UUID?
    private(set) var box = Toolbox(tools: [], apps: [])
    private(set) var setupProblem: String?
    @ObservationIgnored var changed: () -> Void = {}
    /// Where each pill is, for the pointer.
    @ObservationIgnored var frames: [UUID: CGRect] = [:]
    @ObservationIgnored private(set) var emptiedAt: Date?
    @ObservationIgnored private let started = Date()
    /// The last request, for Report a Problem.
    @ObservationIgnored private(set) var last = Report()
    /// How many requests since the user was last asked how it's going.
    @ObservationIgnored private var unrated: [String] = []
    /// What the card on screen is about.
    @ObservationIgnored private var judged: [String] = []

    /// Nothing on screen, nobody talking, and it's been like that for a while.
    func isQuiet(for time: TimeInterval) -> Bool {
        list.isEmpty && listener == nil && setupJob == nil && !removing && !preparing && Date().timeIntervalSince(emptiedAt ?? started) > time
    }

    /// The card on screen during the first run. Its job also carries the practice request.
    @ObservationIgnored var setupJob: Job?
    @ObservationIgnored private(set) var path = ""
    @ObservationIgnored private var preparing = false
    @ObservationIgnored private var removing = false
    @ObservationIgnored private var locale: Locale?
    @ObservationIgnored private var preparedFor: Locale?
    @ObservationIgnored private var format: AVAudioFormat?
    @ObservationIgnored private var listener: Listener?
    @ObservationIgnored private let whisper = Whisper()
    @ObservationIgnored private var current: Job?
    @ObservationIgnored private let talk = Conversation()

    let settings = Settings()
    /// Held to talk, and tapped to say yes.
    private(set) var talkKey = Settings().talkKey
    @ObservationIgnored var keyChanged: (TalkKey) -> Void = { _ in }

    func use(_ key: TalkKey) {
        settings.setTalkKey(key)
        talkKey = key
        keyChanged(key)
    }

    /// Newest first. Several running jobs share one pill (+2) until the pointer is on it.
    var visible: [(job: Job, others: Int)] {
        let running = list.filter { $0.state.isRunning }
        let newest = running.last
        let open = running.contains { $0.id == hovered }
        return list.reversed().compactMap { job in
            guard running.count > 1, !open, job.state.isRunning else { return (job, 0) }
            return job === newest ? (job, running.count - 1) : nil
        }
    }

    // MARK: The model

    var provider: Provider { settings.provider(in: path) }
    /// What each CLI said it has. Until it has been asked, the ones Ditto knows.
    @ObservationIgnored private var listed: [Provider: [Provider.Model]] = [:]
    func models(of provider: Provider) -> [Provider.Model] { listed[provider] ?? provider.knownModels }

    func findModels() async {
        for provider in Provider.allCases where provider.binary(in: path) != nil { listed[provider] = await provider.models(path: path) }
    }

    /// Picked in the menu. A CLI that isn't installed only shows where to get it.
    func pick(_ provider: Provider, model: String? = nil, effort: String? = nil) async {
        await findPath()
        let account = await provider.account(path: path)
        guard account != .missing else { show(.needsAction(.install(provider))); return }
        settings.use(provider)
        settings.set(models(of: provider).first { $0.id == model }, effort: effort, for: provider)
        guard account == .ready else { show(.needsAction(.signIn(provider))); return }
        let id = settings.model(for: provider) ?? provider.cheapest
        let name = models(of: provider).first { $0.id == id }?.name ?? id
        show(.result("Now using \(name)", detail: "\(settings.effort(for: provider) ?? Provider.lowest) effort"))
    }

    // MARK: Changes from outside

    @ObservationIgnored var lookForUpdate: () async -> Void = {}

    /// `ditto-cli` changed something, in a terminal or because a request asked for it.
    func heard(_ news: Settings.News) async {
        switch news {
        case .changed:
            if settings.talkKey != talkKey { use(settings.talkKey) }
            if settings.locale != preparedFor { await setUpSpeech() }
        case .forget: talk.clear()
        case .askToRemoveAll: await removeAllData()
        case .update: await lookForUpdate()
        case .rate: askForRating()
        }
    }

    // MARK: Tools

    /// Picked in the menu: installs it if needed, and sets it up again.
    func setUp(_ tool: Trusted) {
        lookAgain()
        let job = show(.working("Getting \(tool.name) ready"))
        let runner = Runner(box: box, shell: Shell(path: path))
        job.task = Task { [weak self] in
            let outcome = await runner.setUp(tool, onEvent: { [weak self] in await self?.heard($0, from: job) },
                                             ask: { [weak self] in await self?.ask(job, $0, $1) ?? .no },
                                             card: { [weak self] in await self?.card(job, $0, $1) ?? .notNow })
            self?.end(job, outcome)
        }
    }

    /// Opens GitHub's form, filled in. The user reads it there and sends it, or doesn't.
    func suggest(_ name: String) {
        let job = show(.working("Looking up \(name)"))
        job.task = Task { [weak self] in
            do {
                let suggestion = try await Suggestion.of(name, shell: Shell(path: self?.path ?? "", timeout: 40))
                guard let self, !Task.isCancelled else { return }
                let what = suggestion.entry == nil ? "Its name and \(suggestion.website)" : "Its name, website and your entry for it"
                guard await job.ask(.confirm(question: "Suggest \(suggestion.name) for everyone?", details: "\(what) go into a form on GitHub. It’s only public once you send it there.")) == .yes else { return self.remove(job) }
                if suggestion.isTooLong, let entry = suggestion.entry {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry, forType: .string)
                }
                NSWorkspace.shared.open(suggestion.form)
                job.state = .result("Filled in the form", detail: suggestion.isTooLong ? "Paste your entry into it: ⌘V" : "Send it on GitHub if it looks right")
            } catch is CancellationError {} catch { job.state = .error(error.localizedDescription) }
        }
    }

    private func card(_ job: Job, _ card: Onboarding.Card, _ met: @Sendable () async -> Bool) async -> Onboarding.Press {
        guard !Task.isCancelled else { return .notNow }
        job.state = .tool(card)
        let pressed = await job.press(orUntil: met)
        guard !Task.isCancelled else { return .notNow }
        switch pressed {
        case .next: return .button
        case .pick(let id): return .chose(id)
        case nil:
            // Finished in another app: say so before going on.
            job.state = .processing
            return .met
        default: return .notNow
        }
    }

    // MARK: Ratings

    /// The card goes by itself, and never comes up while something is going on.
    func askForRating() {
        guard setupJob == nil, !list.contains(where: \.state.isRating) else { return }
        (judged, unrated, settings.askedToRate) = (unrated, [], Date())
        show(.rate)
    }

    private func rated(_ job: Job, _ rating: Ratings.Rating) {
        let provider = provider
        Ratings().add(.init(rating: rating, model: settings.model(for: provider) ?? provider.cheapest))
        // Whatever went wrong, the next one doesn't start from it.
        job.state = rating == .bad ? .sorry(forgot: Recipes().forget(judged, wrong: true)) : .result("Thanks", detail: nil)
    }

    // MARK: Setting up

    func setUp() async {
        await findTools()
        await setUpSpeech()
        Task { await findModels() }
    }

    func findPath() async { path = await Shell.loginPath() }

    func findTools() async {
        await findPath()
        box = await Task.detached { [path] in Toolbox.scan(path: path) }.value
    }

    /// Takes about 20 ms, so it's done whenever it matters and never has to be asked for.
    func lookAgain() { box = Toolbox.scan(path: path) }

    /// A download shows on `card` if there is one, and on a pill of its own otherwise.
    func setUpSpeech(on card: Job? = nil) async {
        guard !preparing else { return }
        preparing = true
        defer { preparing = false }
        locale = nil
        setupProblem = "Still getting ready"
        let wanted = settings.locale
        preparedFor = wanted
        let name = wanted.language.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) } ?? wanted.identifier
        var watch: Task<Void, Never>?
        var download: Job?
        defer {
            watch?.cancel()
            if let download { remove(download) }
        }
        do {
            let ready = try await SpeechText.prepare(wanted, onDownload: { progress in
                await MainActor.run {
                    let job = card ?? self.show(.downloading("Getting \(name) ready", 0))
                    if card == nil { download = job }
                    watch = Task {
                        while !Task.isCancelled {
                            job.state = .downloading("Getting \(name) ready", progress.fractionCompleted)
                            try? await Task.sleep(for: .seconds(0.3))
                        }
                    }
                }
            })
            format = await Listener.format(for: ready)
            locale = ready
            setupProblem = nil
        } catch {
            setupProblem = error.localizedDescription
        }
    }

    // MARK: Talking

    func startListening() {
        guard listener == nil else { return }
        // During setup the key does nothing until the card asks for it.
        if let setupJob, setupJob.home == nil { return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            Task { _ = await AVCaptureDevice.requestAccess(for: .audio) }
            return
        default: show(.needsAction(.microphone)); return
        }
        // Talking comes first.
        for card in list where card.state.isRating { remove(card) }
        guard let locale, let format else {
            show(.error(setupProblem ?? "Still getting ready"))
            Task { await setUpSpeech() }  // does nothing if it's still at it
            return
        }
        // While Ditto waits for an answer, what's said is that answer.
        let asking = list.first { $0.isWaiting }
        let practice = setupJob.flatMap { card in
            if case .setup = card.state { return card }
            return card.state.isOver ? card : nil
        }
        let job = asking ?? practice ?? Job(.listening)
        (job.settled, job.guess, job.said, job.level, job.front) = ("", "", "", 0, nil)
        job.tab = runner.tab(front: front.app)
        let place = settings.whisper(in: path)
        let listener = Listener(locale: locale, whisper: place == nil ? nil : whisper, names: Names().worthHearing(in: box)) { [weak self, weak job] words in
            guard let self, let job, asking == nil else { return false }
            return await begin(job, words)
        }
        do {
            try listener.start(format: format, onLevel: { [weak job] level in
                Task { @MainActor in
                    guard let job else { return }
                    job.level = max(level, job.level * 0.82)
                }
            }, onPartial: { [weak job] settled, guess in
                Task { @MainActor in
                    guard let job, job.state == .listening || job.state == .transcribing else { return }
                    (job.settled, job.guess) = (settled, guess)
                    if !(settled + guess).isEmpty { job.state = .transcribing }
                }
            })
        } catch {
            show(.error(error.localizedDescription))
            return
        }
        // It loads while the user talks.
        if let place { whisper.wake(place) }
        if asking == nil {
            // Started now, so the CLI is ready by the time the user stops talking. After the microphone,
            // so the first word isn't lost.
            lookAgain()
            let provider = provider
            do {
                (job.session, job.provider, job.need, job.request) = (HeadStart(try newSession(provider)), provider, nil, "")
            } catch {
                listener.cancel()
                show(Self.state(for: error.localizedDescription, from: provider))
                return
            }
        }
        self.listener = listener
        current = job
        if asking != nil { job.asked = (job.state, job.since) }
        if list.contains(where: { $0 === job }) { job.state = .listening } else { list.append(job) }
        changed()
    }

    func stopListening() {
        guard let listener, let job = current else { return }
        self.listener = nil
        current = nil
        // Remembered now, so it's still the right one after the user has moved on.
        job.front = front
        job.said = (job.settled + job.guess).trimmingCharacters(in: .whitespaces)
        job.state = .processing
        if let asked = job.asked {
            Task { [weak self] in
                let text = (try? await listener.finish()) ?? ""
                if text.isEmpty {
                    job.askAgain()
                    self?.show(.error("Didn’t catch that. Try again."))
                } else if case .question = asked.state { job.reply(.said(text)) } else { job.reply(Answer(spoken: text)) }
            }
            return
        }
        job.task = Task { [weak self] in
            let text = (try? await listener.finish()) ?? ""
            guard !text.isEmpty else {
                job.session?.close()
                self?.finish(job, .error("Didn’t catch that. Try again."))
                return
            }
            (job.request, job.said) = (text, text)
            await self?.run(job)
        }
    }

    func cancelListening() {
        listener?.cancel()
        listener = nil
        guard let job = current else { return }
        current = nil
        if job.asked != nil { job.askAgain(); return }
        job.session?.close()
        leave(job)
    }

    // MARK: Doing

    private var runner: Runner {
        var runner = Runner(box: box, shell: Shell(path: path), talk: talk)
        let provider = provider, model = settings.model(for: provider), effort = settings.effort(for: provider)
        runner.judging = { [path] in try ModelSession(provider, path: path, model: model, effort: effort, system: Judge.system) }
        return runner
    }

    private func newSession(_ provider: Provider) throws -> ModelSession {
        try ModelSession(provider, path: path, model: settings.model(for: provider), effort: settings.effort(for: provider), system: Prompt.system(box))
    }

    private var front: (app: String?, window: Window?) { (NSWorkspace.shared.frontmostApplication?.localizedName, Window.front()) }

    /// The key may still be down, or Whisper listening. The model can start on these words, unless Ditto knows them well enough to go
    /// ahead without it. Nothing it says is done before the words are final and the same.
    private func begin(_ job: Job, _ text: String) async -> Bool {
        if let isSure = runner.isSure(text) { return isSure }
        guard job.provider == .claude else { return false }
        let (app, window) = job.front ?? front
        let opening = await runner.opening(text, frontApp: app, window: window, tab: job.tab)
        // More was said in the meantime.
        if !Task.isCancelled { job.session?.begin(opening) { try newSession(job.provider) } }
        return false
    }

    private func run(_ job: Job) async {
        guard let session = job.session else { return }
        let provider = job.provider
        (job.report.provider, job.report.model) = (provider.name, settings.model(for: provider) ?? provider.cheapest)
        (job.report.effort, job.report.language) = (settings.effort(for: provider) ?? Provider.lowest, settings.localeName + (settings.whisper(in: path) == nil ? "" : " with Whisper"))
        let outcome = await runner.run(job.request, session: session, frontApp: job.front?.app, window: job.front?.window, tab: job.tab, onEvent: { [weak self] event in
            await self?.heard(event, from: job)
        }, ask: { [weak self] question, command in
            await self?.ask(job, question, command) ?? .no
        }, card: { [weak self] in await self?.card(job, $0, $1) ?? .notNow })
        session.close()
        end(job, outcome)
    }

    private func end(_ job: Job, _ outcome: Runner.Outcome) {
        // The words are on the other one's pill now.
        if outcome == .passedOn { leave(job); return }
        job.report.end = switch outcome {
        case .done, .answer: .fine
        case .cant, .missing, .hidden: .cant
        case .declined, .unanswered, .passedOn: .declined
        case .failed(let why): .failed(why)
        }
        last = job.report
        if job.home == nil, !job.request.isEmpty, job.report.end != .declined { unrated.append(job.request) }
        switch outcome {
        case .done, .answer: if job.home != nil { job.home = .allSet }
        default: break
        }
        switch outcome {
        case .done(let s):
            let (what, detail) = Reply.parts(s)
            finish(job, what == "Done" ? .done : .result(what, detail: detail))
        case .answer(let s): finish(job, .answer(s))
        case .cant(let s): finish(job, job.need.map(Job.State.needsAction) ?? .noTool(s))
        case .hidden(let what): finish(job, .hidden(what))
        case .missing(let tool): finish(job, .needsAction(.get(tool)))
        case .declined, .unanswered, .passedOn: leave(job)
        case .failed(let s): finish(job, job.need.map(Job.State.needsAction) ?? Self.state(for: s, from: job.provider))
        }
    }

    private func heard(_ event: Runner.Event, from job: Job) {
        switch event {
        case .status(let s): if !job.state.isOver { (job.state, job.said) = (.working(s), "") }
        case .output(let out):
            job.report.ended(out.code)
            job.need = Blocked(out).map(Need.init) ?? (out.ok ? nil : job.need)
        case .looking(let app): if !job.state.isOver { (job.state, job.said) = (.looking(app), "") }
        case .command(let command): job.report.ran(command)
        case .refused: break
        case .another(let words): start(words)
        case .told(let words, let isAnswer):
            if isAnswer { job.reply(.said(words)); return }
            guard !job.state.isOver else { return }
            (job.state, job.said) = (.processing, words)
            // Of several that are at work, this is the one to show now.
            if let i = list.firstIndex(where: { $0 === job }), i < list.count - 1 { list.append(list.remove(at: i)) }
        case .stop: act(job, .stop)
        }
    }

    /// Something else that was said while a question waited. It gets a pill of its own, and the question stays.
    private func start(_ request: String) {
        lookAgain()
        let provider = provider, front = front
        do {
            let session = HeadStart(try newSession(provider))
            let job = show(.processing)
            (job.session, job.provider, job.request, job.said, job.front) = (session, provider, request, request, front)
            job.tab = runner.tab(front: front.app)
            job.task = Task { [weak self] in await self?.run(job) }
        } catch { show(Self.state(for: error.localizedDescription, from: provider)) }
    }

    private func ask(_ job: Job, _ question: String, _ command: String?) async -> Answer {
        guard !Task.isCancelled else { return .no }
        guard let command else { return await job.ask(.question(question)) }
        let (short, details) = Reply.parts(question)
        // What will happen is always spelled out: in the model's words, or the command itself.
        return await job.ask(.confirm(question: short, details: details ?? command))
    }

    private func finish(_ job: Job, _ state: Job.State) {
        guard !job.state.isOver else { return }
        job.state = state
        if job.home == nil, !state.words.isEmpty { shown = (state, Date()) }
    }

    /// What the last request came to, for a tap that brings it back.
    @ObservationIgnored private var shown: (state: Job.State, at: Date)?

    /// What went wrong, as a state the user can act on.
    static func state(for problem: String, from provider: Provider) -> Job.State {
        let p = problem.lowercased()
        if p.contains("limit") || p.contains("quota") {
            let back = problem.firstMatch(of: /(?:[Rr]esets?|try again)\s+(?:at\s+)?([^·|()\n]+)/).map { match in
                let when = match.1.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
                return (when.first?.isNumber == true ? "back at " : "back ") + when
            }
            return .limit(of: provider.name, back: back)
        }
        if p.contains("isn't installed") { return .needsAction(.install(provider)) }
        if ["/login", "not logged in", "authenticat", "oauth", "unauthorized", "codex login", "sign in again"].contains(where: p.contains) {
            return .needsAction(.signIn(provider))
        }
        return .error(problem)
    }

    // MARK: What the user does

    func act(_ job: Job, _ action: Job.Action) {
        switch action {
        case .yes: job.reply(.yes)
        case .no:
            switch job.state {
            case .tool: job.pressed = action
            case .rate:
                settings.asksToRate = false
                job.state = .result("Ditto won’t ask again", detail: nil)
            case .sorry: leave(job)
            default: job.reply(.no)
            }
        case .stop:
            job.task?.cancel()
            job.session?.close()
            finish(job, .stopped)
        case .copy:
            guard case .answer(let text) = job.state else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            job.state = .copied
        case .open(let url):
            if let url { NSWorkspace.shared.open(url) }
            leave(job)
        case .next where job.state.isRating: act(job, .open(last.form))
        case .pick(let id) where job.state == .rate: if let rating = Ratings.Rating(rawValue: id) { rated(job, rating) }
        case .next, .pick: job.pressed = action
        }
    }

    /// A tap of the key: yes to the question that has waited longest, once it's been up long enough to
    /// read. On a card with one button it presses that.
    func tapped() {
        func read(_ job: Job) -> Bool { Date().timeIntervalSince(job.since) > 0.7 }
        if let asking = list.first(where: { if case .confirm = $0.state { true } else { false } }) {
            if read(asking) { asking.reply(.yes) }
            return
        }
        if list.isEmpty, setupJob == nil, let last = shown, Date().timeIntervalSince(last.at) < 600 {
            show(last.state)
        } else if let card = list.first(where: \.hasOneButton) {
            if read(card) { act(card, .next) }
        } else if let job = list.last, case .needsAction(let need) = job.state, read(job) { act(job, .open(need.url)) }
    }

    /// The card that's asking for a choice.
    private var choosing: Job? { list.first { !$0.choices(talkKey).isEmpty } }
    var choiceKeys: [ModifierKey] { choosing.map { $0.chosen == nil ? $0.choices(talkKey).map(\.key) : [] } ?? [] }
    func holding(_ index: Int?) { list.forEach { $0.holding = nil }; choosing?.holding = index }

    func chose(_ index: Int) {
        guard let job = choosing, job.chosen == nil else { return }
        let choices = job.choices(talkKey), state = job.state
        guard choices.indices.contains(index) else { return }
        (job.holding, job.chosen) = (nil, index)
        // The key turns white, long enough to be seen.
        Task {
            try? await Task.sleep(for: .seconds(0.35))
            job.chosen = nil
            if job.state == state { act(job, .pick(choices[index].id)) }
        }
    }

    /// Moves finished pills along. Called often while the overlay is up; the pointer holds a pill in place.
    func advance(now: Date = Date()) {
        let wasBusy = !list.isEmpty
        for job in list {
            guard let life = job.state.life else { continue }
            if job.id == hovered || job.holding != nil || job.chosen != nil { job.since = max(job.since, now.addingTimeInterval(-max(life - 1, 0))) }
            guard now.timeIntervalSince(job.since) > life else { continue }
            // No answer came. The request ends by itself and takes the pill with it.
            if case .question = job.state { job.reply(.no); continue }
            if let next = job.state.next { job.state = next } else { leave(job) }
        }
        // The last pill has just left: the moment the user has seen how it went.
        if wasBusy, list.isEmpty, listener == nil, !removing, settings.asksToRate, Ratings.isDue(after: unrated.count, last: settings.askedToRate, now: now) { askForRating() }
    }

    /// Off the screen, or back to the setup card it came from.
    private func leave(_ job: Job) {
        if let home = job.home, job.state != home { job.state = home } else { remove(job) }
    }

    func remove(_ job: Job) {
        list.removeAll { $0.id == job.id }
        frames[job.id] = nil
        if hovered == job.id { hovered = nil }
        changed()
    }

    @discardableResult
    func show(_ state: Job.State) -> Job {
        let job = Job(state)
        list.append(job)
        changed()
        return job
    }

    /// Asks first, in the overlay. Then Ditto is as it was before the first run.
    func removeAllData() async {
        guard !removing, setupJob == nil else { return }
        removing = true
        defer { removing = false }
        let question = Job.State.confirm(question: "Remove all of Ditto’s data?", details:
            "Deletes its saved commands and settings, and forgets what you said. Your own tools and notes in ~/.ditto go to the Trash.")
        let job = show(question)
        guard await job.ask(question) == .yes else { remove(job); return }
        cancelListening()
        for other in list where other !== job {
            other.reply(.no)
            other.task?.cancel()
            other.session?.close()
            remove(other)
        }
        talk.clear()
        shown = nil
        do { try Toolbox.removeAll() } catch {
            job.state = .error("Couldn’t remove it all: \(error.localizedDescription)")
            return
        }
        settings.removeAll()
        job.state = .result("All data removed", detail: nil)
        lookAgain()
        await setUpSpeech()  // back to this Mac's language
    }

    func stopEverything() {
        cancelListening()
        for job in list {
            job.reply(.no)
            job.task?.cancel()
            job.session?.close()
        }
    }
}
