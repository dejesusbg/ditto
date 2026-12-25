import AppKit
import ScreenCaptureKit

/// The window the user had in front when they spoke: which one, and nothing of what's in it.
public struct Window: Sendable, Equatable {
    public var id: CGWindowID
    /// The app's name and its bundle identifier.
    public var app: String
    public var bundle: String
    /// What the same app has open over it, like a message or a menu.
    public var over: [CGWindowID] = []
    public init(id: CGWindowID, app: String, bundle: String, over: [CGWindowID] = []) { (self.id, self.app, self.bundle, self.over) = (id, app, bundle, over) }

    /// Needs no permission: macOS tells every app whose windows are where, but not what they show.
    @MainActor public static func front() -> Window? {
        guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName, let bundle = app.bundleIdentifier,
              let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else { return nil }
        return pick(from: all, of: app.processIdentifier).map { Window(id: $0.id, app: name, bundle: bundle, over: $0.over) }
    }

    /// `all` comes front to back. An error is often a small window of its own over the one it's about, and so is a menu, or a bubble that
    /// has nothing to do with it: so it's the frontmost window of a real size, together with what lies over it.
    static func pick(from all: [[CFString: Any]], of pid: pid_t) -> (id: CGWindowID, over: [CGWindowID])? {
        let mine = all.compactMap { w -> (id: CGWindowID, layer: Int, box: CGRect)? in
            guard w[kCGWindowOwnerPID] as? pid_t == pid, w[kCGWindowAlpha] as? Double ?? 1 > 0, let id = w[kCGWindowNumber] as? CGWindowID, let layer = w[kCGWindowLayer] as? Int,
                  let box = (w[kCGWindowBounds] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            return (id, layer, box)
        }
        func area(_ box: CGRect) -> CGFloat { box.width * box.height }
        let normal = mine.filter { $0.layer == 0 && $0.box.width > 80 && $0.box.height > 60 }, biggest = normal.map { area($0.box) }.max() ?? 0
        guard let main = normal.first(where: { area($0.box) >= biggest / 4 }) else {
            // Nothing but a message.
            return mine.first { (1..<20).contains($0.layer) && $0.box.width > 80 && $0.box.height > 60 }.map { ($0.id, []) }
        }
        let modal = Int(CGWindowLevelForKey(.modalPanelWindow)), menu = Int(CGWindowLevelForKey(.popUpMenuWindow))
        let over = mine.prefix { $0.id != main.id }.filter { $0.box.width > 40 && $0.box.height > 20 && (0...menu).contains($0.layer) && ($0.layer == modal || $0.box.intersects(main.box)) }
        return (main.id, over.map(\.id))
    }

    /// Password managers and macOS's own password prompts. Ditto never looks at these, whatever the user allowed.
    var isPrivate: Bool {
        let bundle = bundle.lowercased()
        return ["1password", "bitwarden", "keepass", "lastpass", "dashlane", "enpass", "nordpass", "strongbox", "proton.pass", "com.apple.passwords", "com.apple.keychainaccess",
                "com.apple.securityagent", "com.apple.loginwindow", "com.apple.screensaver"].contains(where: bundle.contains)
    }

    /// What some browsers write in the title of a private window. Not all of them do.
    static func isPrivate(title: String) -> Bool {
        Guard.matches(#"\b(incognito|private (browsing|window)|inprivate|navegaci[oó]n privada|modo inc[oó]gnito|ventana privada|navega[cç][aã]o privada)\b"#, title)
    }
}

/// How Ditto sees a window. The tests bring their own.
public struct Eyes: Sendable {
    public enum Look: Sendable, Equatable {
        case seen(Picture)
        /// It was closed in the meantime.
        case gone
        /// A private window: nothing was taken.
        case hidden
        case failed(String)
    }

    /// Whether macOS lets Ditto take pictures of other apps' windows.
    var isAllowed: @Sendable () -> Bool
    /// Has macOS put Ditto in the list, and opens the list.
    var askMacOS: @Sendable () async -> Void
    var take: @Sendable (Window) async -> Look

    public init(isAllowed: @escaping @Sendable () -> Bool, askMacOS: @escaping @Sendable () async -> Void = {}, take: @escaping @Sendable (Window) async -> Look) {
        (self.isAllowed, self.askMacOS, self.take) = (isAllowed, askMacOS, take)
    }

    public static let real = Eyes(isAllowed: {
        if CGPreflightScreenCaptureAccess() { return true }
        // That can stay false until the app starts again. Another app's window only has a title for those who are allowed.
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return all.contains { $0[kCGWindowLayer] as? Int == 0 && $0[kCGWindowOwnerPID] as? pid_t != ProcessInfo.processInfo.processIdentifier && ($0[kCGWindowName] as? String)?.isEmpty == false }
    }, askMacOS: {
        // Puts Ditto in the list. The first time macOS shows a window of its own for that, which leads there too.
        let before = owners()
        _ = CGRequestScreenCaptureAccess()
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(150))
            if !owners().subtracting(before).isEmpty { return }
        }
        if let list = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { _ = await MainActor.run { NSWorkspace.shared.open(list) } }
    }, take: picture)

    /// The programs that have something on screen.
    private static func owners() -> Set<pid_t> {
        Set((CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []).compactMap { $0[kCGWindowOwnerPID] as? pid_t })
    }

    /// A picture file instead of a window, to try requests about one without showing anybody the screen.
    public static func file(_ file: URL) -> Eyes {
        Eyes(isAllowed: { true }, take: { _ in Sight.load(file).map { .seen($0.0) } ?? .gone })
    }

    /// One picture of that one window, with what its own app has open over it: nothing of any other app. It's only in memory.
    private static func picture(of window: Window) async -> Look {
        do {
            // Also the ones that aren't in front any more: the user may have moved on.
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            guard let found = content.windows.first(where: { $0.windowID == window.id && $0.owningApplication?.bundleIdentifier == window.bundle }) else { return .gone }
            if Window.isPrivate(title: found.title ?? "") { return .hidden }
            if await isIncognito(found.frame, in: window.bundle) { return .hidden }
            let over = content.windows.filter { window.over.contains($0.windowID) && $0.owningApplication?.bundleIdentifier == window.bundle && $0.isOnScreen }
            if !over.isEmpty, found.isOnScreen, let picture = try? await shoot(found, with: over, on: content.displays) { return .seen(picture) }
            return try await shoot(found).map(Look.seen) ?? .failed("the picture couldn't be made")
        } catch { return .failed(error.localizedDescription) }
    }

    static func shoot(_ window: SCWindow) async throws -> Picture? {
        try await shoot(SCContentFilter(desktopIndependentWindow: window), size: window.frame.size)
    }

    /// Only these windows, as they lie over each other.
    static func shoot(_ window: SCWindow, with over: [SCWindow], on displays: [SCDisplay]) async throws -> Picture? {
        let all = over.reduce(window.frame) { $0.union($1.frame) }
        func shared(_ d: SCDisplay) -> CGFloat { let both = d.frame.intersection(all); return both.isNull ? 0 : both.width * both.height }
        guard let display = displays.max(by: { shared($0) < shared($1) }), shared(display) > 0 else { return nil }
        let seen = all.intersection(display.frame)
        return try await shoot(SCContentFilter(display: display, including: over + [window]), size: seen.size, from: seen.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY))
    }

    private static func shoot(_ filter: SCContentFilter, size: CGSize, from part: CGRect? = nil) async throws -> Picture? {
        let config = SCStreamConfiguration(), scale = min(Double(filter.pointPixelScale), Double(Sight.windowSide) / max(size.width, size.height, 1))
        config.width = max(1, Int(size.width * scale))
        config.height = max(1, Int(size.height * scale))
        if let part { config.sourceRect = part }
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.backgroundColor = .clear
        return Sight.flat(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
    }

    /// Chrome and its relatives say which of their windows are incognito, if the user has let Ditto control them. Safari tells nobody.
    private static func isIncognito(_ frame: CGRect, in bundle: String) async -> Bool {
        guard ["com.google.Chrome", "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi"].contains(bundle) else { return false }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundle)
        // Without asking them now: this is about the picture, not about the browser.
        guard let who = target.aeDesc, AEDeterminePermissionToAutomateTarget(who, typeWildCard, typeWildCard, false) == noErr else { return false }
        let shell = Shell(path: "/usr/bin:/bin", timeout: 4)
        guard let out = try? await shell.run("osascript -e 'tell application id \"\(bundle)\" to get {mode, bounds} of every window'"), out.ok else { return false }
        return isPrivate(frame, among: out.text)
    }

    /// "normal, incognito, 0, 25, 900, 700, 40, 60, 940, 760": a word for each window, then the edges of each.
    static func isPrivate(_ frame: CGRect, among answer: String) -> Bool {
        let parts = answer.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let modes = parts.filter { Double($0) == nil }, edges = parts.compactMap(Double.init)
        guard modes.contains(where: { $0 != "normal" }) else { return false }
        guard edges.count == modes.count * 4 else { return true }
        let here = modes.indices.filter { i in
            let e = edges[(i * 4)..<(i * 4 + 4)].map { $0 }
            return abs(e[0] - frame.minX) < 3 && abs(e[1] - frame.minY) < 3 && abs(e[2] - frame.maxX) < 3 && abs(e[3] - frame.maxY) < 3
        }
        // If it can't tell them apart, one that's private is enough.
        return here.isEmpty || here.contains { modes[$0] != "normal" }
    }
}
