import AppKit
import DittoCore
import SwiftUI

/// Every state with made-up content, to look at the design without a microphone or real commands.
@MainActor
enum Demo {
    /// `--scene <n>`
    static var scene: Int? {
        let args = CommandLine.arguments
        return args.firstIndex(of: "--scene").flatMap { args.indices.contains($0 + 1) ? Int(args[$0 + 1]) : nil }
    }

    /// `scene` 0 (the first run) to 7 (the picture in the README) plays just that part.
    static func play(_ jobs: Jobs, scene: Int? = nil) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func speak(_ words: String, into job: Job) async {
            let all = words.split(separator: " ").map(String.init)
            for i in all.indices {
                let cut = max(0, i - 1)
                job.settled = all[..<cut].joined(separator: " ") + (cut > 0 ? " " : "")
                job.guess = all[cut...i].joined(separator: " ")
                job.state = .transcribing
                for _ in 0..<4 { job.level = .random(in: 0.35...1); await wait(0.05) }
            }
            (job.level, job.said) = (0, words)
        }
        // A key going down on a card, long enough to choose.
        func hold(_ i: Int) async {
            jobs.holding(i); await wait(ChoiceKeys.time)
            guard let job = jobs.list.last else { return }
            (job.holding, job.chosen) = (nil, i); await wait(0.35)
            job.chosen = nil
        }
        let voices = { (job: Job) in for _ in 0..<12 { job.level = .random(in: 0.2...0.9); await wait(0.06) } }

        var job: Job
        if scene ?? 0 == 0 {
            job = jobs.show(.setup(.welcome, at: 0, of: 0)); await wait(1.4); await hold(2)
            for (i, step) in setup.enumerated() {
                job.state = .setup(step, at: i, of: setup.count); await wait(1.6)
                if !jobs.choiceKeys.isEmpty { await hold(i == 0 ? 0 : 1) }
            }
            job.state = .listening; await voices(job); await speak("how much space do I have left", into: job)
            job.state = .processing; await wait(1.2)
            job.state = .answer("You have 212 GB free out of 494 GB."); await wait(2.6)
            job.state = .allSet; await wait(2.4); jobs.remove(job); await wait(0.6)
        }

        if scene ?? 1 == 1 {
            jobs.show(.ready); await wait(2); jobs.list.forEach(jobs.remove); await wait(0.6)
            job = jobs.show(.listening); await voices(job)
            await speak("turn the last video I downloaded into a gif and then put it next to the original", into: job)
            job.state = .processing; await wait(1.1)
            job.state = .working("Finding the video"); await wait(1.2)
            job.state = .working("Making the GIF"); await wait(1)
            jobs.hovered = job.id; await wait(0.9); jobs.hovered = nil; await wait(0.5)
            job.state = .result("Made trip.gif", detail: "in Downloads"); await wait(4.4)
        }

        if scene ?? 2 == 2 {
            job = jobs.show(.listening); await voices(job); await speak("tell Laura I'll be late", into: job)
            job.state = .processing; await wait(0.9)
            job.said = ""
            job.state = .confirm(question: "Send it to Laura?", details: "“I’ll be ten minutes late, start without me.”\nTo +57 300 000 0000, in Messages"); await wait(2.4)
            job.state = .processing; await wait(0.8); job.state = .done; await wait(1.6)

            job = jobs.show(.processing); await wait(0.8)
            job.state = .question("Which Laura, Gómez or Ruiz?"); await wait(2)
            job.state = .listening; await voices(job); await speak("Ruiz", into: job)
            job.state = .processing; await wait(0.8); job.state = .result("Called her", detail: "Laura Ruiz"); await wait(3.4)
        }

        if scene ?? 3 == 3 {
            job = jobs.show(.processing); await wait(0.8)
            job.state = .answer("Two events tomorrow: design review at 10, then lunch with Laura at 1."); await wait(2)
            job.state = .copied; await wait(3.4)

            for s in ["Compressing the PDF", "Downloading the audio", "Renaming the photos"] { jobs.show(.working(s)); await wait(0.7) }
            await wait(0.8); jobs.hovered = jobs.list.last?.id; await wait(1.6); jobs.hovered = nil; await wait(0.8)
            jobs.list.forEach { $0.state = .stopped }; await wait(1.8)
        }

        if scene ?? 4 == 4 {
            for state in rest { let j = jobs.show(state); await wait(1.7); jobs.remove(j); await wait(0.5) }
        }

        if scene ?? 5 == 5 {
            job = jobs.show(.processing); await wait(0.8)
            job.state = .confirm(question: "Install figma-ds-cli for Figma?", details: "From npm. Read and edit the Figma file that's open."); await wait(1.8)
            job.state = .working("Installing figma-ds-cli"); await wait(1.4)
            for card in tool.prefix(2) { job.state = .tool(card); await wait(2) }
            job.state = .processing; await wait(0.8); job.state = .result("Renamed 3 layers", detail: "in Figma"); await wait(3.4)
        }

        if scene ?? 6 == 6 {
            job = jobs.show(.rate); await wait(1.6); await hold(0); job.state = .result("Thanks", detail: nil); await wait(3.4)
            job = jobs.show(.rate); await wait(1.2); await hold(2); job.state = .sorry(forgot: true); await wait(2.4); jobs.remove(job)
        }

        if scene ?? 7 == 7 {
            jobs.show(.ready); await wait(1.8); jobs.list.forEach(jobs.remove); await wait(0.5)
            job = jobs.show(.listening); await voices(job); await speak("Rename these receipts with the store and the date.", into: job)
            job.state = .processing; await wait(1.3)
            job.state = .working("Reading the receipts"); await wait(0.5)
            let other = jobs.show(.listening); await voices(other); await speak("And turn on dark mode.", into: other)
            other.state = .processing; await wait(0.3); other.state = .result("Dark mode is on", detail: nil); await wait(1.2)
            job.state = .result("Renamed 5 receipts", detail: "in Receipts"); await wait(4.4)
            job = jobs.show(.listening); await voices(job); await speak("Wait, undo that.", into: job)
            job.state = .processing; await wait(0.2)
            job.state = .result("Put 5 files back", detail: "in Receipts"); await wait(4.4)
        }
    }

    private static let setup: [Setup.Step] = [
        .chooseAI(Provider.offered), .microphone, .language([.init(id: "en", name: "English"), .init(id: "es", name: "Español")]), .tryIt("How much space do I have left?"),
    ]

    private static let tool: [Onboarding.Card] = [
        .choice(title: "Where do you use Figma?", line: "You can change it in the menu bar.", options: [.init(id: "desktop", name: "Desktop App"), .init(id: "chrome", name: "Chrome")]),
        .step(title: "Add Figma’s plugin", line: "Plugins → Development → Import from manifest.\nThen press ⇧⌘G and paste.", button: "Copy Path and Open Figma", at: 0, of: 2),
        page,
    ]

    /// As it is in the tool's own entry.
    private static let page: Onboarding.Card = {
        let step = Catalog.all().first { $0.id == "browser" }?.setup?.choices?.first?.steps.first
        return .step(title: step?.title ?? "", line: step?.line ?? "", button: step?.button ?? "", at: 0, of: 1, note: step?.note)
    }()

    private static let rest: [Job.State] = [
        .error("Didn’t catch that. Try again."), .noTool("Instagram has no command-line tool"),
        .needsAction(.microphone), .downloading("Getting Spanish ready", 0.4), .limit(of: "Claude", back: "back at 3:40 PM"),
    ]

    /// All states as Figma shows them, in the component's order.
    static func render(to folder: URL) async {
        func pill(_ state: Job.State, _ settled: String = "", _ guess: String = "", others: Int = 0, hovered: Bool = false, holding: Int? = nil) -> some View {
            let job = Job(state)
            job.holding = holding
            (job.settled, job.guess, job.level) = (settled, guess, 1)
            return JobPill(job: job, others: others, hovered: hovered, act: { _, _ in })
        }
        let long = "I don't quite understand why you are getting right now. Like, "
        let view = VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 40) { pill(.listening); pill(.processing); pill(.transcribing, "I don't quite understand ", "why") }
            HStack(spacing: 40) { pill(.transcribing, long); pill(.error("Didn’t catch that. Try again.")) }
            HStack(spacing: 40) { pill(.copied); pill(.done); pill(.ready); pill(.working("Making the GIF")) }
            HStack(spacing: 40) { pill(.working("Making the GIF"), hovered: true); pill(.working("Making the GIF"), others: 2); pill(.confirm(question: "Send it to Laura?", details: nil)) }
            HStack(spacing: 40) {
                pill(.confirm(question: "Send it to Laura?", details: "“I’ll be ten minutes late, start without me.”\nTo +57 300 000 0000, in Messages"))
                pill(.question("Which Laura, Gómez or Ruiz?"))
            }
            pill(.result("Made trip.gif", detail: "in Downloads"))
            HStack(spacing: 40) { pill(.answer("Two events tomorrow: design review at 10, then lunch with Laura at 1.")); pill(.noTool("Instagram has no command-line tool")) }
            HStack(spacing: 40) { pill(.stopped); pill(.needsAction(.microphone)); pill(.downloading("Getting Spanish ready", 0.4)) }
            pill(.limit(of: "Claude", back: "back at 3:40 PM"))
            HStack(spacing: 40) { pill(.looking("WhatsApp")); pill(.hidden("1Password")) }
        }
        .padding(25).frame(width: 900, alignment: .leading).background(Color(red: 13 / 255, green: 18 / 255, blue: 23 / 255)).environment(\.still, true)
        let cards = Grid(horizontalSpacing: 40, verticalSpacing: 24) {
            GridRow(alignment: .bottom) { pill(.setup(.welcome, at: 0, of: 0), holding: 2); pill(.setup(setup[0], at: 0, of: 4), holding: 0) }
            GridRow(alignment: .bottom) { pill(.setup(.getAI(.claude), at: 0, of: 4)); pill(.setup(.signIn(.claude), at: 0, of: 4)) }
            GridRow(alignment: .bottom) { pill(.setup(setup[1], at: 1, of: 4)); pill(.setup(.microphoneOff, at: 1, of: 4)) }
            GridRow(alignment: .bottom) { pill(.setup(setup[2], at: 2, of: 4), holding: 1); pill(.setup(setup[3], at: 3, of: 4)) }
            GridRow(alignment: .bottom) { pill(.allSet); pill(.tool(tool[1])) }
            GridRow(alignment: .bottom) { pill(.tool(tool[0])); pill(.needsAction(.microphone)) }
            GridRow(alignment: .bottom) { pill(.rate, holding: 0); pill(.sorry(forgot: true)) }
            GridRow(alignment: .bottom) { pill(.tool(tool[2])); pill(.tool(.screenAccess)) }
            GridRow(alignment: .bottom) { pill(.tool(.look(app: "WhatsApp", to: "Claude")), holding: 0); pill(.tool(.look(app: "Visual Studio Code", to: "ChatGPT"))) }
        }
        .padding(25).background(Color(red: 13 / 255, green: 18 / 255, blue: 23 / 255)).environment(\.still, true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, picture) in [("states", AnyView(view)), ("onboarding", AnyView(cards))] {
            let renderer = ImageRenderer(content: picture)
            renderer.scale = 2
            if let image = renderer.cgImage { save(NSBitmapImageRep(cgImage: image), to: folder.appending(path: "\(name).png")) }
        }
    }

    /// Plays the demo in a window far off screen and saves about 15 frames a second.
    static func film(to folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let jobs = Jobs()
        let view = NSHostingView(rootView: Overlay(jobs: jobs).background(Color(.sRGB, red: 0x63 / 255, green: 0x42 / 255, blue: 0xEF / 255)))
        let window = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 480, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        window.orderFrontRegardless()
        let playing = Task { await play(jobs, scene: scene) }
        var over = false
        Task { await playing.value; over = true }
        let start = Date()
        while !over {
            jobs.advance()
            if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: image)
                save(image, to: folder.appending(path: String(format: "%06d.png", Int(Date().timeIntervalSince(start) * 1000))))
            }
            try? await Task.sleep(for: .milliseconds(45))
        }
    }

    private static func save(_ image: NSBitmapImageRep, to url: URL) {
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}
