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

    /// Each word and when it's said, for captions.
    static func words(in sound: [Float], locale: Locale) async throws -> [Film.Word] {
        let module = SpeechTranscriber(locale: try await prepare(locale), transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        let analyzer = SpeechAnalyzer(modules: [module])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]), format.sampleRate == Sound.rate, format.commonFormat == .pcmFormatInt16,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.count)) else { return [] }
        buffer.frameLength = buffer.frameCapacity
        for (i, s) in sound.enumerated() { buffer.int16ChannelData![0][i] = Int16(max(-1, min(1, s)) * 32767) }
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
    var samples: [Float] { lock.withLock { kept } }

    /// Other rates than Whisper's are left out, and then only Apple's words count.
    func add(_ buffer: AVAudioPCMBuffer) {
        guard buffer.format.sampleRate == Self.rate else { return }
        let n = Int(buffer.frameLength)
        let new = if let data = buffer.int16ChannelData?[0] { (0..<n).map { Float(data[$0]) / 32768 } } else if let data = buffer.floatChannelData?[0] { Array(UnsafeBufferPointer(start: data, count: n)) } else { [Float]() }
        lock.withLock { kept += new }
    }
}

/// The microphone, open only between `start` and `finish`.
public final class Listener: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let module: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private let stream: AsyncStream<AnalyzerInput>
    private let sound = Sound()
    private let language: String?
    private var text: Task<String, Error>?
    private var analysis: Task<Void, Error>?

    /// `locale` must come from `SpeechText.prepare`.
    public init(locale: Locale) {
        module = SpeechText.transcriber(locale)
        analyzer = SpeechAnalyzer(modules: [module])
        (stream, feed) = AsyncStream.makeStream()
        language = locale.language.languageCode?.identifier
    }

    /// `onLevel` gets how loud the voice is, 0 to 1, many times a second.
    public func start(format: AVAudioFormat, onLevel: @escaping @Sendable (Double) -> Void,
                      onPartial: @escaping @Sendable (_ settled: String, _ guess: String) -> Void) throws {
        let node = engine.inputNode
        let natural = node.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, let converter = AVAudioConverter(from: natural, to: format) else {
            throw SessionError.failed("No microphone")
        }
        let (feed, sound) = (feed, sound)
        // The tap starts filling the queue right away, so the first word isn't lost while the
        // analyzer gets ready.
        node.installTap(onBus: 0, bufferSize: 2048, format: natural) { buffer, _ in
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
            sound.add(out)
            if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
        engine.prepare()
        try engine.start()
        let (module, analyzer, stream) = (module, analyzer, stream)
        text = Task { try await SpeechText.collect(module, onPartial: onPartial) }
        analysis = Task {
            try await analyzer.start(inputSequence: stream)
        }
    }

    /// The words that count: Whisper's if it's there, and Apple's otherwise. `early` gets Apple's while Whisper is still
    /// listening, and says whether they're enough.
    public func finish(_ whisper: Whisper? = nil, names: [String] = [], early: @Sendable (String) async -> Bool = { _ in false }) async throws -> String {
        // The microphone delivers a tenth of a second at a time, and people let go on the last syllable.
        try? await Task.sleep(for: .milliseconds(120))
        stopMicrophone()
        async let second = whisper?.hear(sound.samples, language: language, names: names)
        try await analysis?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        let first = try await text?.value ?? ""
        // On silence Whisper makes something up, and Apple's doesn't.
        guard !first.isEmpty else { return "" }
        if whisper != nil, await early(first) { return first }
        let last = Whisper.pick(first, await second)
        // The same words, whatever the capitals: then what `early` started with them still counts.
        return Recipes.shape(first) == Recipes.shape(last) ? first : last
    }

    public func cancel() {
        stopMicrophone()
        text?.cancel()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }

    private func stopMicrophone() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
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
