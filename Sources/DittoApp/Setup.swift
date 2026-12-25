import AppKit
import AVFoundation
import DittoCore
import Speech
import SwiftUI

/// The first run, in the overlay itself: one card at a time, only the steps this Mac still needs.
/// The last one is a real request, spoken with the real key.
@MainActor
struct Setup {
    /// The steps of the Figma component "Ditto Onboarding", one for one.
    enum Step: Equatable {
        /// Meet Ditto, by holding the key to talk with.
        case welcome
        case microphone, microphoneOff
        case chooseAI([Provider])
        /// Its installer is running in Terminal.
        case getAI(Provider)
        case signIn(Provider)
        case language([Language])
        case tryIt(String)
        case allSet
    }

    struct Language: Equatable {
        var id: String
        /// In the language itself: "Español".
        var name: String
    }

    let jobs: Jobs
    let job: Job
    private var at = 0
    private var of = 0

    static func run(_ jobs: Jobs) async {
        let job = jobs.show(.setup(.welcome, at: 0, of: 0))
        jobs.setupJob = job
        var setup = Setup(jobs: jobs, job: job)
        await setup.run()
        jobs.setupJob = nil
    }

    private init(jobs: Jobs, job: Job) { (self.jobs, self.job) = (jobs, job) }

    private mutating func run() async {
        // Looked up while the welcome is being read.
        async let found: Void = jobs.findTools()
        async let spoken = Self.languages()
        if case .pick(let key) = await press(), let key = TalkKey(rawValue: key) { jobs.use(key) }
        await found
        let languages = await spoken
        let ready = await Provider.firstReady(path: jobs.path)
        let hears = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        of = (ready == nil ? 1 : 0) + (hears ? 0 : 1) + (languages.count > 1 ? 1 : 0) + 1

        if let ready { jobs.settings.use(ready) } else { await model() }
        if !hears { await microphone() }
        if languages.count > 1 {
            show(.language(languages))
            if case .pick(let id) = await press() { jobs.settings.setLocale(id) }
        }
        await jobs.setUpSpeech(on: job)
        at = of - 1
        await tryIt()
    }

    /// Either CLI will do. Without one the user says which they have a plan for, and its own installer
    /// runs in Terminal; with one, it's only signing in.
    private mutating func model() async {
        var ready: Provider?, wanted: Provider?
        while ready == nil {
            let installed = Provider.offered.first { $0.binary(in: jobs.path) != nil }
            show(installed.map(Step.signIn) ?? wanted.map(Step.getAI) ?? .chooseAI(Provider.offered))
            let pressed = await press(orUntil: {
                await jobs.findPath()
                ready = await Provider.firstReady(path: jobs.path)
                return ready != nil || Provider.offered.first { $0.binary(in: jobs.path) != nil } != installed
            })
            switch pressed {
            case .pick(let id): wanted = Provider(rawValue: id)
            case nil: continue
            default: break
            }
            // Installing goes on to sign in by itself, so nothing more opens while that's happening.
            if let url = installed?.signInScript() ?? wanted?.installScript() { NSWorkspace.shared.open(url) }
        }
        if let ready { jobs.settings.use(ready) }
        at += 1
    }

    private mutating func microphone() async {
        while true {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                at += 1
                return
            case .notDetermined:
                show(.microphone)
                await press()
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            default:
                show(.microphoneOff)
                let pressed = await press(orUntil: { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized })
                if pressed != nil, let url = Need.microphone.url { NSWorkspace.shared.open(url) }
            }
        }
    }

    private func tryIt() async {
        // From here the key works. The card turns into the pill, and comes back if it didn't go well.
        let card = Job.State.setup(.tryIt(Self.phrase(for: jobs.settings.locale)), at: at, of: of)
        (job.home, job.state) = (card, card)
        await press(orUntil: { job.isAllSet })
        jobs.settings.isSetUp = true
        Task { await jobs.findModels() }
        if !job.isAllSet { (job.home, job.state) = (.allSet, .allSet) }
        await press(orUntil: { !jobs.list.contains { $0 === job } })
        jobs.remove(job)
    }

    private func show(_ step: Step) { job.state = .setup(step, at: at, of: of) }

    @discardableResult
    private func press(orUntil met: @MainActor () async -> Bool = { false }) async -> Job.Action? { await job.press(orUntil: met) }

    /// The user's own languages, as far as macOS can hear them.
    private static func languages() async -> [Language] {
        var found: [Language] = []
        for id in Locale.preferredLanguages {
            let locale = Locale(identifier: id)
            guard let code = locale.language.languageCode?.identifier, found.count < 3,
                  let name = Locale(identifier: code).localizedString(forLanguageCode: code)?.localizedCapitalized,
                  !found.contains(where: { $0.name == name }),
                  await SpeechTranscriber.supportedLocale(equivalentTo: locale) != nil else { continue }
            found.append(Language(id: id, name: name))
        }
        return found
    }

    /// Something every Mac can answer, that changes nothing and needs no permission.
    static func phrase(for locale: Locale) -> String {
        switch locale.language.languageCode?.identifier {
        case "es": "¿Cuánto espacio me queda?"
        case "pt": "Quanto espaço me resta?"
        case "fr": "Combien d’espace me reste-t-il ?"
        case "de": "Wie viel Speicherplatz habe ich noch?"
        case "it": "Quanto spazio mi resta?"
        default: "How much space do I have left?"
        }
    }
}

extension Job.State {
    static let allSet = Job.State.setup(.allSet, at: 0, of: 0)
}

extension Setup.Step {
    var title: String {
        switch self {
        case .welcome: "Meet Ditto"
        case .chooseAI: "Which one do you use?"
        case .getAI: "Finish in Terminal"
        case .signIn(let provider): "Sign in to \(provider.name)"
        case .microphone: "Let Ditto hear you"
        case .microphoneOff: "Ditto can’t hear you"
        case .language: "Which language will you speak?"
        case .tryIt(let phrase): "“\(phrase)”"
        case .allSet: "That’s all there is to it"
        }
    }

    func line(_ key: TalkKey) -> String {
        switch self {
        case .welcome: "Hold the key you want to talk with."
        case .chooseAI: "Hold its key. It works on your own plan."
        case .getAI(let provider): "It installs \(provider.product), then your\nbrowser opens so you can sign in."
        case .signIn: "Terminal opens, then your browser."
        case .microphone: "Only while you hold the key.\nAudio stays on this Mac."
        case .microphoneOff: "Turn it on under Microphone in Settings."
        case .language: "Hold its key. The menu bar can change it."
        case .tryIt: ""
        case .allSet: "Hold \(key.name) in any app, any time."
        }
    }

    /// nil = there's something to choose, or to say.
    var button: String? {
        switch self {
        case .welcome, .chooseAI, .language, .tryIt: nil
        case .getAI: "Open It Again"
        case .signIn: "Sign In"
        case .microphone: "Allow Microphone"
        case .microphoneOff: "Open Settings"
        case .allSet: "Done"
        }
    }
}

/// A setup step: the pill, grown into a small card.
struct SetupCard: View {
    let step: Setup.Step
    let at: Int
    let of: Int
    let choices: ChoiceRow
    let act: (Job.Action) -> Void
    @Environment(\.talkKey) private var key

    var body: some View {
        Card(id: step.title) {
            switch step {
            case .welcome: PixelO().fill(.white).frame(width: 24, height: 24).accessibilityHidden(true).transition(JobPill.swap)
            case .allSet: Icon(name: .check, size: 22, opacity: 1, draws: true).transition(JobPill.swap)
            default: if of > 1 { Dots(at: at, of: of) }
            }
        } words: {
            if case .tryIt = step {
                VStack(spacing: Design.pt(8)) {
                    HStack(spacing: Design.pt(8)) { Text("Hold"); KeyChip(label: key.name); Text("and say") }.font(Design.text)
                    Text(step.title).font(Design.strong).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            } else { CardWords(title: step.title, line: step.line(key)) }
        } buttons: {
            if case .tryIt = step { QuietButton(label: "Skip") { act(.next) } }
            else if let button = step.button { SolidButton(label: button, key: key.symbol) { act(.next) } }
            else { choices }
        }
    }
}

/// A card's choices as keys. Holding one fills it; a click works too.
struct ChoiceRow: View {
    let choices: [Job.Choice]
    let holding: Int?
    let chosen: Int?
    let act: (Job.Action) -> Void
    @Environment(\.still) private var still

    var body: some View {
        ForEach(Array(choices.enumerated()), id: \.element.id) { i, choice in
            let isDown = holding == i, isChosen = chosen == i, ink = isChosen ? Design.charcoal : Color.white
            Button { act(.pick(choice.id)) } label: {
                VStack(spacing: Design.pt(3)) {
                    Text(choice.title).font(Design.strong).foregroundStyle(ink)
                    Text(choice.key.label).font(Design.small).foregroundStyle(ink.opacity(Design.dim))
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: Design.pt(56))
                .background {
                    GeometryReader { box in
                        Rectangle().fill(.white.opacity(0.1))
                        Rectangle().fill(.white.opacity(0.28)).frame(width: box.size.width * (still && isDown ? 0.62 : isDown ? 1 : 0))
                            .animation(isDown ? .linear(duration: ChoiceKeys.time) : .easeOut(duration: 0.2), value: isDown)
                        Rectangle().fill(.white).opacity(isChosen ? 1 : 0).animation(.easeOut(duration: 0.12), value: isChosen)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Design.pt(12)))
                .contentShape(Rectangle())
            }
            .buttonStyle(Pressed())
            .accessibilityLabel(choice.title).accessibilityHint("Or hold \(choice.key.label)")
        }
    }
}

extension Onboarding.Card {
    var title: String {
        switch self {
        case .choice(let title, _, _), .step(let title, _, _, _, _, _): title
        case .look(let app, _): "Let Ditto look at \(app)?"
        }
    }
}

/// Setting up a tool, or letting Ditto look at a window: the Figma component's "Tool Choice", "Tool Step", "Look Choice" and "Look Permission".
struct ToolCard: View {
    let card: Onboarding.Card
    let choices: ChoiceRow
    let act: (Job.Action) -> Void
    @Environment(\.talkKey) private var key

    var body: some View {
        Card(id: card.title) {
            if case .step(_, _, _, let at, let of, _) = card, of > 1 { Dots(at: at, of: of) }
            if case .look = card { Eye(size: 24).transition(JobPill.swap) }
        } words: {
            switch card {
            case .choice(let title, _, _): CardWords(title: title, line: "Hold its key. The menu bar can change it.")
            case .look(_, let to): CardWords(title: card.title, line: "One picture of this window goes to \(to).")
            case .step(let title, let line, _, _, _, let note):
                VStack(spacing: Design.pt(12)) {
                    CardWords(title: title, line: line)
                    if let note {
                        Text(note).font(Design.fine).foregroundStyle(.white.opacity(Design.dim)).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } buttons: {
            switch card {
            case .choice, .look: choices
            case .step(_, _, let button, _, _, _): SolidButton(label: button, key: key.symbol) { act(.next) }
            }
        } below: { QuietButton(label: "Not now") { act(.no) } }
    }
}

/// The Figma component's "Rate Session" and "Rate Bad".
struct RatingCard: View {
    let state: Job.State
    let choices: ChoiceRow
    let act: (Job.Action) -> Void
    @Environment(\.talkKey) private var key

    var body: some View {
        Card(id: state.words) {
            if state == .rate { PixelO().fill(.white).frame(width: 24, height: 24).accessibilityHidden(true).transition(JobPill.swap) }
        } words: {
            if state == .rate { Text(state.words).font(Design.strong).foregroundStyle(.white) } else { CardWords(title: state.words, line: state == .sorry(forgot: true)
                ? "Ditto forgot how it did your last requests.\nWant to tell its makers what went wrong? A form\nopens on GitHub, and you decide what goes in it."
                : "Want to tell its makers what went wrong? A form\nopens on GitHub, and you decide what goes in it.") }
        } buttons: {
            if state == .rate { choices } else { SolidButton(label: "Report It", key: key.symbol) { act(.next) } }
        } below: { QuietButton(label: state == .rate ? "Don’t ask again" : "Not now") { act(.no) } }
    }
}

// MARK: What the cards are made of

private struct Card<Top: View, Words: View, Buttons: View, Below: View>: View {
    let id: String
    @ViewBuilder let top: Top
    @ViewBuilder let words: Words
    @ViewBuilder let buttons: Buttons
    @ViewBuilder var below: Below

    var body: some View {
        VStack(spacing: Design.pt(12)) {
            VStack(spacing: Design.pt(10)) {
                top
                words.id(id).transition(JobPill.swap)
            }
            HStack(spacing: Design.pt(6)) { buttons }.id(id).transition(JobPill.swap)
            below
        }
        .padding(.top, Design.pt(16)).padding(.bottom, Design.pt(14)).padding(.horizontal, Design.pt(16))
        .frame(width: Design.card)
    }
}

extension Card where Below == EmptyView {
    init(id: String, @ViewBuilder top: () -> Top, @ViewBuilder words: () -> Words, @ViewBuilder buttons: () -> Buttons) {
        self.init(id: id, top: top, words: words, buttons: buttons, below: { EmptyView() })
    }
}

private struct CardWords: View {
    let title: String
    let line: String
    var body: some View {
        VStack(spacing: Design.pt(3)) {
            Text(title).font(Design.strong).foregroundStyle(.white)
            Text(line).font(Design.small).foregroundStyle(.white.opacity(Design.dim)).multilineTextAlignment(.center)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Dots: View {
    let at: Int
    let of: Int
    var body: some View {
        HStack(spacing: Design.pt(4)) {
            ForEach(0..<of, id: \.self) { i in
                Capsule().fill(.white.opacity(i == at ? 1 : i < at ? 0.6 : 0.2)).frame(width: Design.pt(i == at ? 16 : 5), height: Design.pt(5))
            }
        }
        .accessibilityElement().accessibilityLabel("Step \(at + 1) of \(of)").transition(JobPill.swap)
    }
}

private struct QuietButton: View {
    let label: String
    let act: () -> Void
    var body: some View {
        Button(action: act) {
            Text(label).font(Design.small).foregroundStyle(.white.opacity(Design.dim)).contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(Pressed())
    }
}
