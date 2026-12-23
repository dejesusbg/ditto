import Foundation

/// The few things everybody asks for, which Ditto knows from the first day: they're done at once, without the model.
/// Only these exact words, in English and Spanish. Anything else is for the model.
enum Basics {
    private struct Basic {
        var words: Set<String>
        var say: String
        /// The first one whose app is open.
        var commands: [String]
    }

    private static func script(_ line: String) -> String { "osascript -e '\(line)'" }
    private static func players(_ what: String) -> [String] { ["Spotify", "Music"].map { script("tell application \"\($0)\" to \(what)") } }
    private static func volume(_ change: String) -> [String] { [script("set volume output volume ((output volume of (get volume settings)) \(change))")] }
    private static func dark(_ on: Bool) -> [String] { [script("tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")] }

    private static let all = [
        Basic(words: ["skip", "skip this", "skip song", "skip this song", "skip the song", "next song", "next track", "play the next song", "siguiente canción", "salta la canción", "salta esta canción", "pasa la canción", "pasa esta canción", "cambia la canción"],
              say: "Skipped", commands: players("next track")),
        Basic(words: ["previous song", "previous track", "play the previous song", "go back a song", "canción anterior", "la canción anterior", "pon la canción anterior"], say: "Back a song", commands: players("previous track")),
        Basic(words: ["pause", "pause music", "pause the music", "pause the song", "pause spotify", "stop the music", "pausa", "pausa la música", "pausa la canción", "para la música", "quita la música"], say: "Paused", commands: players("pause")),
        Basic(words: ["resume", "resume the music", "resume the song", "unpause", "unpause the music", "play music again", "continúa la música", "sigue con la música", "reanuda la música"], say: "Playing", commands: players("play")),
        Basic(words: ["what song is this", "what's this song", "what's playing", "what is playing", "what's this song called", "who sings this", "who's singing", "qué canción es esta", "qué canción es", "qué está sonando", "qué suena", "quién canta"],
              say: "{output}", commands: players("(get name of current track) & \", by \" & (get artist of current track)")),
        Basic(words: ["louder", "a little louder", "a bit louder", "make it louder", "volume up", "turn it up", "turn it up a little", "turn it up a bit", "turn up the volume", "turn the volume up", "más alto", "un poco más alto", "sube el volumen", "súbele", "súbele al volumen", "súbele un poco"],
              say: "Turned it up", commands: volume("+ 12")),
        Basic(words: ["quieter", "a little quieter", "a bit quieter", "make it quieter", "volume down", "turn it down", "turn it down a little", "turn it down a bit", "turn down the volume", "turn the volume down", "más bajo", "un poco más bajo", "baja el volumen", "bájale", "bájale al volumen", "bájale un poco"],
              say: "Turned it down", commands: volume("- 12")),
        Basic(words: ["mute", "mute it", "mute the sound", "mute my mac", "silencio", "silencia", "quita el sonido", "silencia el sonido"], say: "Muted", commands: [script("set volume with output muted")]),
        Basic(words: ["unmute", "unmute it", "unmute the sound", "unmute my mac", "pon el sonido", "activa el sonido"], say: "Sound is on", commands: [script("set volume without output muted")]),
        Basic(words: ["dark mode", "turn on dark mode", "turn dark mode on", "dark mode on", "switch to dark mode", "modo oscuro", "pon el modo oscuro", "activa el modo oscuro"], say: "Dark mode is on", commands: dark(true)),
        Basic(words: ["light mode", "turn off dark mode", "turn dark mode off", "dark mode off", "switch to light mode", "modo claro", "pon el modo claro", "quita el modo oscuro", "desactiva el modo oscuro"], say: "Dark mode is off", commands: dark(false)),
    ]

    /// `open`: the apps that are open.
    static func known(_ request: String, open: [String]) -> Recipes.Entry? {
        let said = plain(request)
        guard let basic = all.first(where: { $0.words.contains { plain($0) == said } }) else { return nil }
        return basic.commands.first { command in command.matches(of: /application "([^"]+)"/).allSatisfy { $0.1 == "System Events" || open.contains(String($0.1)) } }
            .map { .init(request: request, command: $0, say: basic.say) }
    }

    /// Without capitals, accents, punctuation and politeness.
    private static func plain(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }.filter { !["and", "now", "also", "please", "ditto", "hey", "ok", "okay", "y", "ahora", "por", "favor", "oye"].contains($0) }.joined(separator: " ")
    }
}
