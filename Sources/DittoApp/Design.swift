import AppKit
import DittoCore
import SwiftUI

/// Values from the Figma component "Dictation Overlay" (file "startup", page "design"). It was drawn
/// at 42 pt and scaled to 44, which is where the odd decimals come from.
enum Design {
    static let scale: CGFloat = 44 / 42
    static func pt(_ v: CGFloat) -> CGFloat { v * scale }

    static let charcoal = Color(red: 0x30 / 255, green: 0x30 / 255, blue: 0x30 / 255)
    static let height: CGFloat = 44
    static let wide = pt(386)
    static let card = pt(300)
    static let fromBottom: CGFloat = 24
    static let transcript = pt(320)
    static let circle = pt(26)
    static let text = Font.system(size: pt(14.5), design: .rounded)
    static let strong = Font.system(size: pt(14.5), weight: .medium, design: .rounded)
    static let small = Font.system(size: pt(13), design: .rounded)
    static let fine = Font.system(size: pt(11.5), design: .rounded)
    static let smallStrong = Font.system(size: pt(13), weight: .medium, design: .rounded)
    static let dim = 0.6
    /// macOS spaces SF Rounded wider than Figma does at these sizes.
    static let tracking = pt(-0.37)

    /// The prototype's transitions: ease out, 0.45 s between states, 0.4 s for the small ones.
    static let morph = Animation.easeOut(duration: 0.45)
    static let quick = Animation.easeOut(duration: 0.2)
}

extension EnvironmentValues {
    /// Drawn as Figma shows it, with nothing moving (for `--render`).
    @Entry var still = false
    /// The key that's held to talk, for the labels that name it.
    @Entry var talkKey = TalkKey.option
}

// MARK: - Icons

/// A Lucide icon as a shape, so it can be stroked at any size and drawn on.
struct LucideShape: Shape {
    let name: LucideName

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        let parts = (LucideName.data[name] ?? "").split(separator: " ")
        var i = 0
        func number() -> Double { defer { i += 1 }; return Double(parts[i]) ?? 0 }
        while i < parts.count {
            let op = parts[i]
            i += 1
            switch op {
            case "M": path.move(to: p(number(), number()))
            case "L": path.addLine(to: p(number(), number()))
            case "C":
                let (a, b, end) = (p(number(), number()), p(number(), number()), p(number(), number()))
                path.addCurve(to: end, control1: a, control2: b)
            default: path.closeSubpath()
            }
        }
        return path
    }
}

struct Icon: View {
    let name: LucideName
    var size: CGFloat = 15
    var opacity = Design.dim
    /// Draws itself on when it appears (the check).
    var draws = false
    @Environment(\.still) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        let side = Design.pt(size)
        LucideShape(name: name)
            .trim(from: 0, to: !draws || drawn || still || reduceMotion ? 1 : 0)
            .stroke(.white.opacity(opacity), style: StrokeStyle(lineWidth: side / 12, lineCap: .round, lineJoin: .round))
            .frame(width: side, height: side)
            .onAppear { if draws { withAnimation(.easeOut(duration: 0.35).delay(0.12)) { drawn = true } } }
            .accessibilityHidden(true)
    }
}

/// The eye that's there whenever Ditto looks at a window. It blinks once.
struct Eye: View {
    var size: CGFloat = 15
    @Environment(\.still) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShut = false

    var body: some View {
        Icon(name: .eye, size: size, opacity: 1)
            .scaleEffect(y: isShut ? 0.08 : 1)
            .task {
                guard !still, !reduceMotion else { return }
                try? await Task.sleep(for: .milliseconds(550))
                withAnimation(.easeIn(duration: 0.09)) { isShut = true }
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.easeOut(duration: 0.16)) { isShut = false }
            }
    }
}

/// The logo: the pixel "o" on a 5×5 grid (Figma, page "logo"). White on dark, at least 20 pt wide,
/// with half its width clear on every side.
struct PixelO: Shape {
    private static let cells: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat)] = [
        (2, 0, 2, 1), (1, 1, 1, 1), (4, 1, 1, 2), (0, 2, 1, 2), (3, 3, 1, 1), (1, 4, 2, 1),
    ]

    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 5
        var path = Path()
        for c in Self.cells { path.addRect(CGRect(x: r.minX + c.x * s, y: r.minY + c.y * s, width: c.w * s, height: c.h * s)) }
        return path
    }

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            NSColor.black.setFill()
            NSBezierPath(cgPath: PixelO().path(in: rect.insetBy(dx: 2.5, dy: 2.5)).cgPath).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Indicator

/// The round indicator: five bars that follow the voice, settle into dots while Ditto works, and
/// turn into a stop button under the pointer.
struct Indicator: View {
    enum Mode: Equatable { case voice, dots, stop }
    var mode: Mode
    var level = 0.0
    /// Listening's bars are taller than the ones beside a transcript.
    var tall = true
    @Environment(\.still) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(mode == .stop ? 0.2 : 0.1))
            TimelineView(.animation(minimumInterval: 1 / 40, paused: still || reduceMotion || mode == .stop)) { clock in
                Bars(dots: mode == .voice ? 0 : 1, level: level, tall: tall,
                     time: still || reduceMotion ? nil : clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000))
                    .fill(.white)
            }
            .opacity(mode == .stop ? 0 : 1)
            RoundedRectangle(cornerRadius: Design.pt(2)).fill(.white)
                .frame(width: Design.pt(8), height: Design.pt(8))
                .scaleEffect(mode == .stop ? 1 : 0.4).opacity(mode == .stop ? 1 : 0)
        }
        .frame(width: Design.circle, height: Design.circle)
    }
}

private struct Bars: Shape {
    /// 0 = bars, 1 = dots; in between while one becomes the other.
    var dots: Double
    var level: Double
    var tall: Bool
    var time: Double?

    var animatableData: AnimatablePair<Double, Double> {
        get { .init(dots, level) }
        set { (dots, level) = (newValue.first, newValue.second) }
    }

    private static let listening: [CGFloat] = [5.5, 12.5, 16, 8.5, 7]
    private static let beside: [CGFloat] = [5.5, 8.5, 11.5, 10, 5.5]
    private static let rest: [CGFloat] = [3, 3, 4, 3, 3]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let k: CGFloat = 44 / 42, step = 3.5 * k, width = 2 * k
        for i in 0..<5 {
            let h = height(i) * k
            path.addRoundedRect(in: CGRect(x: rect.midX + CGFloat(i - 2) * step - width / 2, y: rect.midY - h / 2, width: width, height: h),
                                cornerSize: CGSize(width: k, height: k))
        }
        return path
    }

    private func height(_ i: Int) -> CGFloat {
        let full = (tall ? Self.listening : Self.beside)[i], low = Self.rest[i]
        guard let time else { return dots > 0.5 ? low : full }
        // Each bar sways at its own pace, so a steady voice still looks alive.
        let sway = 0.78 + 0.22 * sin(time * (5.3 + Double(i) * 1.1) + Double(i) * 1.9)
        let voice = low + (full * 1.1 - low) * CGFloat(min(0.12 + level * sway, 1))
        let wave = low + 2.4 * CGFloat(pow(max(0, cos(time * 5.2 - Double(i) * 0.75)), 3))
        return voice + (wave - voice) * CGFloat(dots)
    }
}

/// The download ring.
struct Ring: View {
    var value: Double
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.16), lineWidth: Design.pt(1.6))
            Circle().trim(from: 0, to: max(value, 0.02)).rotation(.degrees(-90))
                .stroke(.white, style: StrokeStyle(lineWidth: Design.pt(1.6), lineCap: .round))
                .animation(.easeOut(duration: 0.4), value: value)
        }
        .frame(width: Design.pt(18.4), height: Design.pt(18.4))
        .frame(width: Design.circle, height: Design.circle)
    }
}

// MARK: - Buttons

/// The white button, with its key beside the label.
struct SolidButton: View {
    let label: String
    var key: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Design.pt(5)) {
                Text(label).font(Design.smallStrong)
                if let key { Text(key).font(Design.small).opacity(Design.dim) }
            }
            .foregroundStyle(Design.charcoal)
            .fixedSize()
            .padding(.horizontal, Design.pt(11))
            .frame(height: Design.circle)
            .background(Capsule().fill(.white))
        }
        .buttonStyle(Pressed())
    }
}

struct RoundButton: View {
    let icon: LucideName
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(name: icon, size: 13, opacity: 1)
                .frame(width: Design.circle, height: Design.circle)
                .background(Circle().fill(.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(Pressed())
        .accessibilityLabel(label)
    }
}

struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct KeyChip: View {
    let label: String
    var body: some View {
        Text(label).font(Design.smallStrong).foregroundStyle(.white).fixedSize()
            .padding(.horizontal, Design.pt(7)).frame(height: Design.pt(22))
            .background(RoundedRectangle(cornerRadius: Design.pt(7)).fill(.white.opacity(0.1)))
    }
}

/// As wide as its content needs, up to a limit; then it wraps and grows down.
struct Hug: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= maxWidth ? ideal : view.sizeThatFits(.init(width: maxWidth, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: nil))
    }
}

/// A first line with something below it. The first line decides how wide it gets; what's below wraps.
struct Headed: Layout {
    var minWidth: CGFloat
    var spacing: CGFloat

    private func size(_ subviews: Subviews) -> (width: CGFloat, heights: [CGFloat]) {
        let width = max(minWidth, subviews.first?.sizeThatFits(.unspecified).width ?? 0)
        return (width, subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (width, heights) = size(subviews)
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (width, heights) = size(subviews)
        var y = bounds.minY
        for (view, height) in zip(subviews, heights) {
            view.place(at: CGPoint(x: bounds.minX, y: y), proposal: .init(width: width, height: height))
            y += height + spacing
        }
    }
}
