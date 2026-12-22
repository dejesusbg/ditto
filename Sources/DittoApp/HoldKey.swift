import AppKit
import Carbon.HIToolbox
import DittoCore

/// A modifier key. macOS tells every app when one changes, without any permission, so Ditto waits for
/// that and never sees what you type.
struct ModifierKey: Equatable {
    /// As it's printed on a Mac's keyboard.
    var label: String
    var codes: [Int]
    /// Its bit in an event's flags. The ones from IOLLEvent.h tell left from right.
    var bit: UInt
    var flag: CGEventFlags

    static let control = ModifierKey(label: "control ⌃", codes: [kVK_Control, kVK_RightControl], bit: 0x2001, flag: .maskControl)
    static let option = ModifierKey(label: "option ⌥", codes: [kVK_Option, kVK_RightOption], bit: 0x60, flag: .maskAlternate)
    static let command = ModifierKey(label: "command ⌘", codes: [kVK_Command, kVK_RightCommand], bit: 0x18, flag: .maskCommand)
    static let shift = ModifierKey(label: "shift ⇧", codes: [kVK_Shift, kVK_RightShift], bit: 0x06, flag: .maskShift)

    init(label: String, codes: [Int], bit: UInt, flag: CGEventFlags) { (self.label, self.codes, self.bit, self.flag) = (label, codes, bit, flag) }

    init(_ key: TalkKey) {
        switch key {
        case .fn: self.init(label: key.place, codes: [kVK_Function], bit: NSEvent.ModifierFlags.function.rawValue, flag: .maskSecondaryFn)
        case .command: self.init(label: key.place, codes: [kVK_RightCommand], bit: 0x10, flag: .maskCommand)
        case .option: self.init(label: key.place, codes: [kVK_RightOption], bit: 0x40, flag: .maskAlternate)
        }
    }

    /// The keys for a card's choices, in order: never the one that's held to talk.
    static func choices(_ talk: TalkKey) -> [ModifierKey] {
        switch talk {
        case .fn: [.control, .option, .command]
        case .command: [.control, .option, .shift]
        case .option: [.control, .command, .shift]
        }
    }

    func isDown(in event: NSEvent) -> Bool { event.modifierFlags.rawValue & bit != 0 }

    /// Asking for the key itself with `CGEventSource.keyState` doesn't work: for right ⌥ it always says "up".
    var isStillDown: Bool { CGEventSource.flagsState(.combinedSessionState).contains(flag) }

    /// Hears about every modifier key: in other apps, and when Ditto's own menu is open.
    @MainActor static func watch(_ changed: @escaping @MainActor (NSEvent) -> Void) -> [Any] {
        let everywhere = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in MainActor.assumeIsolated { changed(event) } }
        let here = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            MainActor.assumeIsolated { changed(event) }
            return event
        }
        return [everywhere, here].compactMap { $0 }
    }

    /// Something else was pressed in the last `seconds`: it was a shortcut, not a hold.
    static func used(within seconds: TimeInterval, click: Bool = false) -> Bool {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < seconds
            || click && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < seconds
    }
}

/// The key that's held to talk. Only while it's down does Ditto look around, a few times a second, to
/// tell a hold from a tap or a shortcut.
@MainActor
final class HoldKey {
    var key = TalkKey.option { didSet { if key != oldValue { modifier = ModifierKey(key) } } }
    var onHold: () -> Void = {}
    var onRelease: () -> Void = {}
    /// Pressed and let go quickly.
    var onTap: () -> Void = {}
    /// Another key was pressed too (⌥E for an accent, say): it wasn't meant for Ditto.
    var onCancel: () -> Void = {}

    private var modifier = ModifierKey(.option)
    private var monitors: [Any] = []
    private var timer: Timer?
    private var awake: NSObjectProtocol?
    private var downAt: Date?
    private var holding = false
    private var spoiled = false

    func start() { monitors = ModifierKey.watch { [weak self] in self?.changed($0) } }

    private func changed(_ event: NSEvent) {
        guard modifier.codes.contains(Int(event.keyCode)) else { return }
        if modifier.isDown(in: event) { pressed() } else { released() }
    }

    private func pressed() {
        guard downAt == nil else { return }
        (downAt, holding, spoiled) = (Date(), false, false)
        // macOS slows the timers of apps without a window; not while the key is down.
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "The key is down")
        let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func look() {
        guard let downAt else { return }
        let held = Date().timeIntervalSince(downAt)
        // In case the "let go" never arrived.
        if held > 0.1, !modifier.isStillDown { released(); return }
        if !spoiled, ModifierKey.used(within: held) {
            spoiled = true
            if holding { holding = false; onCancel() }
        }
        if !spoiled, !holding, held > 0.18 { holding = true; onHold() }
    }

    private func released() {
        guard let downAt else { return }
        let held = Date().timeIntervalSince(downAt), wasHolding = holding
        timer?.invalidate()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        (self.downAt, timer, awake, holding) = (nil, nil, nil, false)
        if spoiled { return }
        if held < 0.35 {
            if wasHolding { onCancel() }
            onTap()
        } else if wasHolding {
            onRelease()
        }
    }
}

/// Choosing on a card by holding a key. It does nothing while no card asks for it.
@MainActor
final class ChoiceKeys {
    /// How long it's held. The card fills up meanwhile.
    static let time: TimeInterval = 0.7

    /// The keys of the card on screen, in order.
    var keys: () -> [ModifierKey] = { [] }
    /// Which one is going down, or nil when it's let go too soon.
    var onDown: (Int?) -> Void = { _ in }
    var onChosen: (Int) -> Void = { _ in }

    private var monitors: [Any] = []
    private var timer: Timer?
    private var down: (index: Int, key: ModifierKey, at: Date)?

    func start() { monitors = ModifierKey.watch { [weak self] in self?.changed($0) } }

    private func changed(_ event: NSEvent) {
        let keys = keys()
        guard let i = keys.firstIndex(where: { $0.codes.contains(Int(event.keyCode)) }), keys[i].isDown(in: event), down == nil else {
            // Let go, or a second key went down: ⌃⌘Q is a shortcut.
            if down != nil { stop() }
            return
        }
        down = (i, keys[i], Date())
        onDown(i)
        let t = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func look() {
        guard let down else { return }
        let held = Date().timeIntervalSince(down.at)
        if ModifierKey.used(within: held, click: true) || held > 0.1 && !down.key.isStillDown || keys().indices.contains(down.index) == false { stop(); return }
        guard held >= Self.time else { return }
        stop(quietly: true)
        onChosen(down.index)
    }

    private func stop(quietly: Bool = false) {
        timer?.invalidate()
        (timer, down) = (nil, nil)
        if !quietly { onDown(nil) }
    }
}
