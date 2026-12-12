import AVFoundation
import Foundation
import Speech

struct VoiceSegment: Codable, Sendable {
    let text: String
    let start: Double
    let duration: Double
}

enum VoiceFailure: LocalizedError {
    case unavailable, missingLanguage, unreadable, quiet, interrupted, busy, permission, device, overload, stalled

    var errorDescription: String? {
        switch self {
        case .unavailable: return "This Mac cannot run Apple’s on-device speech model."
        case .missingLanguage: return "Choose an installed language in Models before recording."
        case .unreadable: return "Choose a local audio or video file with a readable audio track."
        case .quiet: return "No speech detected. Check your microphone and try again."
        case .interrupted: return "Recording stopped because the audio input changed or the Mac went to sleep."
        case .busy: return "Speech recognition could not finish. Try again."
        case .permission: return "Allow microphone access in System Settings → Privacy & Security → Microphone."
        case .device: return "Check the input device in System Settings → Sound, then try again."
        case .overload: return "Audio could not be processed quickly enough. Nothing was inserted."
        case .stalled: return "Speech recognition timed out. Nothing was inserted."
        }
    }
}

struct SpeechPass {
    private let transcriber: SpeechTranscriber
    let analyzer: SpeechAnalyzer

    init(vocabulary: [String], settings: VoiceSettings = VoiceSettings()) async throws {
        guard SpeechTranscriber.isAvailable else { throw VoiceFailure.unavailable }
        let code = settings.localeCode
        guard let locale = await SpeechTranscriber.installedLocales.first(where: { $0.identifier(.bcp47) == code }) else {
            throw VoiceFailure.missingLanguage
        }
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                       reportingOptions: settings.reporting, attributeOptions: [.audioTimeRange])
        transcriber = module
        analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary.lazy.filter { !$0.isEmpty && $0.count <= 100 }.prefix(100).map { $0 }
            try await analyzer.setContext(context)
        }
    }

    func audioFormat() async throws -> AVAudioFormat {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw VoiceFailure.unavailable
        }
        return format
    }

    /// Final ranges are authoritative. A volatile result replaces the previous preview.
    private func collect(_ preview: @escaping @Sendable (String) -> Void) async throws -> [VoiceSegment] {
        var history = [VoiceSegment]()
        var tail = ""
        for try await result in transcriber.results {
            try Task.checkCancellation()
            let text = String(result.text.characters)
            if result.isFinal {
                let time = result.range
                if !text.isEmpty, time.isValid, time.duration.seconds > 0 {
                    history.append(.init(text: text, start: time.start.seconds, duration: time.duration.seconds))
                    tail += text
                }
                preview(tail)
            } else {
                preview(tail + text)
            }
        }
        return history
    }

    func run(onPartial: @escaping @Sendable (String) -> Void,
             feed: @escaping (SpeechAnalyzer) async throws -> CMTime?) async throws -> [VoiceSegment] {
        try await withTaskCancellationHandler {
            async let results = collect(onPartial)
            do {
                try Task.checkCancellation()
                if let end = try await feed(analyzer) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                try Task.checkCancellation()
                return try await results
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}

enum VoiceFile {
    static func transcribe(_ url: URL, vocabulary: [String] = [], settings: VoiceSettings = VoiceSettings(),
                           onPartial: @escaping @Sendable (String) -> Void = { _ in }) async throws -> [VoiceSegment] {
        guard url.isFileURL, let file = try? AVAudioFile(forReading: url) else { throw VoiceFailure.unreadable }
        let pass = try await SpeechPass(vocabulary: vocabulary, settings: settings)
        return try await pass.run(onPartial: onPartial) { analyzer in
            try await analyzer.analyzeSequence(from: file)
        }
    }
}
