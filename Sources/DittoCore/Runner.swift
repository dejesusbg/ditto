import Foundation

/// One request, start to finish: ask the model for a command, check it, run it, show the model
/// what happened, until it's done.
public struct Runner: Sendable {
    public enum Event: Sendable {
        case status(String)
        case command(String)
        case output(Shell.Output)
        /// Something else the user asked for while a question waited: a request of its own.
        case another(String)
    }

    public enum Outcome: Sendable, Equatable {
        /// Something was done: what, and maybe where ("Made trip.gif | in Downloads").
        case done(String)
        /// The answer to a question.
        case answer(String)
        case cant(String)
        case declined
        /// It asked something and got no answer.
        case unanswered
        case failed(String)
        /// It takes a tool that this Mac has no way to install: the user can get it from its website.
        case missing(Trusted)
    }

    public var box: Toolbox
    public var shell: Shell
    public var recipes: Recipes
    public var setups: SetupStore
    /// Where names that were misheard go.
    public var names = Names()
    /// What came before, shared by all requests.
    public var talk: Conversation
    public var maxSteps = 12
    /// Looks at what this Mac has, again after installing something.
    var scan: @Sendable (_ path: String) -> Toolbox = { Toolbox.scan(path: $0) }
    /// The apps that are open.
    var open: @Sendable () -> [String] = { Toolbox.open() }
    var trash: @Sendable (_ path: String) throws -> Void = { try FileManager.default.trashItem(at: URL(filePath: $0), resultingItemURL: nil) }
    /// Look only: report the first command and run nothing.
    public var planOnly = false

    public init(box: Toolbox, shell: Shell, recipes: Recipes = Recipes(), setups: SetupStore = SetupStore(), talk: Conversation = Conversation()) {
        self.box = box
        self.shell = shell
        self.recipes = recipes
        self.setups = setups
        self.talk = talk
    }

    /// `ask` shows a question and waits. With a command it's a yes-or-no question about running it;
    /// without one it's open, and the user answers in their own words (or not at all: `.no`).
    /// `card` shows one step of setting up a tool.
    public func run(_ request: String, session: any Session, frontApp: String? = nil,
                    onEvent: @escaping @Sendable (Event) async -> Void = { _ in },
                    ask: @escaping @Sendable (_ question: String, _ command: String?) async -> Answer,
                    card: @escaping Onboarding.Show = { _, _ in .notNow }) async -> Outcome {
        let earlier = talk.earlier(), before = earlier == nil ? nil : talk.last
        let turn = talk.start(request), used = Used()
        let user = User(onEvent: { event in
            switch event {
            case .command(let c): talk.add(.ran(c), to: turn); used.ran(c)
            case .output(let out): if out.ok { used.worked() }; talk.add(.printed(out.ok ? out.text : "(it failed) " + out.text), to: turn)
            case .status, .another: break
            }
            await onEvent(event)
        }, ask: { question, command in
            talk.add(.asked(question), to: turn)
            var answer = await ask(question, command)
            // "Skip this song" has nothing to do with the question, so it's done and the question stays.
            while case .said(let words) = answer, Basics.known(words, open: open()) != nil {
                await onEvent(.another(words))
                answer = await ask(question, command)
            }
            switch answer {
            case .yes: talk.add(.heard("yes"), to: turn)
            case .said(let words): talk.add(.heard(words), to: turn)
            case .no: break
            }
            return answer
        }, card: card, changed: { talk.changed($0, by: turn) }, undid: { talk.undid($0, by: turn) })
        // Ditto knows by itself what to take back, so this needs no model and happens at once.
        var tried: Tried?
        if !planOnly, Answer.isUndo(request), let last = talk.toUndo(all: true) { tried = await undo(last.id, last.changes, user: user) }
        let outcome: Outcome = switch tried {
        case .ran(let out): .done(out.text)
        case .over(let outcome): outcome
        case .tell(let words), .said(let words): await work(request, earlier: earlier, before: before, note: words, session: session, frontApp: frontApp, user: user)
        case nil: await work(request, earlier: earlier, before: before, session: session, frontApp: frontApp, user: user)
        }
        switch outcome {
        case .done(let s), .answer(let s):
            talk.add(.answered(s), to: turn)
            if !planOnly, tried == nil { for name in Names.corrected(request, in: used.commands, shown: s) { names.add(name) } }
        case .cant(let s): talk.add(.answered("Can't: " + s), to: turn)
        case .declined: talk.add(.declined, to: turn)
        case .missing(let tool): talk.add(.answered("Can't: \(tool.name) has to be installed by hand"), to: turn)
        case .unanswered: talk.add(.failed("no answer to the question"), to: turn)
        // Stopping closes the session, which can surface as any error.
        case .failed(let s): talk.add(s == "Stopped" || Task.isCancelled ? .stopped : .failed(s), to: turn)
        }
        return outcome
    }

    /// The commands that worked: names in them are spelled right.
    private final class Used: @unchecked Sendable {
        private let lock = NSLock()
        private var last = "", good: [String] = []
        var commands: [String] { lock.withLock { good } }
        func ran(_ command: String) { lock.withLock { last = command } }
        func worked() { lock.withLock { good.append(last) } }
    }

    /// What the user is asked, and how.
    private struct User: Sendable {
        var onEvent: @Sendable (Event) async -> Void
        var ask: @Sendable (_ question: String, _ command: String?) async -> Answer
        var card: Onboarding.Show
        /// What a command did to files.
        var changed: @Sendable (Changes?) -> Void = { _ in }
        var undid: @Sendable (UUID) -> Void = { _ in }
    }

    /// What came of trying to run something.
    private enum Tried {
        case ran(Shell.Output)
        /// Not run, or not done yet: what the model should know.
        case tell(String)
        /// Not run: the user said this instead of yes or no.
        case said(String)
        case over(Outcome)
    }

    private func work(_ request: String, earlier: String?, before: String?, note: String? = nil, session: any Session, frontApp: String?, user: User) async -> Outcome {
        do {
            var box = box
            // "No, not that one": what came before goes to the model again.
            if let before, Recipes.corrects(request) { recipes.doubt(before) }
            // Nothing that sends, makes or changes anything gets here, and it's checked like any other command. The same
            // question twice in a row is for the model too: maybe the answer wasn't right. Skipping two songs is fine.
            let insists = before.map { Recipes.shape($0) == Recipes.shape(request) } ?? false
            if !planOnly, let sure = proven(request), !insists || sure.command.hasPrefix("osascript") {
                var alone = true
                switch try await execute(sure.command, question: nil, box: &box, user: user, standsAlone: &alone) {
                case .over(let outcome): return outcome
                case .ran(let out):
                    if out.ok, let end = ending(sure.say ?? "", sure.command, out, in: box) { return end }
                    recipes.doubt(request)
                case .tell, .said: recipes.doubt(request)
                }
            }
            var pictures: [Picture] = []
            let first = await opening(request, earlier: earlier, frontApp: frontApp)
            var message = first + (note.map { "\n\n" + $0 } ?? ""), told = Set<String>()
            var lastGood: String?
            // A request that needed something said before or after it is no recipe for the next one.
            var standsAlone = earlier == nil || recipes.knows(request)
            var toldToLook = false, hasSeen = false, toldTheRest = false, isAnswer = false
            // The question that got something else than a yes or a no, and what that was.
            var waiting: (question: Reply, said: String)?
            // What the user was asked in words, and answered.
            var answered: [String: String] = [:]
            for step in 0..<maxSteps {
                let text = try await session.ask(message, seeing: pictures)
                if !pictures.isEmpty { hasSeen = true }
                pictures = []
                if step == 0, Reply.isNew(text) { standsAlone = true }
                guard var reply = Reply.parse(text), reply != .apart || waiting != nil else {
                    message = "That wasn't one of the forms. Answer with RUN:, LOOK:, LAST:, ASK:, SAY:, GET: or CANT: on the first line, and any command below it."
                    continue
                }
                if let said = waiting?.said, reply == .apart, isAnswer || Recipes.changes(said) || said.split(separator: " ").count < 3 && Basics.known(said, open: ["Spotify", "Music"]) == nil {
                    // "Yes", "the blue one" or "no, say I'll be late" can't be about something else.
                    message = "That was about your question. They said: \(said)\nGo on with it, and don't ask the same again. If it isn't enough, do what most people would mean, or answer CANT."
                    waiting = nil
                    continue
                }
                isAnswer = false
                if let waiting, reply == .apart {
                    answered = [:]
                    await user.onEvent(.another(waiting.said))
                    reply = waiting.question
                }
                waiting = nil
                // Some models forget that they can.
                if step == 0, reply.givesUp {
                    message = "You can: write the command below RUN, and Ditto runs it on this Mac and shows you what it prints. With LOOK it shows you pictures, PDFs and layers in Figma. If no command could do it, answer CANT."
                    continue
                }
                if step == 0, session.speaksTooSoon, reply.isOnlyWords {
                    message = "Nothing has run yet, so nothing is done and nothing was looked up. If a command can do it or find it out (what's selected, the newest file, the time, what's in a picture), answer with that command, below RUN, LOOK, LAST or ASK. If the request needs no command, or only the user can know, give the same answer again."
                    continue
                }
                if !hasSeen, !planOnly, reply.isBlind {
                    hasSeen = true  // said once
                    message = "You haven't looked yet, and you can. Answer with LOOK: on the first line, and below it a command that prints the path of the file. For a design in Figma that's `figma-cli verify --scale 1 --max 1280`."
                    continue
                }
                switch reply {
                case .say(let words):
                    if Reply.isQuestion(words), !planOnly {
                        if let said = answered[words] {
                            message = "You've asked them that, and they said: \(said)\nDon't ask it again. Do what most people would mean, or answer CANT."
                            continue
                        }
                        let heard: String
                        switch await user.ask(words, nil) {
                        case .said(let own): heard = own
                        case .yes: heard = "yes"
                        case .no: return .unanswered
                        }
                        try Task.checkCancellation()
                        answered[words] = heard
                        // The models that speak too soon also take an address for another request.
                        isAnswer = session.speaksTooSoon
                        message = Prompt.answer(heard, manuals: await self.manuals(for: heard, in: box), canWait: !isAnswer)
                        waiting = (reply, heard)
                        standsAlone = false
                        continue
                    }
                    if let lastGood, standsAlone { recipes.add(.init(request: request, command: lastGood)) }
                    return .answer(words)
                case .cant(let why): return .cant(why)
                case .get(let name):
                    if planOnly { return .done("GET: " + name) }
                    switch try await get(name, box: &box, user: user, standsAlone: &standsAlone) {
                    case .tell(let words): message = words
                    case .said(let words): (message, waiting) = (Prompt.instead(words), (reply, words))
                    case .over(let outcome): return outcome
                    case .ran: break
                    }
                case .run(let status, let command), .look(let status, let command):
                    var looks = false
                    if case .look = reply { looks = true }
                    await user.onEvent(.status(status))
                    let bare = looks ? Sight.bare(command) : nil
                    if looks, !planOnly, command == "clipboard" || bare != nil {
                        await user.onEvent(.command(command))
                        let sight = if let bare { await Sight.at(bare, shell: shell) } else { await Sight.clipboard(shell: shell) }
                        (message, pictures) = (sight.message, sight.pictures)
                        standsAlone = false
                        continue
                    }
                    if planOnly {
                        if let no = refusal(of: command, in: box) { message = await planned(no, command, user); continue }
                        await user.onEvent(.command(command))
                        return .done((looks ? "LOOK: " : "RUN: ") + status + wouldAsk(command, box))
                    }
                    if let name = Self.dictionaryRequest(command) {
                        await user.onEvent(.command(command))
                        message = box.dictionary(of: name)
                        continue
                    }
                    // The notes say more than `--help`, and they're here already.
                    if let tool = asksHow(command, in: box), !first.contains(Prompt.how(tool.commands[0])), told.insert(tool.id).inserted {
                        await user.onEvent(.command(command))
                        message = ready(tool, "is on the trusted list.")
                        continue
                    }
                    switch try await execute(command, question: nil, box: &box, user: user, standsAlone: &standsAlone) {
                    case .tell(let words): message = words
                    case .said(let words): (message, waiting) = (Prompt.instead(words), (reply, words))
                    case .over(let outcome): return outcome
                    case .ran(let out):
                        if out.ok { lastGood = command }
                        message = Prompt.result(out)
                        if looks, out.ok {
                            // What it saw is about these files: the command that found them is no recipe.
                            standsAlone = false
                            let files = Sight.files(in: out.text, folder: shell.folder)
                            let sight = await Sight.at(files, shell: shell)
                            pictures = sight.pictures
                            message += files.isEmpty ? "\n\nNone of that is the path of a file that's there, so there's nothing to see. Print the full path."
                                : "\n\n" + sight.message
                        }
                    }
                case .last(let words, let command), .ask(let words, let command):
                    var question: String?
                    if case .ask = reply { question = words }
                    if planOnly {
                        if let no = refusal(of: command, in: box) { message = await planned(no, command, user); continue }
                        await user.onEvent(.command(command))
                        return .done((question == nil ? "LAST: " : "ASK: ") + words + (question == nil ? wouldAsk(command, box) : ""))
                    }
                    switch try await execute(command, question: question, box: &box, user: user, standsAlone: &standsAlone) {
                    case .tell(let words): message = words
                    case .said(let words): (message, waiting) = (Prompt.instead(words), (reply, words))
                    case .over(let outcome): return outcome
                    case .ran(let out):
                        guard out.ok else { message = Prompt.result(out); continue }
                        // "Text mom and remind me to call her": models forget the rest once there's a yes.
                        if question != nil, !toldTheRest, Prompt.hasParts(request) {
                            (toldTheRest, standsAlone) = (true, false)
                            message = Prompt.result(out) + "\n\nThey said yes, and that part is done: don't do it again. If they asked for anything else, do it now. If not, SAY in at most 6 words what's done."
                            continue
                        }
                        // A command that only looks hasn't done anything: what it printed is the answer, and the
                        // header was written without seeing it.
                        if question == nil, !toldToLook, !out.text.isEmpty, !words.contains("{output}"), guardian(in: box).onlyLooks(command) {
                            (toldToLook, lastGood) = (true, command)
                            message = Prompt.result(out) + "\n\nYou wrote your header before seeing this. If it answers the request, SAY the answer."
                            continue
                        }
                        if standsAlone {
                            let entry = Recipes.Entry(request: request, command: command, say: words)
                            // Without having looked anything up first, and not about what happens to be in front.
                            let again = step == 0 && question == nil && !Recipes.isDated(command, for: request) && isRight(entry, for: request, in: box)
                                && frontApp.map { !command.contains($0) || request.localizedCaseInsensitiveContains($0) } ?? true
                            recipes.add(again ? entry : .init(request: request, command: command))
                        }
                        if question != nil { return .done("Done") }
                        return .done(Self.fill(words, output: out.text))
                    }
                case .apart: break  // it has become the question again
                }
            }
            return .failed("Gave up after \(maxSteps) steps")
        } catch is CancellationError {
            return .failed("Stopped")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// What "these" and "here" are when Finder is in front: the files that are selected, or else the folder that's open.
    private func inFinder() async -> String? {
        var quick = shell
        quick.timeout = 3
        let script = """
        tell application "Finder"
            set all to selection as alias list
            set out to "Selected in Finder:"
            if all is {} then set {all, out} to {{insertion location as alias}, "Open in Finder, with nothing selected:"}
            repeat with one in all
                set out to out & linefeed & POSIX path of one
            end repeat
            return out
        end tell
        """
        guard let out = try? await quick.run("osascript -e " + Shell.quote(script), limit: 4000), out.ok, out.text.contains("\n") else { return nil }
        return out.text
    }

    /// The trusted tool whose `--help` this is.
    private func asksHow(_ command: String, in box: Toolbox) -> Trusted? {
        let uses = Commands.uses(in: command)
        guard let tool = box.trusted.first(where: { $0.commands.contains(uses.first?.program ?? "") }), box.installed.contains(tool.id) else { return nil }
        return uses.allSatisfy { tool.commands.contains($0.program) ? $0.arguments.isEmpty || ["--help", "-h", "help"].contains($0.arguments[0]) : ["head", "command", "which", "true"].contains($0.program) } ? tool : nil
    }

    /// The first message for the model.
    public func opening(_ request: String, frontApp: String?) async -> String { await opening(request, earlier: talk.earlier(), frontApp: frontApp) }

    private func opening(_ request: String, earlier: String?, frontApp: String?) async -> String {
        Prompt.request(request, earlier: earlier, isKnown: recipes.knows(request), frontApp: frontApp, here: frontApp == "Finder" && Prompt.points(request) ? await inFinder() : nil, openApps: open(), manuals: await manuals(for: request, front: frontApp, in: box),
                       worked: recipes.similar(to: request))
    }

    /// What this request did the last two times, if that can be done again without the model. Before that, the few it knows from the first day.
    public func proven(_ request: String) -> Recipes.Entry? {
        if let mine = recipes.proven(for: request) { return isRight(mine, for: request, in: box) ? mine : nil }
        return recipes.knows(request) ? nil : Basics.known(request, open: open())
    }

    /// What to tell the user when it's done again. nil = that needs the model, because the answer isn't one plain line this time.
    private func ending(_ words: String, _ command: String, _ out: Shell.Output, in box: Toolbox) -> Outcome? {
        let isPlain = words.contains("{output}") ? (1...100).contains(out.text.count) && !out.text.contains("\n") : out.text.isEmpty
        return isPlain || !guardian(in: box).onlyLooks(command) ? .done(Self.fill(words, output: out.text)) : nil
    }

    /// Whether what worked before is still harmless, and the apps it's about are open.
    private func isRight(_ known: Recipes.Entry, for request: String, in box: Toolbox) -> Bool {
        let running = open() + ["System Events"]
        return guardian(in: box).canRepeat(known.command) && !Recipes.points(request, known.command) && known.command.matches(of: /application "([^"]+)"/).allSatisfy { match in
            running.contains(String(match.1)) || request.localizedCaseInsensitiveContains(match.1)
        }
    }

    /// For `--plan`: what Ditto would do about a command the model didn't ask about.
    private func wouldAsk(_ command: String, _ box: Toolbox) -> String {
        switch guardian(in: box).check(command) {
        case .confirm(let why): " [asks: \(why)]"
        case .fix(let how): " [sent back: \(how)]"
        default: ""
        }
    }

    private func planned(_ refusal: String, _ command: String, _ user: User) async -> String {
        await user.onEvent(.status("Refused: " + command))
        return refusal
    }

    /// Checks a command, gets its tools ready, asks the user if needed, and runs it.
    private func execute(_ command: String, question: String?, box: inout Toolbox, user: User, standsAlone: inout Bool) async throws -> Tried {
        // Setting a tool up is done here, on the request's own pill, and not by a second Ditto.
        if let own = Self.ownRequest(command) {
            if own.adds { return try await get(own.name, box: &box, user: user, standsAlone: &standsAlone) }
            guard let tool = box.trusted(own.name) else { return .tell(unknown(own.name, in: box)) }
            guard box.installed.contains(tool.id) else { return .tell("\(tool.name) isn't installed. GET: \(tool.id) installs it.") }
            guard case .ready = await onboard(tool, to: own.choice, again: true, user: user) else { return .over(.declined) }
            try Task.checkCancellation()
            return .tell("\(tool.name) is set up. \(setups.choice(for: tool)?.tell ?? "") If that was the whole request, SAY so. If not, go on.")
        }
        if Commands.uses(in: command).contains(.init(program: "ditto-cli", arguments: ["undo"])) {
            guard Commands.uses(in: command).count == 1 else { return .tell("Not run: `ditto-cli undo` goes alone, with nothing before or after it.") }
            guard let last = talk.toUndo(all: false) else { return .tell("Ditto doesn't know exactly what changed. Take it back with commands of your own, or answer CANT.") }
            return await undo(last.id, last.changes, user: user)
        }
        if let no = refusal(of: command, in: box) { return .tell(no) }
        // Nobody should say yes to a command that can't even be read.
        if let broken = await shell.syntaxError(in: command) {
            return .tell("Not run: zsh can't read that command (\(broken)). Check its quotes: text with an apostrophe goes in a heredoc. Write it again.")
        }
        // It opens a question of its own, so this request ends here without a second one.
        if Commands.uses(in: command) == [.init(program: "ditto-cli", arguments: ["remove-data"])] {
            let out = try await shell.run(command)
            return out.ok ? .over(.declined) : .tell(Prompt.result(out))
        }

        // Every tool the command uses is set up or allowed first.
        var used: [Trusted] = []
        for program in Self.programs(in: command) {
            if let tool = box.trusted.first(where: { $0.commands.contains(program) }) {
                if used.contains(tool) { continue }
                used.append(tool)
                guard box.installed.contains(tool.id) else { return .tell("\(program) isn't installed. GET: \(tool.id) installs it.") }
                if setups.isReady(tool) { continue }
                if let no = await warn(about: tool, user: user, standsAlone: &standsAlone) { return no }
                switch await onboard(tool, user: user) {
                case .notNow: return .over(.declined)
                case .ready(asked: true):
                    recipes.forget(about: tool)
                    return .tell(ready(tool, "is set up now. Your command wasn't run: write it again, or a better one."))
                case .ready(asked: false): break
                }
            } else if isUnlisted(program, in: box) {
                let about = box.tools.first { $0.name == program }?.about ?? ""
                switch await user.ask("Let Ditto use \(program)? | " + (about.isEmpty ? "" : about + (about.hasSuffix(".") ? " " : ". ")) + "Not on the trusted list.", command) {
                case .yes: setups.allow(program)
                case .no: return .over(.declined)
                case .said(let words): standsAlone = false; return .said(words)
                }
            }
            try Task.checkCancellation()
        }

        var question = question
        // After a yes the user is told it's done.
        if question != nil, guardian(in: box).onlyLooks(command) || Guard.onlyOpens(command) {
            return .tell("Not run: that command only looks something up or opens an app. It doesn't do what your question says, so there's nothing to say yes to. If you need to see something first, use RUN. Then ASK with the command that does it.")
        }
        switch guardian(in: box).check(command) {
        // The model's own question says more, but what Ditto found is always there to read.
        case .confirm(let why): question = question.map { $0.contains(" | ") ? $0 : $0 + " | " + why.split(separator: " | ")[0].replacing(/\?$/, with: "") } ?? why
        case .fix(let how) where question == nil: return .tell("Not run: \(how).")
        default: break
        }
        if let question {
            // A slip of the model's, like a stray word above the command.
            if let slip = await shell.unknown(Commands.uses(in: command)) {
                return .tell("Not run: there's no program called \(slip) on this Mac. Write the command again.")
            }
            // Or they'd be asked the same thing twice.
            if let broken = await shell.scriptError(in: command, apps: box.apps.map(\.name)) {
                return .tell("Not run: AppleScript can't read that (\(broken)). Write it again.")
            }
            switch await user.ask(question, command) {
            case .yes: break
            case .no: return .over(.declined)
            case .said(let words): standsAlone = false; return .said(words)
            }
        }
        try Task.checkCancellation()
        await user.onEvent(.command(command))
        let out = try await run(command, replaces: question != nil, box: box, user: user)
        await user.onEvent(.output(out))
        // It may have failed because a tool lost its connection or its sign-in: back to the step that's missing.
        if !out.ok {
            for tool in used where tool.setup != nil {
                if await Onboarding(store: setups, shell: shell).works(tool) { continue }
                try Task.checkCancellation()
                guard case .ready = await onboard(tool, user: user) else { return .over(.declined) }
                return .tell(ready(tool, "wasn't connected, and now it is. Write the command again."))
            }
        }
        return .ran(out)
    }

    /// Remembers what it does to files, also when it's stopped halfway.
    private func run(_ command: String, replaces: Bool, box: Toolbox, user: User) async throws -> Shell.Output {
        let isWatched = Changes.isAll(of: command) && !guardian(in: box).onlyLooks(command) && !Guard.onlyPrints(command)
        let before = isWatched ? Changes.Before(command, from: shell.folder) : nil
        defer { if isWatched { user.changed(before?.changes()) } }
        return try await shell.run(command, sandbox: Sandbox(for: command, trusted: box.trusted, allowed: Set(setups.allowed)), replaces: replaces)
    }

    /// Takes back what a request did to files. What it made only goes to the Trash if the user says yes.
    private func undo(_ id: UUID, _ changes: Changes, user: User) async -> Tried {
        var changes = changes
        func files(_ paths: [String]) -> String { paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count) files" }
        /// The folder they're all in.
        func folder(_ paths: [String]) -> String? {
            let all = Set(paths.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent })
            return all.count == 1 ? all.first : nil
        }
        let back = changes.putBack().map(\.path), new = changes.leftovers()
        var words = back.isEmpty ? "Took it back" : "Put \(files(back)) back" + (folder(back).map { " | in \($0)" } ?? "")
        if !changes.moved.isEmpty { words = "Put \(back.count) of \(back.count + changes.moved.count) files back | the rest can’t go back" }
        if !new.isEmpty {
            let what = new.count == 1 ? files(new) : "\(new.count) new files", which = new.count == 1 ? "In \(folder(new)!)" : new.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
            switch await user.ask("Move \(what) to the Trash? | \(which)", "trash") {
            case .yes:
                guard new.allSatisfy({ (try? trash($0)) != nil }) else { return .over(.failed("Couldn’t move it to the Trash")) }
                if back.isEmpty { words = "Moved \(files(new)) to the Trash" }
            case .no: if back.isEmpty { return .over(.declined) }  // still there to undo later
            case .said(let own):
                if !back.isEmpty { user.undid(id) }
                return .tell(Prompt.instead(own, canWait: false))
            }
        }
        user.undid(id)
        return back.isEmpty && !changes.moved.isEmpty ? .over(.cant("Those files can’t go back")) : .ran(.init(code: 0, text: words))
    }

    // MARK: Tools

    /// Picked in the menu: installs it if needed, and goes through its setup again.
    public func setUp(_ tool: Trusted, onEvent: @escaping @Sendable (Event) async -> Void, ask: @escaping @Sendable (String, String?) async -> Answer,
                      card: @escaping Onboarding.Show) async -> Outcome {
        let user = User(onEvent: onEvent, ask: ask, card: card)
        var box = box, alone = true
        do {
            if box.installed.contains(tool.id) {
                if !setups.isReady(tool), case .over(let outcome)? = await warn(about: tool, user: user, standsAlone: &alone) { return outcome }
                guard case .ready = await onboard(tool, again: true, user: user) else { return .declined }
            } else if case .over(let outcome) = try await get(tool.id, box: &box, user: user, standsAlone: &alone) { return outcome }
            guard setups.isReady(tool) else { return .declined }
            return .done("\(tool.name) is ready" + (setups.choice(for: tool).map { " | \($0.name)" } ?? ""))
        } catch { return .failed(error is CancellationError ? "Stopped" : error.localizedDescription) }
    }

    /// The first use of a tool its service doesn't support. nil = go on.
    private func warn(about tool: Trusted, user: User, standsAlone: inout Bool) async -> Tried? {
        guard let warning = tool.unofficial, !setups.isAllowed(tool.id) else { return nil }
        switch await user.ask("Let Ditto use \(tool.commands[0]) for \(tool.name)? | \(warning)", tool.commands[0]) {
        // Remembered now: the setup after it may be left for later.
        case .yes: setups.allow(tool.id); return nil
        case .no: return .over(.declined)
        case .said(let words): standsAlone = false; return .said(words)
        }
    }

    private func guardian(in box: Toolbox) -> Guard { Guard(trusted: box.trusted, allowed: box.own.union(setups.allowed)) }

    /// Why a command may not run at all. nil = it may.
    func refusal(of command: String, in box: Toolbox) -> String? {
        for use in Commands.uses(in: command) {
            guard let tool = box.trusted.first(where: { $0.commands.contains(use.program) }), tool.refuses(use.arguments) else { continue }
            var why = "Not run: Ditto doesn't let you use `\(([use.program] + use.arguments.prefix(2)).joined(separator: " "))`. "
            if tool.setup != nil { why += "Setting up \(tool.name) is done by Ditto and the user: just run the command you need, and Ditto shows what's missing. " }
            if let choices = tool.setup?.choices {
                why += "If the user wants to change where \(tool.name) is used, run `ditto-cli tools setup \(tool.id) <\(choices.map(\.id).joined(separator: "|"))>`."
            }
            return why
        }
        if case .refuse(let why) = guardian(in: box).check(command) { return "Not run: \(why). Find another way, or answer CANT." }
        return nil
    }

    private func onboard(_ tool: Trusted, to choice: String? = nil, again: Bool = false, user: User) async -> Onboarding.Result {
        if tool.setup != nil { await user.onEvent(.status("Getting \(tool.name) ready")) }
        return await Onboarding(store: setups, shell: shell).run(tool, to: choice, again: again, show: user.card)
    }

    private func ready(_ tool: Trusted, _ news: String) -> String {
        [tool.name + " " + news, setups.choice(for: tool)?.tell, Prompt.how(tool.commands[0]) + "\n" + tool.notes].compactMap(\.self).joined(separator: "\n\n")
    }

    private func unknown(_ name: String, in box: Toolbox) -> String {
        "\(name) isn't on the trusted list, so Ditto won't install it. Find another way, or answer CANT."
            + (box.missing.isEmpty ? "" : " What GET can install: \(box.missing.map(\.id).joined(separator: ", ")).")
    }

    /// Installs a tool from the list, sets it up, and lets the model go on. Nothing outside the list gets here.
    private func get(_ name: String, box: inout Toolbox, user: User, standsAlone: inout Bool) async throws -> Tried {
        guard let tool = box.trusted(name) else { return .tell(unknown(name, in: box)) }
        if box.installed.contains(tool.id) { return .tell(ready(tool, "is already installed. Write the command you need.")) }
        guard let (command, from) = tool.installer(in: shell.path) else { return .over(.missing(tool)) }
        let package = (tool.install?.brew ?? tool.install?.npm ?? tool.id).split(separator: "/").last.map(String.init) ?? tool.id
        let title = package == tool.name.lowercased() ? tool.name : "\(package) for \(tool.name)"
        switch await user.ask("Install \(title)? | From \(from). \(tool.unofficial ?? tool.about + ".")", command) {
        case .yes: if tool.unofficial != nil { setups.allow(tool.id) }
        case .no: return .over(.declined)
        case .said(let words): standsAlone = false; return .said(words)
        }
        try Task.checkCancellation()
        await user.onEvent(.status("Installing \(package)"))
        await user.onEvent(.command(command))
        let out = try await shell.run(command)
        await user.onEvent(.output(out))
        box = scan(shell.path)
        guard box.installed.contains(tool.id) else { return .over(.failed("Couldn’t install \(package)")) }
        guard case .ready = await onboard(tool, user: user) else { return .over(.declined) }
        try Task.checkCancellation()
        recipes.forget(about: tool)
        return .tell(ready(tool, "is installed and ready. Now do what the user asked."))
    }

    /// Programs that only run other things, or that the guard already asks about.
    public static let plain: Set<String> = ["brew", "npm", "npx", "bunx", "uvx", "node", "python3", "python", "ruby", "perl", "bun", "deno", "ditto-cli"]

    /// Something added to this Mac that isn't on the list, isn't the user's own, and hasn't been allowed yet.
    func isUnlisted(_ program: String, in box: Toolbox) -> Bool {
        guard !Self.plain.contains(program), !box.own.contains(program), !setups.isAllowed(program),
              let file = Shell.find(program, in: shell.path) else { return false }
        return !["/usr/bin/", "/bin/", "/usr/sbin/", "/sbin/"].contains { file == $0 + program }
    }

    static func programs(in command: String) -> [String] {
        var seen = Set<String>()
        return Commands.uses(in: command).map(\.program).filter { seen.insert($0).inserted }
    }

    /// `ditto-cli tools setup figma desktop`, on its own.
    static func ownRequest(_ command: String) -> (adds: Bool, name: String, choice: String?)? {
        let uses = Commands.uses(in: command)
        guard uses.count == 1, uses[0].program == "ditto-cli", uses[0].arguments.count >= 3, uses[0].arguments[0] == "tools",
              ["add", "setup"].contains(uses[0].arguments[1]) else { return nil }
        let a = uses[0].arguments
        return (a[1] == "add", a[2], a.count > 3 ? a[3] : nil)
    }

    /// How the tools and apps the user named work, so the model rarely has to ask. A tool that isn't on
    /// the list is left alone until the user allows it: even `--help` runs it.
    /// `front`: with Figma in front, "this card" is about Figma without saying so.
    private func manuals(for request: String, front: String? = nil, in box: Toolbox) async -> [(String, String)] {
        let named = box.trustedNamed(in: request), near = front.map(box.trustedNamed(in:)) ?? []
        var found = (named + near.filter { !named.contains($0) }).prefix(3).map { tool in
            (tool.commands[0], [setups.choice(for: tool)?.tell, tool.notes].compactMap(\.self).joined(separator: "\n"))
        }
        let listed = Set(box.trusted.flatMap(\.commands))
        for tool in box.toolsNamed(in: request).filter({ !listed.contains($0.name) && (box.own.contains($0.name) || setups.isAllowed($0.name)) }).prefix(2) {
            if let text = await box.manual(for: tool, shell: shell) { found.append((tool.name, text)) }
        }
        for app in box.appsNamed(in: request).prefix(2) {
            found.append(("\(app.name)'s AppleScript", box.dictionary(of: app.name, limit: 5000)))
        }
        return found
    }

    static func dictionaryRequest(_ command: String) -> String? {
        guard command.hasPrefix("app-dict "), !command.contains("\n"), !command.contains("|") else { return nil }
        return String(command.dropFirst(9))
    }

    static func fill(_ words: String, output: String) -> String {
        guard words.contains("{output}") else { return words }
        let short = output.components(separatedBy: .newlines).prefix(4).joined(separator: ", ")
        return words.replacingOccurrences(of: "{output}", with: String(short.prefix(200)))
    }
}
