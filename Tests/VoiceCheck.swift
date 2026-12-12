import Foundation
import Speech
import AVFoundation

@main struct VoiceCheck {
    static func main() async throws {
        guard CommandLine.arguments.count > 1 else {
            print("Voice inference needs a local synthetic fixture")
            return
        }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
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
