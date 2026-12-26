import AppKit
@preconcurrency import AVFoundation
import CoreImage

/// Edits videos of someone talking, with what macOS has: puts clips one after another, cuts the silences, writes
/// captions and puts music under it. It always makes a new file. `ditto-cli video`, and `video-edit` for the model.
public struct Film: Sendable {
    public var clips: [URL]
    public var cutsSilence = false
    public var captions = false
    /// 9:16, for a phone. What doesn't fit gets a blurred background.
    public var vertical = false
    /// A song under all of it. If it's shorter than the video, it starts again.
    public var music: URL?
    public init(_ clips: [URL]) { self.clips = clips }

    /// A word that's said, and when.
    struct Word: Sendable, Equatable, Decodable {
        var text: String
        var start: Double
        var end: Double
    }

    /// What it's made of, for a project in another editor.
    public struct Cuts: Sendable {
        var parts: [(clip: URL, time: ClosedRange<Double>)]
        var words: [Word]
        var size: CGSize
        var rate: Int
        var song: Song? = nil
    }

    struct Song: Sendable {
        var file: URL
        var length: Double
        var volume: Float
        var fade: Double
    }

    /// What it's doing, for the pill. A command can only show these there, never words of its own.
    public enum Step: String, Sendable, CaseIterable {
        case closing = "Closing CapCut", cutting = "Cutting the silences", captions = "Adding captions", music = "Adding music", project = "Making the CapCut project", saving = "Saving the video"

        static let file = "DITTO_STEPS"
        /// Tells the Ditto that runs this command.
        public func tell() {
            guard let path = ProcessInfo.processInfo.environment[Self.file], let file = FileHandle(forWritingAtPath: path) else { return }
            defer { try? file.close() }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf: Data((rawValue + "\n").utf8))
        }

        /// Calls `show` with each step a command gets to, until it's cancelled.
        static func follow(_ file: URL, show: @Sendable (Step) async -> Void) async {
            var shown = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let told = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").compactMap { Step(rawValue: String($0)) } ?? []
                for step in told.dropFirst(shown) where !Task.isCancelled {
                    await show(step)
                    // Long enough to read, also when the work itself takes less.
                    try? await Task.sleep(for: .milliseconds(700))
                }
                shown = told.count
            }
        }
    }

    /// Returns what it did, in a few words. `project` gets the cuts and the words once they're known.
    public func save(to file: URL, locale: Locale, whisper: Whisper? = nil, names: [String] = [], project: ((Cuts) async throws -> Void)? = nil) async throws -> String {
        guard !FileManager.default.fileExists(atPath: file.path) else { throw SessionError.failed("\(file.path) is already there. Pick another name") }
        guard Private.kind(of: file.path) == nil, !Private.isStartup(file.path) else { throw SessionError.failed("Not there") }
        guard !clips.isEmpty else { throw SessionError.failed("Which videos?") }
        // Before any work, so nobody waits for a video and then hears it can't be done.
        let songAsset = music.map { AVURLAsset(url: $0) }, song = try? await songAsset?.loadTracks(withMediaType: .audio).first
        if let music, song == nil { throw SessionError.failed("Nothing was made: \(music.lastPathComponent) isn't a song that macOS can play") }
        let film = AVMutableComposition()
        var scenes: [Scene] = [], end = CMTime.zero, uncut = 0.0, size = CGSize.zero, rate: Float = 30, showsScreen = false
        var kept: [(clip: URL, time: ClosedRange<Double>)] = []
        if cutsSilence { Step.cutting.tell() }
        for clip in clips {
            let asset = AVURLAsset(url: clip)
            guard let picture = try? await asset.loadTracks(withMediaType: .video).first else { throw SessionError.failed("\(clip.lastPathComponent) isn't a video that macOS can open") }
            let (natural, turned, all, fps) = try await picture.load(.naturalSize, .preferredTransform, .timeRange, .nominalFrameRate)
            let sound = try await asset.loadTracks(withMediaType: .audio).first
            if size == .zero { size = Self.canvas(natural.applying(turned), vertical: vertical) }
            rate = max(rate, min(fps, 60))
            uncut += all.duration.seconds
            var parts = [0...all.duration.seconds]
            if cutsSilence || captions, let moves = try await Self.moves(in: asset, picture) {
                showsScreen = true
                if cutsSilence { parts = Self.together(Self.spoken(sound == nil ? [] : try await Self.samples(of: asset), length: all.duration.seconds, orNothing: true) + moves, length: all.duration.seconds) }
            } else if cutsSilence, sound != nil { parts = Self.spoken(try await Self.samples(of: asset), length: all.duration.seconds) }
            // A track of its own for each clip, so each keeps its size.
            guard let pictures = film.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let sounds = sound == nil ? nil : film.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            let from = end
            for part in parts {
                let range = CMTimeRange(start: CMTime(seconds: part.lowerBound, preferredTimescale: 600), end: CMTime(seconds: part.upperBound, preferredTimescale: 600)).intersection(all)
                try pictures.insertTimeRange(range, of: picture, at: end)
                kept.append((clip, range.start.seconds...range.end.seconds))
                if let sound { try sounds?.insertTimeRange(range, of: sound, at: end) }
                end = end + range.duration
            }
            scenes.append(Scene(CMTimeRange(start: from, end: end), of: pictures.trackID, turned: turned))
        }
        guard end.seconds > 0 else { throw SessionError.failed("Nobody says anything in there") }

        var said: [Word] = []
        if captions {
            Step.captions.tell()
            // The cut film is what's heard, so the times are already right.
            said = Self.fit(try await Self.words(in: try await Self.samples(of: film), locale: locale, whisper: whisper, names: names), clips: scenes.map(\.timeRange.start.seconds))
        }
        var under: Song?, mix: AVAudioMix?
        if let music, let songAsset, let song {
            Step.music.tell()
            let whole = try await song.load(.timeRange), volume = Self.volume(of: try await Self.samples(of: songAsset), under: try await Self.samples(of: film))
            guard whole.duration.seconds > 0, let track = film.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw SessionError.failed("Nothing was made: \(music.lastPathComponent) is empty") }
            var at = CMTime.zero
            while at < end {
                let part = CMTimeRange(start: whole.start, duration: min(whole.duration, end - at))
                try track.insertTimeRange(part, of: song, at: at)
                at = at + part.duration
            }
            // The two can't overlap, not even by a moment, so the fade starts at the exact time the rest ends.
            let fade = min(1.5, end.seconds / 4), quieter = CMTime(seconds: end.seconds - fade, preferredTimescale: 600), level = AVMutableAudioMixInputParameters(track: track), all = AVMutableAudioMix()
            level.setVolumeRamp(fromStartVolume: volume, toEndVolume: volume, timeRange: CMTimeRange(start: .zero, end: quieter))
            level.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: quieter, end: end))
            all.inputParameters = [level]
            (under, mix) = (Song(file: music, length: whole.duration.seconds, volume: volume, fade: fade), all)
        }
        if let project {
            Step.project.tell()
            try await project(Cuts(parts: kept, words: said, size: size, rate: Int(rate.rounded()), song: under))
        }
        Step.saving.tell()
        // Above the buttons that apps put over a tall video, or the Dock and what else is at the bottom of a screen.
        let height = size.height > size.width ? 0.24 : showsScreen ? 0.2 : 0.07
        let titles = Self.titles(said).map { ($0.time, Self.draw($0.words, bright: $0.bright, on: size, at: height)) }
        for scene in scenes { scene.titles = titles }

        // Every clip is turned into the usual colours of a video before it's drawn on, so they come out as they went in.
        let look = AVVideoComposition(configuration: .init(colorPrimaries: AVVideoColorPrimaries_ITU_R_709_2, colorTransferFunction: AVVideoTransferFunction_ITU_R_709_2,
                                                           colorYCbCrMatrix: AVVideoYCbCrMatrix_ITU_R_709_2, customVideoCompositorClass: Painter.self, frameDuration: CMTime(value: 1, timescale: CMTimeScale(rate.rounded())), instructions: scenes, renderSize: size))
        guard let export = AVAssetExportSession(asset: film, presetName: AVAssetExportPresetHighestQuality) else { throw SessionError.failed("macOS can't save this video") }
        export.videoComposition = look
        export.audioMix = mix
        try await export.export(to: file, as: file.pathExtension.lowercased() == "mov" ? .mov : .mp4)

        func time(_ s: Double) -> String { "\(Int(s.rounded()) / 60):" + String(format: "%02d", Int(s.rounded()) % 60) }
        var did = ["\(file.path)", time(end.seconds) + " long"]
        if cutsSilence { did.append("\(Int((uncut - end.seconds).rounded())) seconds of silence cut") }
        if captions { did.append(said.isEmpty ? "nothing was said, so no captions" : "with captions") }
        if let music { did.append("with \(music.lastPathComponent) as the music") }
        return did.joined(separator: ", ")
    }

    /// At most 1920 on the long side, which is what people share, and even, which video needs.
    static func canvas(_ clip: CGSize, vertical: Bool) -> CGSize {
        if vertical { return CGSize(width: 1080, height: 1920) }
        let (w, h) = (abs(clip.width), abs(clip.height)), scale = min(1, 1920 / max(w, h, 1))
        return CGSize(width: (w * scale / 2).rounded() * 2, height: (h * scale / 2).rounded() * 2)
    }

    // MARK: What's said

    /// One channel at 16 kHz.
    static func samples(of asset: AVAsset) async throws -> [Float] {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Sound.rate, AVNumberOfChannelsKey: 1,
                                                                                    AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(out)
        reader.startReading()
        var all: [Float] = []
        while let next = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(next) else { continue }
            var some = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: some.count * 4, destination: &some)
            all += some
        }
        if let error = reader.error { throw error }
        return all
    }

    /// How loud the song goes: well under a voice, and almost as it is when there's nothing to hear but the song.
    static func volume(of song: [Float], under film: [Float]) -> Float {
        /// The loud parts, since pauses would make a voice seem quieter than it is.
        func loud(_ sound: [Float]) -> Float {
            let step = Int(Sound.rate / 5)
            let all = stride(from: 0, to: sound.count - step + 1, by: step).map { i in (sound[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step)).squareRoot() }.sorted()
            return all.dropLast(all.count / 5).last ?? 0
        }
        let voice = loud(film)
        return voice < 0.01 ? 0.8 : min(0.8, max(0.02, voice * 0.2 / max(loud(song), 0.001)))
    }

    /// The parts where someone talks, with a little air around them. Silence is what's much quieter than the voice, since every room hums.
    static func spoken(_ sound: [Float], length: Double, orNothing: Bool = false) -> [ClosedRange<Double>] {
        let all = orNothing ? [] : [0...length]
        let step = Int(Sound.rate / 50)  // 20 ms
        let loud = stride(from: 0, to: sound.count - step + 1, by: step).map { i -> Float in
            20 * log10(max((sound[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step)).squareRoot(), 1e-5))
        }
        let sorted = loud.sorted()
        guard let floor = sorted.dropFirst(sorted.count / 10).first, let voice = sorted.dropLast(sorted.count / 20).last, voice - floor > 12 else { return all }
        let bar = floor + (voice - floor) * 0.35
        var parts: [ClosedRange<Double>] = []
        for (i, level) in loud.enumerated() where level > bar {
            let start = max(0, Double(i) / 50 - 0.12), end = min(length, Double(i + 1) / 50 + 0.2)
            // A pause for breath stays: without any, people sound like a machine.
            if let last = parts.last, start - last.upperBound < 0.15 { parts[parts.count - 1] = last.lowerBound...max(end, last.upperBound) } else if start < end { parts.append(start...end) }
        }
        // A click or a cough isn't talking.
        let talk = parts.filter { $0.upperBound - $0.lowerBound > 0.45 }
        return talk.isEmpty ? all : talk
    }

    // MARK: What moves

    /// In a recording of a screen, when something changes: that's worth seeing even if nobody talks. nil for a camera,
    /// where everything moves a little all the time.
    private static func moves(in asset: AVAsset, _ picture: AVAssetTrack) async throws -> [ClosedRange<Double>]? {
        let reader = try AVAssetReader(asset: asset), length = try await asset.load(.duration).seconds
        let out = AVAssetReaderTrackOutput(track: picture, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        reader.startReading()
        var last: [UInt8] = [], changes: [(time: Double, part: Double)] = [], next = 0.0
        while let frame = out.copyNextSampleBuffer() {
            let time = frame.presentationTimeStamp.seconds
            guard time >= next, let image = frame.imageBuffer else { continue }
            next = time + 0.1
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0)?.assumingMemoryBound(to: UInt8.self) else { continue }
            let (w, h, row) = (CVPixelBufferGetWidthOfPlane(image, 0), CVPixelBufferGetHeightOfPlane(image, 0), CVPixelBufferGetBytesPerRowOfPlane(image, 0)), step = max(2, w / 480)
            // How bright some of its points are.
            let now = stride(from: 0, to: h, by: step).flatMap { y in stride(from: 0, to: w, by: step).map { base[y * row + $0] } }
            if last.count == now.count { changes.append((time, Double(zip(last, now).count { abs(Int($0) - Int($1)) > 12 }) / Double(now.count))) }
            last = now
        }
        if let error = reader.error { throw error }
        return moves(changes, length: length)
    }

    /// `part` is how much of the picture isn't as it was a moment before.
    static func moves(_ changes: [(time: Double, part: Double)], length: Double) -> [ClosedRange<Double>]? {
        guard !changes.isEmpty, changes.count(where: { $0.part < 0.0005 }) * 3 > changes.count else { return nil }
        // Less than this is the pointer, or a small thing that turns while you wait.
        return together(changes.filter { $0.part > 0.003 }.map { max(0, $0.time - 0.3)...max(0, min(length, $0.time + 0.5)) }, length: length)
    }

    /// Parts that touch, or nearly, become one.
    static func together(_ parts: [ClosedRange<Double>], length: Double) -> [ClosedRange<Double>] {
        var all: [ClosedRange<Double>] = []
        for part in parts.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = all.last, part.lowerBound - last.upperBound < 0.15 { all[all.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound) } else { all.append(part) }
        }
        return all.isEmpty ? [0...length] : all
    }

    private static func words(in sound: [Float], locale: Locale, whisper: Whisper?, names: [String]) async throws -> [Word] {
        guard !sound.isEmpty else { return [] }
        if let whisper {
            let heard = await whisper.hear(sound, language: locale.language.languageCode?.identifier, names: names, words: true, within: .seconds(300))
            if let heard, heard.repeats <= 2.4, !heard.words.isEmpty { return heard.words.map(Self.onTime) }
        }
        return try await SpeechText.words(in: sound, locale: locale)
    }

    /// Whisper starts the first word after a pause while it's still quiet.
    static func onTime(_ word: Word) -> Word {
        Word(text: word.text, start: max(word.start, word.end - 0.25 - 0.06 * Double(word.text.count)), end: word.end)
    }

    // MARK: Captions

    /// Heard all together, clips run into each other: "I asked my Mac to rename these." Each clip starts a sentence of its own.
    static func fit(_ words: [Word], clips: [Double]) -> [Word] {
        var all: [Word] = []
        for var word in words {
            let middle = (word.start + word.end) / 2, clip = clips.last { $0 <= middle + 0.05 } ?? 0
            let starts = all.last.map { $0.end <= clip + 0.05 || $0.start < clip && word.start >= clip - 0.05 } ?? true
            word.start = max(word.start, clip)
            if starts {
                if let last = all.last, let mark = last.text.last {
                    all[all.count - 1].end = min(last.end, max(clip, last.start))
                    if mark == "," { all[all.count - 1].text = last.text.dropLast() + "." } else if mark.isLetter || mark.isNumber { all[all.count - 1].text += "." }
                }
                word.text = word.text.prefix(1).uppercased() + word.text.dropFirst()
            }
            word.end = max(word.end, word.start)
            all.append(word)
        }
        return all
    }

    struct Title: Equatable {
        var words: [String]
        /// The one being said.
        var bright: Int
        var time: Range<Double>
    }

    /// A few words at a time.
    private static func groups(_ words: [Word]) -> [(words: [Word], over: Double)] {
        var groups: [[Word]] = []
        for word in words {
            if let last = groups.last, let before = last.last, last.count < 5, last.map(\.text.count).reduce(0, +) + word.text.count < 26,
               word.start - before.end < 0.6, !".!?".contains(before.text.last ?? " ") { groups[groups.count - 1].append(word) } else { groups.append([word]) }
        }
        return groups.enumerated().map { g, group in
            (group, min(groups.indices.contains(g + 1) ? groups[g + 1][0].start : .infinity, group.last!.end + 0.2))
        }
    }

    /// The same words on screen, without lighting them up one by one.
    static func lines(_ words: [Word]) -> [(text: String, time: Range<Double>)] {
        groups(words).filter { $0.over > $0.words[0].start }.map { ($0.words.map(\.text).joined(separator: " "), $0.words[0].start..<$0.over) }
    }

    /// With the one that's being said lit up.
    static func titles(_ words: [Word]) -> [Title] {
        groups(words).flatMap { group, over in
            group.indices.map { i in
                let start = group[i].start, end = i + 1 < group.count ? group[i + 1].start : over
                return Title(words: group.map(\.text), bright: i, time: start..<max(start, end))
            }
        }
    }

    private static func draw(_ words: [String], bright: Int, on size: CGSize, at height: Double) -> CIImage {
        let isTall = size.height > size.width
        var points = isTall ? size.width * 0.075 : size.height * 0.062
        func line(_ points: CGFloat, outline: Bool) -> CTLine {
            let text = NSMutableAttributedString()
            for (i, word) in words.enumerated() {
                var look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: points, weight: .heavy), .foregroundColor: (i == bright ? NSColor(red: 1, green: 0.84, blue: 0.25, alpha: 1) : .white).cgColor]
                if outline { look[.strokeColor] = NSColor.black.cgColor; look[.foregroundColor] = NSColor.black.cgColor; look[.strokeWidth] = -18 }
                text.append(NSAttributedString(string: (i > 0 ? " " : "") + word, attributes: look))
            }
            return CTLineCreateWithAttributedString(text)
        }
        let wide = CTLineGetTypographicBounds(line(points, outline: false), nil, nil, nil)
        points *= min(1, size.width * 0.88 / max(wide, 1))
        let width = CTLineGetTypographicBounds(line(points, outline: false), nil, nil, nil), edge = points * 0.4
        guard let paper = CGContext(data: nil, width: Int(width + edge * 2), height: Int(points * 1.3 + edge * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .empty() }
        paper.setLineJoin(.round)
        for outline in [true, false] {
            paper.textPosition = CGPoint(x: edge, y: edge + points * 0.28)
            CTLineDraw(line(points, outline: outline), paper)
        }
        guard let picture = paper.makeImage() else { return .empty() }
        return CIImage(cgImage: picture).transformed(by: .init(translationX: ((size.width - CGFloat(picture.width)) / 2).rounded(), y: (size.height * height).rounded()))
    }

    // MARK: Pictures

    /// One clip's time in the film.
    final class Scene: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
        let timeRange: CMTimeRange
        let enablePostProcessing = false, containsTweening = true
        let requiredSourceTrackIDs: [NSValue]?
        let passthroughTrackID = kCMPersistentTrackID_Invalid
        let track: CMPersistentTrackID
        let turned: CGAffineTransform
        /// Set once, before anything is drawn.
        var titles: [(time: Range<Double>, picture: CIImage)] = []

        init(_ time: CMTimeRange, of track: CMPersistentTrackID, turned: CGAffineTransform) {
            (timeRange, self.track, self.turned, requiredSourceTrackIDs) = (time, track, turned, [NSNumber(value: track)])
        }

        func paint(_ frame: CIImage, at time: Double, on size: CGSize) -> CIImage {
            // Video counts its rows from the top, and Core Image from the bottom.
            let flip = CGAffineTransform(scaleX: 1, y: -1)
            var image = frame.transformed(by: flip.concatenating(turned).concatenating(flip))
            image = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
            let all = CGRect(origin: .zero, size: size), (w, h) = (image.extent.width, image.extent.height)
            func placed(_ scale: CGFloat) -> CIImage {
                image.transformed(by: CGAffineTransform(scaleX: scale, y: scale).concatenating(.init(translationX: (size.width - w * scale) / 2, y: (size.height - h * scale) / 2)))
            }
            let fit = min(size.width / w, size.height / h), fill = max(size.width / w, size.height / h)
            var picture = placed(fit)
            if fill / fit > 1.01 {
                let back = placed(fill).clampedToExtent().applyingGaussianBlur(sigma: size.width / 10).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.7])
                picture = picture.composited(over: back)
            }
            if let title = titles.first(where: { $0.time.contains(time) }) { picture = title.picture.composited(over: picture) }
            return picture.cropped(to: all)
        }
    }

    final class Painter: NSObject, AVVideoCompositing, @unchecked Sendable {
        let sourcePixelBufferAttributes: [String: any Sendable]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        private let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: NSNull()])
        func renderContextChanged(_ new: AVVideoCompositionRenderContext) {}

        func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
            guard let scene = request.videoCompositionInstruction as? Scene, let new = request.renderContext.newPixelBuffer() else {
                return request.finish(with: SessionError.failed("Couldn't draw the video"))
            }
            let size = request.renderContext.size
            let frame = request.sourceFrame(byTrackID: scene.track).map { CIImage(cvPixelBuffer: $0, options: [.colorSpace: NSNull()]) } ?? CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
            context.render(scene.paint(frame, at: request.compositionTime.seconds, on: size), to: new, bounds: CGRect(origin: .zero, size: size), colorSpace: nil)
            request.finish(withComposedVideoFrame: new)
        }
    }
}
