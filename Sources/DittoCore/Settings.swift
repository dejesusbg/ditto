import Foundation

/// What the user picked. The app and `ditto-cli` share it, and the app hears about changes right away.
public struct Settings: @unchecked Sendable {
    public static let domain = "dev.ditto.voice"
    private let defaults: UserDefaults
    private let name: String

    /// `DITTO_SETTINGS` names other settings to use, for trying things out.
    public init(_ name: String? = ProcessInfo.processInfo.environment["DITTO_SETTINGS"]) {
        let name = name ?? Self.domain
        self.name = name
        defaults = Bundle.main.bundleIdentifier == name ? .standard : UserDefaults(suiteName: name) ?? .standard
    }

    private func set(_ value: String?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    // MARK: The model

    public var chosen: Provider? { defaults.string(forKey: "provider").flatMap(Provider.init) }
    /// What the user picked, or else the first one on this Mac.
    public func provider(in path: String) -> Provider { chosen ?? Provider.offered.first { $0.binary(in: path) != nil } ?? .claude }
    public func use(_ provider: Provider) { set(provider.rawValue, "provider") }

    /// nil = the default: the cheapest model.
    public func model(for provider: Provider) -> String? { defaults.string(forKey: "model.\(provider.rawValue)") }
    public func setModel(_ id: String?, for provider: Provider) { set(id == provider.cheapest ? nil : id, "model.\(provider.rawValue)") }

    /// Both at once. An effort the model doesn't take goes back to the lowest.
    public func set(_ model: Provider.Model?, effort: String?, for provider: Provider) {
        if let model { setModel(model.id, for: provider) }
        if let effort { setEffort(effort, for: provider) }
        if let model, !model.efforts.isEmpty, let kept = self.effort(for: provider), !model.efforts.contains(kept) { setEffort(nil, for: provider) }
    }

    /// nil = the default: the lowest effort.
    public func effort(for provider: Provider) -> String? { defaults.string(forKey: "effort.\(provider.rawValue)") }
    public func setEffort(_ effort: String?, for provider: Provider) { set(effort == Provider.lowest ? nil : effort, "effort.\(provider.rawValue)") }

    // MARK: The key

    public var talkKey: TalkKey { defaults.string(forKey: "key").flatMap(TalkKey.init) ?? .option }
    public func setTalkKey(_ key: TalkKey) { set(key == .option ? nil : key.rawValue, "key") }

    // MARK: Updates

    public var updates: Bool {
        get { defaults.object(forKey: "updates") as? Bool ?? true }
        nonmutating set { if newValue { defaults.removeObject(forKey: "updates") } else { defaults.set(false, forKey: "updates") } }
    }

    // MARK: Ratings

    public var asksToRate: Bool {
        get { defaults.object(forKey: "asksToRate") as? Bool ?? true }
        nonmutating set { if newValue { defaults.removeObject(forKey: "asksToRate") } else { defaults.set(false, forKey: "asksToRate") } }
    }
    public var askedToRate: Date? {
        get { defaults.object(forKey: "askedToRate") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "askedToRate") }
    }

    // MARK: Speech

    public var locale: Locale { defaults.string(forKey: "locale").map(Locale.init(identifier:)) ?? .current }
    /// "en-GB", without the extras macOS adds to the Mac's own.
    public var localeName: String { [locale.language.languageCode?.identifier, locale.region?.identifier].compactMap(\.self).joined(separator: "-") }
    public func setLocale(_ id: String?) { set(id, "locale") }

    /// Who writes down what the user says.
    public enum Ears: String, CaseIterable, Sendable {
        case apple, whisper
        public var name: String { self == .apple ? "Apple" : "Whisper" }
    }
    /// Whisper, on Macs with memory to spare. It only counts if it's on this Mac: `Whisper.find`.
    public var ears: Ears { defaults.string(forKey: "ears").flatMap(Ears.init) ?? (ProcessInfo.processInfo.physicalMemory >= 16 << 30 ? .whisper : .apple) }
    public func setEars(_ ears: Ears) { set(ears.rawValue, "ears") }
    public func whisper(in path: String) -> Whisper.Place? { ears == .whisper ? Whisper.find(in: path) : nil }

    public var isSetUp: Bool {
        get { defaults.bool(forKey: "setUp") }
        nonmutating set { defaults.set(newValue, forKey: "setUp") }
    }

    public func removeAll() {
        for key in ["provider", "locale", "ears", "setUp", "key", "updates", "asksToRate", "askedToRate"] + Provider.allCases.flatMap({ ["model.\($0.rawValue)", "effort.\($0.rawValue)"] }) { defaults.removeObject(forKey: key) }
    }

    // MARK: Telling the app

    /// All that can be said from outside. Anything on the Mac can send these, so none of them does
    /// something the user would mind: removing data and setting up a tool only open a question.
    public enum News: String, CaseIterable, Sendable {
        case changed, forget, askToRemoveAll, update, rate
    }

    /// Only an app that uses the same settings hears it.
    public func signal(_ news: News) -> Notification.Name { .init("\(name).\(news.rawValue)") }

    public func tell(_ news: News) {
        DistributedNotificationCenter.default().postNotificationName(signal(news), object: nil, userInfo: nil, deliverImmediately: true)
    }
}
