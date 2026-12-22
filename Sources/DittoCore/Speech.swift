@preconcurrency import AVFoundation
import Foundation
import Speech

/// Speech to text on the Mac itself (Apple's SpeechTranscriber). Audio never leaves it.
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

    /// Names worth hearing right: the user's tools and apps.
    static func context(_ names: [String]) -> AnalysisContext {
        let c = AnalysisContext()
        c.contextualStrings[.general] = Array(names.prefix(100))
        return c
    }

    public static func transcribe(file: URL, locale: Locale, names: [String] = []) async throws -> String {
        let module = transcriber(try await prepare(locale))
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.setContext(context(names))
        async let text = collect(module)
        if let end = try await analyzer.analyzeSequence(from: AVAudioFile(forReading: file)) {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await text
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

/// The microphone, open only between `start` and `finish`.
public final class Listener: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let module: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let feed: AsyncStream<AnalyzerInput>.Continuation
    private let stream: AsyncStream<AnalyzerInput>
    private let names: [String]
    private var text: Task<String, Error>?
    private var analysis: Task<Void, Error>?

    /// `locale` must come from `SpeechText.prepare`.
    public init(locale: Locale, names: [String]) {
        module = SpeechText.transcriber(locale)
        analyzer = SpeechAnalyzer(modules: [module])
        (stream, feed) = AsyncStream.makeStream()
        self.names = names
    }

    /// `onLevel` gets how loud the voice is, 0 to 1, many times a second.
    public func start(format: AVAudioFormat, onLevel: @escaping @Sendable (Double) -> Void,
                      onPartial: @escaping @Sendable (_ settled: String, _ guess: String) -> Void) throws {
        let node = engine.inputNode
        let natural = node.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, let converter = AVAudioConverter(from: natural, to: format) else {
            throw SessionError.failed("No microphone")
        }
        let feed = feed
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
            if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
        engine.prepare()
        try engine.start()
        let (module, analyzer, stream, names) = (module, analyzer, stream, names)
        text = Task { try await SpeechText.collect(module, onPartial: onPartial) }
        analysis = Task {
            try await analyzer.setContext(SpeechText.context(names))
            try await analyzer.start(inputSequence: stream)
        }
    }

    public func finish() async throws -> String {
        stopMicrophone()
        try await analysis?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await text?.value ?? ""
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
