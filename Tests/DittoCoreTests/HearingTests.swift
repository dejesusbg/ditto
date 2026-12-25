import AVFoundation
import Foundation
import Testing
@testable import DittoCore

@Suite struct HearingTests {
    /// A Mac with a made-up `mlx_whisper`, whose Python answers the way `body` says.
    struct Mac {
        let home = temporary("whisper")
        var path: String { home.appending(path: "bin").path }
        func file(_ name: String, _ text: String, runs: Bool = false) throws {
            let file = home.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
            if runs { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
        }
        init(python body: String = "", model: String = "whisper-large-v3-turbo") throws {
            try file("venv/bin/python3", "#!/bin/sh\n\(body)\n", runs: true)
            try file("bin/mlx_whisper", "#!\(home.path)/venv/bin/python3\nimport sys\n", runs: true)
            let saved = ".cache/huggingface/hub/models--mlx-community--\(model)/snapshots/abc/"
            try file(saved + "config.json", "{}")
            try file(saved + "weights.safetensors", "x")
        }
        var place: Whisper.Place? { Whisper.find(in: path, home: home) }
    }

    /// Reads the line about the recording and the recording itself, like the real one.
    static let reads = #"read -r line; id=$(echo "$line" | sed 's/.*"id":\([0-9]*\).*/\1/'); n=$(echo "$line" | sed 's/.*"bytes":\([0-9]*\).*/\1/'); got=$(head -c "$n" | wc -c | tr -d ' ')"#

    @Test func findsTheUsersOwn() throws {
        let mac = try Mac()
        #expect(mac.place?.python == mac.home.path + "/venv/bin/python3")
        #expect(mac.place?.model.lastPathComponent == "abc")
        #expect(Whisper.find(in: "/usr/bin", home: mac.home) == nil)
        #expect(try Mac(model: "whisper-tiny").place == nil)
        try FileManager.default.removeItem(at: mac.home.appending(path: ".cache"))
        #expect(mac.place == nil)
    }

    @Test func hearsTheRecordingWithTheNames() async throws {
        let mac = try Mac(python: "while true; do \(Self.reads); [ -n \"$n\" ] || exit; case \"$line\" in *Mitski*) name=Mitski;; esac; echo \"{\\\"id\\\":$id,\\\"text\\\":\\\" $got $name\\\",\\\"repeats\\\":1.0}\"; done")
        let whisper = Whisper()
        defer { whisper.stop() }
        #expect(await whisper.hear([0, 0], language: "en", names: []) == nil)  // not awake
        whisper.wake(try #require(mac.place))
        #expect(await whisper.hear([Float](repeating: 0, count: 50_000), language: "en", names: ["Mitski"]) == .init(text: "200000 Mitski", repeats: 1))
        #expect(await whisper.hear([1], language: nil, names: [])?.text.hasPrefix("4") == true)
    }

    /// Apple's words are there already, so nobody waits for one that's stuck, gone or not needed.
    @Test func neverHoldsUpARequest() async throws {
        let stuck = Whisper(), gone = Whisper()
        defer { stuck.stop(); gone.stop() }
        stuck.wake(try #require(try Mac(python: "sleep 30").place))
        let started = Date()
        #expect(await stuck.hear([0], language: "en", names: [], within: .milliseconds(200)) == nil)
        let task = Task { await stuck.hear([0], language: "en", names: [], within: .seconds(20)) }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        #expect(await task.value == nil)
        gone.wake(try #require(try Mac(python: "\(Self.reads); exit 1").place))
        #expect(await gone.hear([0], language: "en", names: [], within: .seconds(20)) == nil)
        #expect(Date().timeIntervalSince(started) < 15)
    }

    @Test func letsGoOfTheMemory() async throws {
        let whisper = Whisper(idle: .milliseconds(100))
        whisper.wake(try #require(try Mac(python: "\(Self.reads); echo late").place))
        try await Task.sleep(for: .milliseconds(500))
        #expect(await whisper.hear([0], language: "en", names: []) == nil)
    }

    @Test func applesWordsStayWhenWhispersCantBeRight() {
        let apple = "play pink in the night"
        #expect(Whisper.pick(apple, .init(text: "Play Pink in the Night.", repeats: 0.9)) == "Play Pink in the Night.")
        #expect(Whisper.pick(apple, nil) == apple)
        // It missed the soft ending, which changes everything. Without the ums it's still all there.
        let all = "Delete the old screenshots but keep the ones from today"
        #expect(Whisper.pick(all, .init(text: "Delete the old screenshots.", repeats: 1)) == all)
        #expect(Whisper.pick("um can you uh open notes", .init(text: "Can you open Notes?", repeats: 1)) == "Can you open Notes?" && Whisper.pick("skip this uh song", .init(text: "Skip this", repeats: 1)) == "Skip this")
        #expect(Whisper.pick(apple, .init(text: "", repeats: 0)) == apple)
        #expect(Whisper.pick(apple, .init(text: "Play play play play", repeats: 3)) == apple)
        #expect(Whisper.pick("yes", .init(text: "Thank you for watching, and don't forget to subscribe to the channel", repeats: 1)) == "yes")
    }

    @Test func soundIsWhatWhisperTakes() throws {
        func buffer(_ rate: Double) -> AVAudioPCMBuffer {
            let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)!, frameCapacity: 2)!
            b.frameLength = 2
            (b.int16ChannelData![0][0], b.int16ChannelData![0][1]) = (16384, -32768)
            return b
        }
        let sound = Sound()
        sound.add(buffer(16000)); sound.add(buffer(48000))
        #expect(sound.samples == [0.5, -1])
    }

    @Test func nineIs9() {
        let (en, es) = (Locale(identifier: "en_US"), Locale(identifier: "es_MX"))
        for (a, b, l) in [("Call them at nine.", "call them at 9", en), ("twenty-five minutes", "25 minutes", en), ("Pon una alarma a las siete", "Pon una alarma a las 7.", es)] { #expect(Listener.areSame(a, b, in: l), "\(a)") }
        for (a, b) in [("at 9", "at 9:30"), ("fifteen", "50"), ("2.5 cm", "25 cm"), ("30%", "30"), ("volume to 30%", "volume to 50%"), ("room 9b", "room nine b"), ("at 9", "at 10"), ("2-5", "25"), ("what is -5", "what is 5")] { #expect(!Listener.areSame(a, b, in: en), "\(a)") }
    }

    /// A tenth of a second at each loudness: after which of them it was noticed that the voice stopped, and whether there was more.
    private func heard(_ levels: [Float], _ click: Bool = false) -> (stops: [Int], more: Bool) {
        let sound = Sound()
        let stops = levels.indices.filter { i in
            let b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!, frameCapacity: 1600)!
            b.frameLength = 1600
            for j in 0..<1600 { b.floatChannelData![0][j] = (j.isMultiple(of: 2) ? 1 : -1) * (click && i == levels.count - 1 && j < 160 ? 0.3 : levels[i]) }
            return sound.add(b)
        }
        return (stops, sound.hasMore)
    }

    /// Once, a fifth of a second after it does, whatever the room.
    @Test func noticesWhenTheVoiceStops() {
        #expect(heard([0.001, 0.001, 0.2, 0.1, 0.001, 0.2, 0.001, 0.001, 0.001, 0.001]).stops == [7])
        #expect(heard([0.2, 0.001, 0.001, 0.1, 0.001, 0.001]).stops == [2, 5])
        #expect(heard([0.02, 0.0001, 0.0001]).stops == [2])
        // Nobody spoke yet, softer words, and a loud room: then it only starts when the key is up, as always.
        for never: [Float] in [[0.001, 0.001, 0.001, 0.001], [0.2, 0.03, 0.03, 0.03], [0.05, 0.02, 0.02, 0.02]] { #expect(heard(never).stops == []) }
    }

    /// "Delete the old screenshots", and then very softly: "but keep the ones from today".
    @Test func softWordsAfterAPauseAreHeard() {
        for tail: [Float] in [[0.001, 0.001], [0.015, 0.001]] { #expect(heard([0.2] + tail + [0.008, 0.008, 0.001]).more) }
        #expect(!heard([0.2, 0.001, 0.001, 0.001, 0.002, 0.001]).more && !heard([0.2, 0.001, 0.001, 0.001, 0.001], true).more)
    }

    @Test func learnsNames() async throws {
        let names = Names(file: temporary("names").appending(path: "names.txt"))
        for bad in ["", "x", "1234", String(repeating: "a", count: 41), "one two three four five six seven"] { #expect(!names.add(bad), "\(bad)") }
        for n in 0..<50 { names.add("Name\(n)") }
        names.add("name20"); names.add("“Mitski”")
        #expect(names.all().count == Names.most && names.all().suffix(2) == ["name20", "Mitski"] && !names.all().contains("Name20"))
        #expect(names.remove("mitski") && !names.remove("mitski"))
    }

    /// What was heard, what was used, and what that teaches.
    @Test func learnsFromWhatItUsed() async throws {
        let cases: [(String, String, [String])] = [
            ("Play Pink in the Night by Misky.", "spotify-find \"Pink in the Night\" \"Mitski\"", ["Mitski"]),
            ("play california and me by lafee", "spotify-find \"California and Me\" Laufey", ["Laufey"]),
            ("play it by Mitski", "spotify-find 'Pink in the Night' Mitski", []),
            ("make a note about milk and remind me", "tell application \"Notes\" and \"Reminders\"", []),
            ("what time is it in tokio", "TZ=Asia/Tokyo date", ["Tokyo"]),
            ("open the download folder", "open ~/Downloads", []),
            ("pon algo de rosalia", "spotify-find Malamente Rosalía", []),
        ]
        for (said, used, names) in cases { #expect(Names.corrected(said, in: [used]) == names, "\(said)") }
        for (said, shown, names) in [("make a gif of this", "Made trip.gif | in Downloads", []), ("rename it and make a copy", "Renamed. Made a copy", []), ("who sings it, misky?", "It's by Mitski", ["Mitski"])] {
            #expect(Names.corrected(said, in: [], shown: shown) == names, "\(said)")
        }
        #expect(Names.distance("misky", "mitski") == 2 && Names.distance("", "abc") == 3)
        let folder = temporary("learned")
        var r = Runner(box: Toolbox(tools: [], apps: []), shell: Shell(path: "/usr/bin:/bin"), recipes: Recipes(file: folder.appending(path: "w.jsonl")), setups: SetupStore(file: folder.appending(path: "s.json")))
        r.names = Names(file: folder.appending(path: "names.txt"))
        // A command that failed teaches nothing.
        _ = await r.run("say hi to misky", session: FakeSession(["RUN: Looking\ngrep Misko /dev/null", "LAST: Said it\necho Mitski"]), ask: { _, _ in .no })
        #expect(r.names.all() == ["Mitski"])
    }
}
