import Foundation

/// The few things everybody asks for, which Ditto knows from the first day: they're done at once, without the model.
/// Only these exact words, in English and Spanish. Anything else is for the model.
enum Basics {
    private struct Basic {
        /// `*` is a number or a name that they say.
        var words: [String]
        var say: String
        /// The first one whose app is open.
        var commands: [String]
        /// What goes in the command for the words at `*`. nil = that's for the model.
        var fill: @Sendable (String) -> String? = { _ in nil }
    }

    private static func script(_ line: String) -> String { "osascript -e '\(line)'" }
    private static func players(_ what: String) -> [String] { ["Spotify", "Music"].map { script("tell application \"\($0)\" to \(what)") } }
    private static func volume(_ change: String) -> [String] { [script("set volume output volume ((output volume of (get volume settings)) \(change))")] }
    private static func dark(_ on: Bool) -> [String] { [script("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")] }

    /// As a sound too, because notifications can be off.
    private static func timer(_ unit: String, _ one: String, _ uno: String) -> Basic {
        Basic(words: ["", "s"].flatMap { s in ["timer for * \(one)\(s)", "set a timer for * \(one)\(s)", "set timer for * \(one)\(s)", "start a timer for * \(one)\(s)", "* \(one)\(s) timer", "a * \(one)\(s) timer", "set a * \(one)\(s) timer", "start a * \(one)\(s) timer",
                                               "temporizador de * \(uno)\(s)", "pon un temporizador de * \(uno)\(s)", "ponme un temporizador de * \(uno)\(s)", "timer de * \(uno)\(s)", "pon un timer de * \(uno)\(s)", "ponme un timer de * \(uno)\(s)"] },
              say: "Timer set | * \(unit)", commands: ["(sleep *\(one.first!); osascript -e 'display notification \"* \(unit)\" with title \"Time is up\"'; for i in 1 2 3; do afplay /System/Library/Sounds/Glass.aiff; done) >/dev/null 2>&1 &"],
              fill: { number($0, in: 1...180) })
    }

    private static let all = [
        Basic(words: ["skip", "skip this", "skip song", "skip this song", "skip the song", "next song", "next track", "play the next song", "go to the next song", "siguiente canción", "la siguiente canción", "pon la siguiente canción", "salta la canción", "salta esta canción", "pasa la canción", "pasa esta canción", "cambia la canción"],
              say: "Skipped", commands: players("next track")),
        Basic(words: ["previous song", "previous track", "play the previous song", "go back a song", "go back to the previous song", "canción anterior", "la canción anterior", "pon la canción anterior", "vuelve a la canción anterior"], say: "Back a song", commands: players("previous track")),
        Basic(words: ["pause", "pause music", "pause the music", "pause the song", "pause this song", "pause spotify", "stop the music", "stop the song", "stop playing music", "pausa", "pausa la música", "pausa la canción", "para la música", "para la canción", "quita la música"], say: "Paused", commands: players("pause")),
        Basic(words: ["resume", "resume the music", "resume the song", "unpause", "unpause the music", "play music again", "continúa la música", "sigue con la música", "reanuda la música"], say: "Playing", commands: players("play")),
        Basic(words: ["what song is this", "what song is playing", "which song is this", "which song is playing", "what's this song", "what's playing", "what is playing", "what's this song called", "what's the name of this song", "who sings this", "who's singing", "qué canción es esta", "qué canción es", "qué canción está sonando", "cómo se llama esta canción", "qué está sonando", "qué suena", "quién canta"],
              say: "{output}", commands: players("(get name of current track) & \", by \" & (get artist of current track)")),
        Basic(words: ["louder", "a little louder", "a bit louder", "make it louder", "volume up", "turn it up", "turn it up a little", "turn it up a bit", "turn up the volume", "turn the volume up", "turn the volume up a little", "turn the volume up a bit", "más alto", "un poco más alto", "sube el volumen", "sube un poco el volumen", "súbele", "súbele al volumen", "súbele un poco", "súbele un poquito"],
              say: "Turned it up", commands: volume("+ 12")),
        Basic(words: ["quieter", "a little quieter", "a bit quieter", "make it quieter", "volume down", "turn it down", "turn it down a little", "turn it down a bit", "turn down the volume", "turn the volume down", "turn the volume down a little", "turn the volume down a bit", "lower the volume", "más bajo", "un poco más bajo", "baja el volumen", "baja un poco el volumen", "bájale", "bájale al volumen", "bájale un poco", "bájale un poquito"],
              say: "Turned it down", commands: volume("- 12")),
        // Under 12 it may be out of ten, or a joke about eleven.
        Basic(words: ["volume *", "volume to *", "volume at *", "set volume to *", "set the volume to *", "set the volume at *", "put the volume at *", "put the volume to *", "turn the volume to *", "turn the volume up to *", "turn the volume down to *", "turn up the volume to *", "turn down the volume to *", "change the volume to *",
                      "volumen *", "volumen a *", "volumen al *", "el volumen al *", "pon el volumen a *", "pon el volumen al *", "pon el volumen en *", "sube el volumen a *", "sube el volumen al *", "baja el volumen a *", "baja el volumen al *"],
              say: "Volume at *%", commands: [script("set volume output volume *")], fill: { number($0, in: 12...100) }),
        Basic(words: ["mute", "mute it", "mute the sound", "mute my mac", "mute my computer", "turn off the sound", "turn the sound off", "silencio", "silencia", "quita el sonido", "silencia el sonido"], say: "Muted", commands: [script("set volume with output muted")]),
        Basic(words: ["unmute", "unmute it", "unmute the sound", "unmute my mac", "unmute my computer", "turn on the sound", "turn the sound on", "turn the sound back on", "pon el sonido", "activa el sonido"], say: "Sound is on", commands: [script("set volume without output muted")]),
        Basic(words: ["dark mode", "turn on dark mode", "turn dark mode on", "dark mode on", "switch to dark mode", "change to dark mode", "enable dark mode", "modo oscuro", "pon el modo oscuro", "activa el modo oscuro", "cambia a modo oscuro", "cambia al modo oscuro", "ponlo en modo oscuro"], say: "Dark mode is on", commands: dark(true)),
        Basic(words: ["light mode", "turn off dark mode", "turn dark mode off", "dark mode off", "switch to light mode", "change to light mode", "turn on light mode", "go back to light mode", "disable dark mode", "modo claro", "pon el modo claro", "activa el modo claro", "cambia a modo claro", "cambia al modo claro", "ponlo en modo claro", "quita el modo oscuro", "desactiva el modo oscuro"], say: "Dark mode is off", commands: dark(false)),
        timer("minutes", "minute", "minuto"), timer("seconds", "second", "segundo"), timer("hours", "hour", "hora"),
        Basic(words: ["open *", "open up *", "launch *", "open the * app", "open my * app", "abre *", "abrir *", "ábreme *"], say: "Opened *", commands: ["open -a '*'"], fill: { Toolbox.app(called: $0) }),
        Basic(words: ["what time is it", "what's the time", "qué hora es"], say: "{output}", commands: ["date '+\(Locale.current.hourCycle == .oneToTwelve ? "%-I:%M %p" : "%H:%M")'"]),
        Basic(words: ["what time is it in *", "what's the time in *", "qué hora es en *"], say: "{output}", commands: ["TZ=* date '+%H:%M, %A'"], fill: { zones[$0] }),
        Basic(words: ["how much battery do I have", "how much battery do I have left", "how much battery is left", "what's my battery at", "battery level", "cuánta batería tengo", "cuánta batería me queda", "cuánta batería queda"], say: "{output}", commands: ["pmset -g batt | grep -Eo '[0-9]+%'"]),
        Basic(words: ["", " on this mac", " on my mac", " on my computer"].flatMap { mac in ["how much space do I have", "how much space do I have left", "how much free space do I have", "how much disk space do I have", "how much disk space do I have left", "how much storage do I have left"].map { $0 + mac } }
              + ["how much space is left on this mac", "how much space is left on my mac"] + ["", " en el disco", " en este mac", " en el mac", " en mi computador"].flatMap { mac in ["cuánto espacio me queda", "cuánto espacio tengo", "cuánto espacio libre tengo", "cuánto espacio libre me queda"].map { $0 + mac } },
              say: "{output} free", commands: ["df -H / | awk 'NR==2 {sub(/[A-Z]/, \" &\", $4); print $4 \"B\"}'"]),
    ]

    private static let heard = all.map { basic in (basic, Set(basic.words.map(bare))) }

    /// `open`: the apps that are open. `exactly`: no numbers or names, which can be misheard, or be the answer to a question.
    static func known(_ request: String, open: [String], exactly: Bool = false) -> Recipes.Entry? {
        if let one = one(request, open: open, exactly: exactly) { return one }
        // "Dark mode, and mute the sound": when it knows each of them, and none has something to say.
        let parts = request.split(separator: /(?i)[,.]?\s+(and|y)\s+(then\s+|luego\s+)?/).map { one(String($0), open: open, exactly: exactly) }
        guard parts.count == 2, let first = parts[0], let second = parts[1], ![first, second].contains(where: { $0.say!.contains("{output}") || $0.command.hasSuffix("&") }) else { return nil }
        return .init(request: request, command: first.command + " && " + second.command, say: first.say! + " | " + second.say!)
    }

    /// "Pause", "skip this", "resume": of what?
    static func isLoose(_ request: String) -> Bool {
        guard let known = one(request, open: ["Spotify", "Music"], exactly: true) else { return false }
        return known.command.contains(/to (next|previous) track|to (pause|play)\b/) && !plain(request).contains(/song|track|music|spotify|cancion|musica/)
    }

    private static func one(_ request: String, open: [String], exactly: Bool) -> Recipes.Entry? {
        let said = plain(request.replacing("*", with: " "))
        var value = ""
        guard let basic = heard.first(where: { basic, words in
            words.contains(said) || !exactly && words.contains { phrase in
                guard let k = phrase.firstIndex(of: "*") else { return false }
                let before = phrase[..<k], after = phrase[phrase.index(after: k)...]
                guard said.count > phrase.count - 1, said.hasPrefix(before), said.hasSuffix(after), let found = basic.fill(String(said.dropFirst(before.count).dropLast(after.count))) else { return false }
                value = found
                return true
            }
        })?.0 else { return nil }
        return basic.commands.first { command in command.matches(of: /application "([^"]+)"/).allSatisfy { $0.1 == "System Events" || open.contains(String($0.1)) } }
            .map { .init(request: request, command: filled($0, with: value), say: filled(basic.say, with: value)) }
    }

    private static func filled(_ text: String, with value: String) -> String {
        text.replacing("*", with: value).replacing(/\b1 (minute|second|hour)s\b/) { "1 \($0.1)" }
    }

    /// Without capitals, accents, punctuation and politeness.
    private static func plain(_ text: String) -> String {
        bare(bare(text).replacing(/\b((can|could|would|will) you|for me|right now|now|also|just|please|ditto|hey|ok|okay|um|uh|percent|per cent|por ciento|puedes|podrias|ahora mismo|ahora|por favor|oye)\b/, with: "")).replacing(/^(and|y)\s/, with: "")
    }

    private static func bare(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter && !$0.isNumber && $0 != "*" }.joined(separator: " ")
    }

    // MARK: Numbers and names

    /// "35", "thirty five" or "treinta y cinco".
    private static func number(_ words: String, in range: ClosedRange<Int>) -> String? { (Int(words) ?? spelled[words]).flatMap { range.contains($0) ? String($0) : nil } }

    private static let spelled: [String: Int] = {
        var all: [String: Int] = [:]
        for language in ["en", "es"] {
            let speller = NumberFormatter()
            (speller.locale, speller.numberStyle) = (Locale(identifier: language), .spellOut)
            for n in 0...100 { if let words = speller.string(from: n as NSNumber) { all[bare(words)] = n } }
        }
        return all
    }()

    /// The cities that have a time zone of their own, by their name in English or Spanish. The ones further down in a country's list,
    /// like Argentina's Córdoba, often share their name with another city.
    private static let zones: [String: String] = {
        let ids = TimeZone.knownTimeZoneIdentifiers.filter { $0.split(separator: "/").count == 2 }, name = DateFormatter()
        (name.locale, name.dateFormat) = (Locale(identifier: "es"), "VVV")
        let own = ids.map { (bare(String($0.split(separator: "/")[1])), $0) }, spanish = ids.map { id in
            name.timeZone = TimeZone(identifier: id)
            return (bare(name.string(from: Date())), id)
        }
        return Dictionary(own + spanish) { first, _ in first }
    }()
}
