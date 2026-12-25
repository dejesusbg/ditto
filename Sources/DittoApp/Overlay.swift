import AppKit
import DittoCore
import SwiftUI

/// Everything on screen: one pill per thing going on, newest at the bottom. Pills grow upwards.
struct Overlay: View {
    let jobs: Jobs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Look: Equatable { var id: UUID; var kind: Int; var words: String; var hovered: Bool; var others: Int }
    private var looks: [Look] {
        jobs.visible.map { Look(id: $0.job.id, kind: $0.job.state.kind, words: $0.job.state.words, hovered: jobs.hovered == $0.job.id, others: $0.others) }
    }

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            ForEach(jobs.visible.reversed(), id: \.job.id) { item in
                JobPill(job: item.job, others: item.others, hovered: jobs.hovered == item.job.id, act: jobs.act)
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { jobs.frames[item.job.id] = $0 })
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .scale(scale: 0.5, anchor: .bottom).combined(with: .opacity),
                        removal: .scale(scale: 0.6, anchor: .bottom).combined(with: .opacity)))
            }
        }
        .padding(.bottom, Design.fromBottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // One animation for everything, so a pill's size and its place on screen move together.
        .animation(reduceMotion ? Design.quick : Design.morph, value: looks)
        .environment(\.talkKey, jobs.talkKey)
    }
}

/// The pill. Its outline is one shape that grows and shrinks between states; what's inside fades.
struct JobPill: View {
    let job: Job
    var others = 0
    var hovered = false
    let act: (Job, Job.Action) -> Void
    @Environment(\.talkKey) private var key

    private var choices: ChoiceRow { ChoiceRow(choices: job.choices(key), holding: job.holding, chosen: job.chosen) { act(job, $0) } }

    var body: some View {
        let outline = RoundedRectangle(cornerRadius: Design.height / 2)
        // The stack keeps the outline in place while what's inside is swapped.
        ZStack { content }
            .tracking(Design.tracking)
            .frame(minWidth: Design.height, minHeight: Design.height)
            .clipShape(outline)
            .background {
                outline.fill(Design.charcoal)
                    .shadow(color: .black.opacity(0.22), radius: Design.pt(7), y: Design.pt(4))
                outline.strokeBorder(.white.opacity(0.1), lineWidth: Design.pt(1))
            }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .listening, .transcribing, .processing, .working, .looking: voice.transition(Self.settle)
        case .ready:
            HStack(spacing: Design.pt(8)) {
                line("Hold"); KeyChip(label: key.name); line("and say it")
            }
            .padding(.horizontal, Design.pt(16)).transition(Self.swap)
        case .confirm(let question, let details): confirm(question, details).transition(Self.swap)
        case .question(let question):
            HStack(spacing: Design.pt(14)) {
                label(.circleQuestionMark, question)
                HStack(spacing: Design.pt(6)) {
                    KeyChip(label: "hold \(key.symbol)")
                    RoundButton(icon: .x, label: "Never mind") { act(job, .no) }
                }
            }
            .padding(.leading, Design.pt(16)).padding(.trailing, Design.pt(8)).padding(.vertical, Design.pt(8)).transition(Self.swap)
        case .result(let what, let detail):
            message(.check, what, strong: true, detail: detail).transition(Self.swap)
        case .copied:
            message(.check, "Copied", strong: true, detail: "⌘V to paste").transition(Self.swap)
        case .done:
            Icon(name: .check, size: 22, opacity: 1, draws: true).frame(width: Design.height, height: Design.height).transition(Self.swap)
        case .answer(let text):
            HStack(spacing: Design.pt(14)) {
                Hug(maxWidth: Design.wide - Design.pt(18 + 14 + 26 + 8)) { line(text, wraps: true) }
                RoundButton(icon: .copy, label: "Copy") { act(job, .copy) }
            }
            .padding(.leading, Design.pt(18)).padding(.trailing, Design.pt(8)).padding(.vertical, Design.pt(11)).transition(Self.swap)
        case .error(let why): message(.circleAlert, why).modifier(Nudge()).transition(Self.swap)
        case .noTool(let why): message(.unplug, why).transition(Self.swap)
        case .hidden: message(.eyeOff, job.state.words).transition(Self.swap)
        case .stopped: message(.circleStop, "Stopped").transition(Self.swap)
        case .limit(let name, let back): message(.hourglass, "\(name) limit reached", detail: back).transition(Self.swap)
        case .needsAction(let need):
            HStack(spacing: Design.pt(14)) {
                label(need.icon, need.message)
                SolidButton(label: need.button, key: key.symbol) { act(job, .open(need.url)) }
            }
            .padding(.leading, Design.pt(16)).padding(.trailing, Design.pt(8)).transition(Self.swap)
        case .downloading(let what, let part):
            HStack(spacing: Design.pt(14)) { label(.download, what); Ring(value: part) }
                .padding(.leading, Design.pt(16)).padding(.trailing, Design.pt(8)).transition(Self.swap)
        case .setup(let step, let at, let of):
            SetupCard(step: step, at: at, of: of, choices: choices) { act(job, $0) }.transition(Self.swap)
        case .tool(let card): ToolCard(card: card, choices: choices) { act(job, $0) }.transition(Self.swap)
        case .rate, .sorry: RatingCard(state: job.state, choices: choices) { act(job, $0) }.transition(Self.swap)
        }
    }

    /// The old words leave fast; the new ones arrive once the pill has started to open.
    static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.2)),
        removal: .opacity.animation(.easeOut(duration: 0.08)))

    /// The round indicator waits until the pill has shrunk to fit it.
    private static let settle = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.32)),
        removal: .opacity.animation(.easeOut(duration: 0.08)))

    // MARK: Listening to working

    /// One layout for all four, so the indicator slides and changes instead of being replaced.
    private var voice: some View {
        let isWorking = job.state.isRunning
        // What was said stays up while Ditto thinks about it, so it's clear what it heard.
        let hasSpeech = job.state == .transcribing || job.state == .processing && !job.said.isEmpty
        var isLooking = false
        if case .looking = job.state { isLooking = true }
        let mode: Indicator.Mode = !isWorking ? .voice : hovered && (hasSpeech || job.state.words != "") ? .stop : .dots
        return HStack(spacing: Design.pt(12)) {
            if hasSpeech {
                Transcript(settled: isWorking ? job.said : job.settled, guess: isWorking ? "" : job.guess).transition(Self.swap)
            } else if case .working(let status) = job.state {
                line(status).lineLimit(1).truncationMode(.tail).frame(maxWidth: Design.transcript).fixedSize()
                    .contentTransition(.opacity).transition(Self.swap)
            } else if case .looking = job.state {
                HStack(spacing: Design.pt(8)) {
                    Eye()
                    line(job.state.words).lineLimit(1).truncationMode(.tail).frame(maxWidth: Design.transcript).fixedSize()
                }
                .transition(Self.swap)
            }
            HStack(spacing: Design.pt(6)) {
                if others > 0, job.state.isRunning, !job.state.words.isEmpty { KeyChip(label: "+\(others)").transition(Self.swap) }
                Button { act(job, .stop) } label: { Indicator(mode: mode, level: job.level, tall: job.state == .listening) }
                    .buttonStyle(Pressed())
                    .disabled(!isWorking)
                    .accessibilityLabel(isWorking ? "Stop" : "Listening")
            }
        }
        .padding(.leading, Design.pt(job.state.words.isEmpty && !hasSpeech ? 8 : isLooking ? 16 : 18))
        .padding(.trailing, Design.pt(8))
        .frame(height: Design.height)
    }

    // MARK: Pieces

    private func line(_ text: String, strong: Bool = false, dim: Bool = false, wraps: Bool = false) -> some View {
        Text(text).font(strong ? Design.strong : Design.text).foregroundStyle(.white.opacity(dim ? Design.dim : 1))
            .fixedSize(horizontal: !wraps, vertical: true)
    }

    private func label(_ icon: LucideName, _ text: String, strong: Bool = false) -> some View {
        HStack(spacing: Design.pt(8)) {
            Icon(name: icon, size: icon == .check ? 16 : 15, opacity: icon == .check ? 1 : Design.dim, draws: icon == .check)
            Hug(maxWidth: Design.transcript) { line(text, strong: strong, wraps: true) }
        }
    }

    private func message(_ icon: LucideName, _ text: String, strong: Bool = false, detail: String? = nil) -> some View {
        HStack(spacing: Design.pt(14)) {
            label(icon, text, strong: strong)
            if let detail, text.count + detail.count < 60 { line(detail, dim: true) }
        }
        .padding(.horizontal, Design.pt(16)).padding(.vertical, Design.pt(11))
    }

    private func confirm(_ question: String, _ details: String?) -> some View {
        let edges = Design.pt(16 + 8)
        return Headed(minWidth: details == nil ? 0 : Design.wide - edges, spacing: Design.pt(2)) {
            HStack(spacing: details == nil ? Design.pt(14) : Design.pt(7)) {  // the spacer has a gap on both sides
                label(.circleQuestionMark, question)
                if details != nil { Spacer(minLength: 0) }
                HStack(spacing: Design.pt(6)) {
                    SolidButton(label: "Yes", key: key.symbol) { act(job, .yes) }
                    RoundButton(icon: .x, label: "No") { act(job, .no) }
                }
            }
            if let details {
                Text(details).font(Design.small).foregroundStyle(.white.opacity(Design.dim))
                    .lineLimit(6).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, Design.pt(23)).padding(.trailing, Design.pt(8)).padding(.bottom, Design.pt(5))
            }
        }
        .padding(.leading, Design.pt(16)).padding(.trailing, Design.pt(8)).padding(.vertical, Design.pt(8))
    }
}

/// What's been heard: settled words in white, the guess after them dimmed. Once it's longer than the
/// pill it slides left and fades out at the edge.
private struct Transcript: View {
    let settled: String
    let guess: String
    @State private var width: CGFloat = 0

    var body: some View {
        let overflows = width > Design.transcript
        Text("\(Text(settled))\(Text(guess).foregroundStyle(.white.opacity(Design.dim)))")
            .font(Design.text).foregroundStyle(.white).lineLimit(1).fixedSize()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
            .frame(width: Design.transcript, height: Design.pt(20), alignment: overflows ? .trailing : .leading)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.white.opacity(overflows ? 0 : 1), .white], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Design.pt(28))
                    Rectangle()
                }
            }
            .animation(.easeOut(duration: 0.25), value: width)
    }
}

/// A small "no": two quick sways when an error lands.
private struct Nudge: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false
    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: 0.0, trigger: landed && !reduceMotion) { view, x in view.offset(x: x) } keyframes: { _ in
                KeyframeTrack { LinearKeyframe(0, duration: 0.16); CubicKeyframe(-4, duration: 0.07); CubicKeyframe(4, duration: 0.09); CubicKeyframe(-2, duration: 0.08); CubicKeyframe(0, duration: 0.08) }
            }
            .onAppear { landed = true }
    }
}

/// The window behind the pills. It never takes focus, and lets clicks through everywhere but on a pill.
@MainActor
final class OverlayPanel: NSPanel {
    static let size = CGSize(width: 560, height: 520)
    private let jobs: Jobs
    private var timer: Timer?
    private var leftAt = Date.distantPast

    init(jobs: Jobs) {
        self.jobs = jobs
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        isFloatingPanel = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = FirstClickView(rootView: Overlay(jobs: jobs))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Called whenever the jobs change.
    func refresh() {
        guard timer == nil, !jobs.list.isEmpty else { return }
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? .main {
            setFrameOrigin(NSPoint(x: (screen.frame.midX - Self.size.width / 2).rounded(), y: screen.visibleFrame.minY))  // just above the Dock, if it's showing
        }
        orderFrontRegardless()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        // A little slack, so the gaps between pills don't count as leaving.
        let over = jobs.visible.first { jobs.frames[$0.job.id]?.insetBy(dx: -3, dy: -5).contains(point) == true }?.job.id
        if over != nil { leftAt = Date() }
        if over != nil || Date().timeIntervalSince(leftAt) > 0.25, jobs.hovered != over { jobs.hovered = over }
        ignoresMouseEvents = over == nil
        jobs.advance()
        if jobs.list.isEmpty, let last = jobs.emptiedAt, Date().timeIntervalSince(last) > 0.6 {
            orderOut(nil)
            timer?.invalidate()
            timer = nil
        }
    }
}

final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
