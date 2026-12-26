import AVFoundation
import Foundation
import Testing
@testable import DittoCore

struct FilmTests {
    /// Seconds of a voice, or of the hum of a room.
    private func sound(_ parts: [(seconds: Double, talks: Bool)]) -> [Float] {
        parts.flatMap { part in (0..<Int(part.seconds * Sound.rate)).map { i in (part.talks ? 0.2 : 0.002) * sin(Float(i) * 0.1) } }
    }

    @Test func pausesAreCutAndBreathsStay() {
        let parts = Film.spoken(sound([(2, false), (1, true), (0.3, false), (1, true), (3, false), (1, true), (1, false)]), length: 9.3)
        #expect(parts.count == 2)
        #expect(abs(parts[0].lowerBound - 1.88) < 0.05 && abs(parts[0].upperBound - 4.5) < 0.05)
        #expect(abs(parts[1].lowerBound - 7.18) < 0.05 && abs(parts[1].upperBound - 8.5) < 0.05)
    }

    @Test func aClickIsNotTalking() {
        #expect(Film.spoken(sound([(2, false), (0.05, true), (2, false), (1, true), (1, false)]), length: 6.05).count == 1)
    }

    @Test func allOfItStaysWhenNobodyPausesOrTalks() {
        #expect(Film.spoken(sound([(5, true)]), length: 5) == [0...5])
        #expect(Film.spoken(sound([(5, false)]), length: 5) == [0...5])
        #expect(Film.spoken([], length: 5) == [0...5])
    }

    @Test func whatChangesOnAScreenStays() {
        // Still, then files that move at 3 seconds, then only a small thing that turns.
        let screen = (0..<100).map { (time: Double($0) / 10, part: (30...34).contains($0) ? 0.02 : $0 > 60 ? 0.0006 : 0) }
        let moves = Film.moves(screen, length: 10)
        #expect(moves?.count == 1 && abs(moves![0].lowerBound - 2.7) < 0.01 && abs(moves![0].upperBound - 3.9) < 0.01)
        #expect(Film.moves((0..<100).map { (time: Double($0) / 10, part: 0.01) }, length: 10) == nil)  // a camera
        #expect(Film.together([5...6, 1...2, 2.1...3], length: 9) == [1...3, 5...6])
        #expect(Film.spoken(sound([(5, false)]), length: 5, orNothing: true).isEmpty)
    }

    @Test func captionsAreAFewWordsAndLightUpOneByOne() {
        let words = ["You", "hold", "a", "key.", "And", "say", "it."].enumerated().map { Film.Word(text: $1, start: Double($0), end: Double($0) + 0.8) }
        let titles = Film.titles(words)
        #expect(titles.map(\.words.count) == [4, 4, 4, 4, 3, 3, 3])
        #expect(titles.map(\.bright) == [0, 1, 2, 3, 0, 1, 2])
        // The last one stays a moment longer, but never over the next.
        #expect(titles[3].time == 3..<4 && abs(titles[6].time.upperBound - 7.0) < 0.001)
    }

    @Test func aCapCutProjectHasTheSameCutsAndWords() throws {
        let clip = URL(filePath: "/tmp/talk.mov"), said = ["You", "hold", "a", "key.", "And", "say", "it."].enumerated().map { Film.Word(text: $1, start: Double($0) / 2, end: Double($0) / 2 + 0.4) }
        let cuts = Film.Cuts(parts: [(clip, 1...3), (clip, 6...7.5)], words: said, size: CGSize(width: 1920, height: 1080), rate: 30)
        let project = CapCut.project(cuts, named: "talk"), tracks = try #require(project["tracks"] as? [[String: Any]])
        let clips = try #require(tracks[0]["items"] as? [[String: Any]]), lines = try #require(tracks[1]["items"] as? [[String: Any]])
        #expect(clips.map { $0["start"] as? Double } == [0, 2] && clips.map { $0["sourceStart"] as? Double } == [1, 6] && clips.map { $0["duration"] as? Double } == [2, 1.5])
        #expect(lines.map { $0["text"] as? String } == ["You hold a key.", "And say it."])
        #expect(JSONSerialization.isValidJSONObject(project))
        // Nobody talks: no empty track, which it wouldn't take.
        #expect((CapCut.project(.init(parts: cuts.parts, words: [], size: cuts.size, rate: 30), named: "talk")["tracks"] as? [Any])?.count == 1)
    }

    @Test func aSongIsAClipOfItsOwnInCapCut() throws {
        let clip = URL(filePath: "/tmp/talk.mov"), song = Film.Song(file: URL(filePath: "/tmp/sunny day.mp3"), length: 4, volume: 0.25, fade: 1.5)
        let project = CapCut.project(.init(parts: [(clip, 0...6), (clip, 8...12)], words: [], size: CGSize(width: 1920, height: 1080), rate: 30, song: song), named: "talk")
        let tracks = try #require(project["tracks"] as? [[String: Any]]), plays = try #require(tracks.last?["items"] as? [[String: Any]]), fade = try #require((project["operations"] as? [[String: Any]])?.first)
        // Ten seconds of video and four of song: it starts again, and stops with the video.
        #expect(tracks.count == 2 && tracks[1]["type"] as? String == "audio" && plays.map { $0["start"] as? Double } == [0, 4, 8] && plays.map { $0["duration"] as? Double } == [4, 4, 2])
        #expect(plays.allSatisfy { $0["volume"] as? Double == 0.25 } && fade["target"] as? String == plays[2]["ref"] as? String && fade["fadeOut"] as? Double == 1.5)
        #expect(JSONSerialization.isValidJSONObject(project))
    }

    @Test func aSongStaysUnderAVoice() {
        let voice = sound([(2, true), (3, false), (2, true)]), song = (0..<Int(5 * Sound.rate)).map { 0.5 * sin(Float($0) * 0.05) }
        let quiet = Film.volume(of: song, under: voice)
        #expect(quiet > 0.05 && quiet < 0.12)
        // Nobody talks, or there's no sound at all: then the song is what's heard.
        #expect(Film.volume(of: song, under: sound([(4, false)])) == 0.8 && Film.volume(of: song, under: []) == 0.8)
        #expect(Film.volume(of: [], under: voice) <= 0.8)
    }

    @Test(.timeLimit(.minutes(1))) func stepsAreShownAsTheyComeAndNothingElseIs() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).txt")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        actor Seen { var all: [Film.Step] = []; func add(_ s: Film.Step) { all.append(s) } }
        let seen = Seen(), following = Task { await Film.Step.follow(file) { await seen.add($0) } }
        try Data("Cutting the silences\nPress the key to pay\n".utf8).write(to: file)
        while await seen.all.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try Data("Cutting the silences\nPress the key to pay\nAdding captions\n".utf8).write(to: file)
        while await seen.all.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        following.cancel()
        #expect(await seen.all == [.cutting, .captions])
    }

    @Test func eachClipStartsASentence() {
        let heard = [Film.Word(text: "Mac", start: 1, end: 1.4), Film.Word(text: "to", start: 1.4, end: 1.8), Film.Word(text: "rename", start: 1.8, end: 2.6), Film.Word(text: "these,", start: 2.6, end: 2.9), Film.Word(text: "and", start: 3.2, end: 3.6)]
        let fitted = Film.fit(heard, clips: [0, 2, 3])
        #expect(fitted.map(\.text) == ["Mac", "to.", "Rename", "these.", "And"])
        #expect(fitted[2].start == 2 && fitted[1].end <= 2)
        #expect(Film.titles(fitted).allSatisfy { $0.words.count <= 2 })
        #expect(Film.fit(heard, clips: [0]).map(\.text) == ["Mac", "to", "rename", "these,", "and"])
    }

    @Test func aWordStartsWhenItIsSaid() {
        #expect(Film.onTime(.init(text: "And", start: 1, end: 3)).start == 2.57)
        #expect(Film.onTime(.init(text: "receipts", start: 1, end: 1.5)).start == 1)
    }

    @Test func sizesPeopleShare() {
        #expect(Film.canvas(CGSize(width: 2560, height: 1664), vertical: false) == CGSize(width: 1920, height: 1248))
        #expect(Film.canvas(CGSize(width: 1080, height: -1920), vertical: false) == CGSize(width: 1080, height: 1920))
        #expect(Film.canvas(CGSize(width: 1920, height: 1080), vertical: true) == CGSize(width: 1080, height: 1920))
    }

    @Test func neverWritesOverAFileOrInAPrivateFolder() async throws {
        let there = FileManager.default.temporaryDirectory.appending(path: "ditto-\(UUID().uuidString).mp4")
        try Data("x".utf8).write(to: there)
        defer { try? FileManager.default.removeItem(at: there) }
        await #expect(throws: (any Error).self) { try await Film([there]).save(to: there, locale: Locale(identifier: "en-US")) }
        await #expect(throws: (any Error).self) { try await Film([there]).save(to: URL(filePath: NSHomeDirectory() + "/.ssh/new.mp4"), locale: Locale(identifier: "en-US")) }
        #expect(try Data(contentsOf: there) == Data("x".utf8))
    }

    /// The middle of a video's first picture, as it's shown.
    private func grey(of file: URL) async throws -> Int {
        let image = try await AVAssetImageGenerator(asset: AVURLAsset(url: file)).image(at: .zero).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let one = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        one.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(pixel[1])
    }

    /// A small dark video without sound.
    private func dark(_ clip: URL, frames count: Int) async throws {
        let writer = try AVAssetWriter(outputURL: clip, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240, AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, 40, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        for i in 0..<count {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            frames.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }

    @Test(.timeLimit(.minutes(1))) func coloursComeOutAsTheyWentIn() async throws {
        let folder = temporary("colours"), clip = folder.appending(path: "dark.mp4"), new = folder.appending(path: "new.mp4")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await dark(clip, frames: 15)
        _ = try await Film([clip]).save(to: new, locale: Locale(identifier: "en-US"))
        let (before, after) = (try await grey(of: clip), try await grey(of: new))
        #expect(abs(before - after) <= 2, "\(before) came out as \(after)")
    }

    /// Two seconds of video and less than one of song, so it has to start again, and fade out at the end.
    @Test(.timeLimit(.minutes(1))) func aSongGoesUnderTheWholeVideo() async throws {
        let folder = temporary("song"), clip = folder.appending(path: "dark.mp4"), song = folder.appending(path: "sunny day.wav"), new = folder.appending(path: "new.mp4")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await dark(clip, frames: 60)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)), notes = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 30870))
        notes.frameLength = 30870
        for i in 0..<30870 { notes.floatChannelData![0][i] = 0.5 * sin(Float(i) * 0.06) }
        // Closed before it's read, which is when the file is whole.
        do { try AVAudioFile(forWriting: song, settings: format.settings).write(from: notes) }
        var film = Film([clip]), given: Film.Song?
        film.music = song
        let did = try await film.save(to: new, locale: Locale(identifier: "en-US")) { given = $0.song }
        let sound = try await Film.samples(of: AVURLAsset(url: new)), second = Int(Sound.rate)
        func loud(_ part: Range<Int>) -> Float { (sound[part].reduce(0) { $0 + $1 * $1 } / Float(part.count)).squareRoot() }
        try #require(sound.count > second * 19 / 10)
        #expect(did.contains("with sunny day.wav as the music") && given?.volume == 0.8 && abs((given?.length ?? 0) - 0.7) < 0.01)
        #expect(loud(second / 4..<second / 2) > 0.2 && loud(second..<second * 5 / 4) > 0.2 && loud(second * 185 / 100..<second * 19 / 10) < 0.12)
        film.music = clip
        await #expect(throws: (any Error).self) { try await film.save(to: folder.appending(path: "other.mp4"), locale: Locale(identifier: "en-US")) }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "other.mp4").path))
    }
}
