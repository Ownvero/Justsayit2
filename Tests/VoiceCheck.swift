import Foundation
import Speech
import AVFoundation

/// Inject synthetic PCM only at the microphone seam. Recognition stays real.
@MainActor private final class ClipInput: VoiceInput {
    let file: AVAudioFile
    var started = false
    var stopped = false
    init(_ url: URL) throws { file = try AVAudioFile(forReading: url) }

    func open() async throws -> AVAudioFormat { file.processingFormat }
    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) throws {
        started = true
        let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024)!
        while file.framePosition < file.length {
            try file.read(into: chunk)
            stream.push(chunk)
        }
    }
    func stop() { stopped = true }
}

@main struct VoiceCheck {
    @MainActor static func releasedDuringLoad(_ url: URL) async throws {
        let source = try ClipInput(url)
        var passReady = false
        var gate: CheckedContinuation<Void, Never>?
        let engine = VoiceEngine(input: { source }, prepare: { vocabulary, settings in
            await withCheckedContinuation { gate = $0 }
            passReady = true
            return try await SpeechPass(vocabulary: vocabulary, settings: settings)
        })
        var finals = [String]()
        var errors = 0
        engine.onFinal = { finals.append($0) }
        engine.onError = { _ in errors += 1 }
        engine.start(settings: VoiceSettings(localeCode: "en-GB"))
        for _ in 0..<100 where gate == nil { await Task.yield() }
        precondition(source.started && engine.phase == .listening && !passReady)
        engine.stop()
        engine.stop()
        precondition(source.stopped && engine.phase == .finishing && !passReady)
        gate?.resume()
        gate = nil
        for _ in 0..<300 where engine.phase != .idle { try await Task.sleep(for: .milliseconds(25)) }
        precondition(passReady && errors == 0 && finals.count == 1)
        let words = finals[0].lowercased().split(whereSeparator: { !$0.isLetter })
        precondition(words.first == "please" && words.last == "friday")
        print("Early release retained first and final words with one callback")
    }

    static func main() async throws {
        guard CommandLine.arguments.count > 1 else {
            print("Voice inference needs a local synthetic fixture")
            return
        }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        try await releasedDuringLoad(url)
        let segments = try await VoiceFile.transcribe(url, vocabulary: ["Bristol"])
        let words = segments.map(\.text).joined().lowercased()
        precondition(words.contains("bristol"))
        precondition(!segments.isEmpty && segments.allSatisfy { $0.start >= 0 && $0.duration > 0 })
        let file = try AVAudioFile(forReading: url)
        let pass = try await SpeechPass(vocabulary: [])
        let format = try await pass.audioFormat()
        let source = try VoiceStream(from: file.processingFormat, to: format) { _, _ in }
        while file.framePosition < file.length {
            let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
            try file.read(into: pcm)
            source.push(pcm)
        }
        source.end()
        let result = try await pass.run(onPartial: { _ in }) { analyzer in
            try await analyzer.analyzeSequence(source.inputs)
        }
        precondition(result.map(\.text).joined().lowercased().contains("bristol"))
        let crowded = try VoiceStream(from: file.processingFormat, to: format) { _, _ in }
        file.framePosition = 0
        let frame = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
        try file.read(into: frame)
        for _ in 0..<70 { crowded.push(frame) }
        do { try crowded.check(); preconditionFailure("Overload went undetected") }
        catch VoiceFailure.overload {}
        do {
            _ = try await VoiceFile.transcribe(URL(string: "https://example.invalid/audio.wav")!)
            preconditionFailure("A non-file URL was accepted")
        } catch VoiceFailure.unreadable {}
        UserDefaults.standard.setVolatileDomain(["voice.locale": "zz-ZZ"], forName: UserDefaults.argumentDomain)
        do {
            _ = try await VoiceFile.transcribe(url)
            preconditionFailure("An unavailable language silently fell back")
        } catch VoiceFailure.missingLanguage {}
        print("Timed file and stream, overload, non-local input and missing language checks passed")
    }
}
