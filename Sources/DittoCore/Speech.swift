@preconcurrency import AVFoundation
import Foundation
import Speech

/// Speech to text on the Mac itself: Apple's SpeechTranscriber, and `Whisper` if the user has it. Audio never leaves it.
public enum SpeechText {
    /// Downloads the language's model once, if macOS doesn't have it yet.
    public static func prepare(_ locale: Locale, onDownload: @Sendable (Progress) async -> Void = { _ in }) async throws -> Locale {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw SessionError.failed("macOS can't transcribe \(locale.identifier) on this Mac")
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber(supported)]) {
            await onDownload(request.progress)
            try await request.downloadAndInstall()
        }
        return supported
    }

    static func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
    }

    /// With `whisper`, which has to be awake, its words are the ones that count.
    public static func transcribe(file: URL, locale: Locale, whisper: Whisper? = nil, names: [String] = []) async throws -> String {
        let first = try await transcribe(file: file, locale: locale)
        guard let whisper, !first.isEmpty, let sound = try? samples(of: file) else { return first }
        return Whisper.pick(first, await whisper.hear(sound, language: locale.language.languageCode?.identifier, names: names, within: .seconds(20)))
    }

    /// A recording as Whisper takes it: one channel at 16 kHz.
    private static func samples(of file: URL) throws -> [Float] {
        let audio = try AVAudioFile(forReading: file), format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Sound.rate, channels: 1, interleaved: false)!
        guard let all = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)), let converter = AVAudioConverter(from: audio.processingFormat, to: format),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(audio.length) * Sound.rate / audio.processingFormat.sampleRate) + 64) else { return [] }
        try audio.read(into: all)
        nonisolated(unsafe) var given = false
        nonisolated(unsafe) let source = all
        converter.convert(to: out, error: nil) { _, status in
            if given { status.pointee = .endOfStream; return nil }
            (given, status.pointee) = (true, .haveData)
            return source
        }
        let sound = Sound()
        sound.add(out)
        return sound.samples
    }

    private static func transcribe(file: URL, locale: Locale) async throws -> String {
        let module = transcriber(try await prepare(locale))
        let analyzer = SpeechAnalyzer(modules: [module])
        async let text = collect(module)
        if let end = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: file)) {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await text
    }

    /// What's in a sound that's all there already: a tenth of a second for a few seconds of it.
    static func hear(_ sound: [Float], locale: Locale) async throws -> String {
        let module = transcriber(locale), analyzer = SpeechAnalyzer(modules: [module])
        guard let buffer = try await buffer(of: sound, for: module) else { return "" }
        async let text = collect(module)
        if let end = try await analyzer.analyzeSequence(AsyncStream { $0.yield(AnalyzerInput(buffer: buffer)); $0.finish() }) { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
        return try await text
    }

    /// nil = Apple wants it in another form than Whisper does.
    private static func buffer(of sound: [Float], for module: SpeechTranscriber) async throws -> sending AVAudioPCMBuffer? {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]), format.sampleRate == Sound.rate, format.commonFormat == .pcmFormatInt16,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.count)) else { return nil }
        buffer.frameLength = buffer.frameCapacity
        for (i, s) in sound.enumerated() { buffer.int16ChannelData![0][i] = Int16(max(-1, min(1, s)) * 32767) }
        return buffer
    }

    /// Each word and when it's said, for captions.
    static func words(in sound: [Float], locale: Locale) async throws -> [Film.Word] {
        let module = SpeechTranscriber(locale: try await prepare(locale), transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        let analyzer = SpeechAnalyzer(modules: [module])
        guard let buffer = try await buffer(of: sound, for: module) else { return [] }
        async let found = {
            var words: [Film.Word] = []
            for try await result in module.results {
                for run in result.text.runs {
                    guard let time = run.audioTimeRange else { continue }
                    let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { words.append(.init(text: text, start: time.start.seconds, end: time.end.seconds)) }
                }
            }
            return words
        }()
        if let end = try await analyzer.analyzeSequence(AsyncStream { $0.yield(AnalyzerInput(buffer: buffer)); $0.finish() }) { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
        return try await found
    }

    static func collect(_ module: SpeechTranscriber, onPartial: (@Sendable (_ settled: String, _ guess: String) -> Void)? = nil) async throws -> String {
        var settled = ""
        for try await result in module.results {
            let text = String(result.text.characters)
            if result.isFinal { settled += text }
            onPartial?(settled, result.isFinal ? "" : text)
        }
        return settled.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// What the microphone heard, kept in memory until the request is written down.
final class Sound: @unchecked Sendable {
    static let rate = 16000.0
    private let lock = NSLock()
    private var kept: [Float] = []
    /// How loud each fiftieth of a second was, and how many of them there were when the voice last stopped.
    private var levels: [Float] = [], loudest: Float = 0, stopped = 0, isQuiet = false
    var samples: [Float] { lock.withLock { kept } }

    /// Other rates than Whisper's are left out, and then only Apple's words count. Returns whether the voice has just stopped: a fifth of
    /// a second far quieter than the loudest so far, whatever the room and the microphone.
    @discardableResult
    func add(_ buffer: AVAudioPCMBuffer) -> Bool {
        guard buffer.format.sampleRate == Self.rate else { return false }
        let n = Int(buffer.frameLength)
        let new = if let data = buffer.int16ChannelData?[0] { (0..<n).map { Float(data[$0]) / 32768 } } else if let data = buffer.floatChannelData?[0] { Array(UnsafeBufferPointer(start: data, count: n)) } else { [Float]() }
        let loud = stride(from: 0, to: n, by: 320).map { at in
            let piece = new[at..<min(at + 320, n)]
            return (piece.reduce(0) { $0 + $1 * $1 } / Float(piece.count)).squareRoot()
        }
        return lock.withLock {
            kept += new
            levels += loud
            loudest = max(loudest, loud.max() ?? 0)
            let wasQuiet = isQuiet
            isQuiet = levels.count > 10 && levels.suffix(10).allSatisfy { $0 <= loudest / 10 }
            guard isQuiet, !wasQuiet else { return false }
            stopped = levels.count
            return true
        }
    }

    /// Whether anything may have been said since the voice stopped, however softly. The click of a key is too short to count.
    var hasMore: Bool {
        lock.withLock {
            let quiet = max(levels[..<stopped].suffix(10).min() ?? 0, 0.0005)
            return levels[stopped...].count { $0 > quiet * 3 } >= 5
        }
    }
}

/// The microphone, open only between `start` and `finish`.
public final class Listener: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private let locale: Locale
    private let module: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private let stream: AsyncStream<AnalyzerInput>
    private let sound = Sound()
    private let whisper: Whisper?
    private let names: [String]
    private let early: @Sendable (String) async -> Bool
    private var text: Task<String, Error>?
    private var analysis: Task<Void, Error>?
    private let lock = NSLock()
    /// What had been said when the voice last stopped: Apple's words, and the ones that count.
    private var pause: (first: Task<String, Never>, last: Task<String, Never>)?
    /// At how many more pauses the model may start. Each one that wasn't the end costs a request for nothing.
    var pauses = 2

    /// `locale` must come from `SpeechText.prepare`, and `whisper` can still be waking up. `early` gets the words as soon as they may be all of
    /// them: when the voice stops for a moment, the key still down, and again after it's up if there were more. It says whether they're
    /// enough, or Whisper's are worth waiting for.
    public init(locale: Locale, whisper: Whisper? = nil, names: [String] = [], early: @escaping @Sendable (String) async -> Bool = { _ in false }) {
        (self.locale, self.whisper, self.names, self.early) = (locale, whisper, names, early)
        module = SpeechText.transcriber(locale)
        analyzer = SpeechAnalyzer(modules: [module])
        (stream, feed) = AsyncStream.makeStream()
    }

    /// `onLevel` gets how loud the voice is, 0 to 1, many times a second.
    public func start(format: AVAudioFormat, onLevel: @escaping @Sendable (Double) -> Void,
                      onPartial: @escaping @Sendable (_ settled: String, _ guess: String) -> Void) throws {
        let engine = AVAudioEngine(), node = engine.inputNode
        let natural = node.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, let converter = AVAudioConverter(from: natural, to: format) else {
            throw SessionError.failed("No microphone")
        }
        self.engine = engine
        // The tap starts filling the queue right away, so the first word isn't lost while the
        // analyzer gets ready.
        node.installTap(onBus: 0, bufferSize: 2048, format: natural) { [weak self] buffer, _ in
            onLevel(Self.level(buffer))
            let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / natural.sampleRate) + 64
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return }
            nonisolated(unsafe) var given = false
            nonisolated(unsafe) let source = buffer
            converter.convert(to: out, error: nil) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return source
            }
            self?.take(out)
        }
        engine.prepare()
        try engine.start()
        listen(onPartial: onPartial)
    }

    /// The sound, a tenth of a second at a time.
    func take(_ buffer: sending AVAudioPCMBuffer) {
        let hasPaused = sound.add(buffer)
        if buffer.frameLength > 0 { feed.yield(AnalyzerInput(buffer: buffer)) }
        if hasPaused { paused() }
    }

    /// Writes down what it's given. Tests have no microphone, and start here.
    func listen(onPartial: @escaping @Sendable (_ settled: String, _ guess: String) -> Void) {
        let (module, analyzer, stream) = (module, analyzer, stream)
        text = Task { try await SpeechText.collect(module, onPartial: onPartial) }
        analysis = Task {
            try await analyzer.start(inputSequence: stream)
        }
    }

    /// Maybe that was all. What was said so far is heard by itself, so the whole recording is still written down in one go.
    private func paused() {
        let sound = sound.samples
        lock.withLock {
            guard pauses > 0 else { return }
            pause?.last.cancel()
            let first = Task { [locale] in (try? await SpeechText.hear(sound, locale: locale)) ?? "" }
            pause = (first, Task { [weak self] in
                let words = await first.value
                guard let self, !words.isEmpty, !Task.isCancelled else { return "" }
                lock.withLock { pauses -= 1 }
                return await settle(words, hear(sound))
            })
        }
    }

    /// Whether they're the same words. If Whisper has the last word, as many are enough: Apple's can hear "bank" once and "bang" the next time.
    private func isAll(_ before: String, of now: String) -> Bool {
        let (before, now) = (Recipes.shape(before), Recipes.shape(now))
        return before == now || whisper != nil && before.words.split(separator: " ").count == now.words.split(separator: " ").count
    }

    private func hear(_ sound: [Float]) -> Task<Whisper.Heard?, Never> {
        Task { [whisper, names, language = locale.language.languageCode?.identifier] in await whisper?.hear(sound, language: language, names: names) }
    }

    /// Whisper's words if they're there, and Apple's otherwise.
    private func settle(_ first: String, _ second: Task<Whisper.Heard?, Never>) async -> String {
        defer { second.cancel() }
        if await early(first) { return first }
        let last = Whisper.pick(first, await second.value)
        // The same words, whatever the capitals: then what `early` started with them still counts.
        return Self.areSame(first, last, in: locale) ? first : last
    }

    /// "At nine" is also "at 9": one of the two writes numbers out, and the other doesn't.
    static func areSame(_ a: String, _ b: String, in locale: Locale) -> Bool {
        let numbers = NumberFormatter()
        (numbers.numberStyle, numbers.locale) = (.spellOut, locale)
        func spelled(_ text: String) -> (String, String?) {
            Recipes.shape(text.split(separator: " ").map { word in
                let bare = word.trimmingCharacters(in: CharacterSet(charactersIn: Recipes.around))
                return bare.count < 3 ? Int(bare).flatMap { numbers.string(from: $0 as NSNumber) } ?? String(word) : String(word)
            }.joined(separator: " ").replacing("-", with: " "))
        }
        return spelled(a) == spelled(b)
    }

    /// The words that count.
    public func finish() async throws -> String {
        // The microphone delivers a tenth of a second at a time, and people let go on the last syllable.
        try? await Task.sleep(for: .milliseconds(120))
        stopMicrophone()
        let second = hear(sound.samples)
        try await analysis?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        var first = try await text?.value ?? ""
        // On silence Whisper makes something up, and Apple's doesn't.
        guard !first.isEmpty else { return "" }
        if let pause = lock.withLock({ pause }) {
            let before = await pause.first.value
            if isAll(before, of: first) {
                // Nothing was said since the voice stopped: the model is already on it, and Whisper has heard it all.
                if !sound.hasMore { second.cancel(); return await pause.last.value }
                // Something was, too softly for Apple's. Whisper may have heard it.
                first = before
            }
            pause.last.cancel()
        }
        return whisper == nil ? first : await settle(first, second)
    }

    public func cancel() {
        stopMicrophone()
        text?.cancel()
        lock.withLock { pause }?.last.cancel()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }

    private func stopMicrophone() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        feed.finish()
    }

    /// Loudness on the scale people hear: -50 dB and below is 0, -12 dB and above is 1.
    static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let decibels = 10 * log10(Double(sum) / Double(buffer.frameLength) + 1e-10)
        return min(max((decibels + 50) / 38, 0), 1)
    }

    public static func format(for locale: Locale) async -> AVAudioFormat? {
        await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [SpeechText.transcriber(locale)])
    }
}
