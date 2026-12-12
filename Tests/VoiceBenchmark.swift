import AVFoundation
import Foundation

/// Replay directly at the microphone boundary, without opening a device.
@MainActor private final class BenchmarkInput: VoiceInput {
    let frames: [AVAudioPCMBuffer]
    var first: UInt64 = 0
    var released: UInt64 = 0

    init(_ frames: [AVAudioPCMBuffer]) { self.frames = frames }

    func open() async throws -> AVAudioFormat { frames[0].format }
    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) {
        for (index, frame) in frames.enumerated() {
            stream.push(frame)
            if index == 0 { first = DispatchTime.now().uptimeNanoseconds }
        }
    }
    func stop() { released = DispatchTime.now().uptimeNanoseconds }

    func measure(settings: VoiceSettings) async throws -> String {
        let engine = VoiceEngine(input: { self })
        return try await withCheckedThrowingContinuation { result in
            engine.onFinal = { result.resume(returning: $0) }
            engine.onError = { _ in result.resume(throwing: VoiceFailure.busy) }
            engine.start(settings: settings)
            Task { @MainActor in
                while engine.phase == .starting { await Task.yield() }
                engine.stop()
            }
        }
    }
}

/// Run only on the synthetic corpus from docs/rebuild/bench/fixture.sh.
/// Outputs counts and durations, never transcript text.
@main struct VoiceBenchmark {
    struct Case {
        let frames: [AVAudioPCMBuffer]
        let reference: [String]
        let terms: [String]

        init(directory: URL, name: String, reference: String, terms: [String]) throws {
            let file = try AVAudioFile(forReading: directory.appending(path: name + ".wav"))
            precondition(file.processingFormat.channelCount == 1 && file.processingFormat.sampleRate == 16_000)
            var chunks: [AVAudioPCMBuffer] = []
            while file.framePosition < file.length {
                let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
                try file.read(into: input)
                chunks.append(input)
            }
            precondition(!chunks.isEmpty && chunks.count < 64)
            frames = chunks
            self.reference = reference.split(separator: " ").map(String.init)
            self.terms = terms
        }

        func score(_ transcript: String) -> (errors: Int, hits: Int) {
            let decoded = transcript.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
            var distances = Array(0...decoded.count)
            for word in reference {
                var cost = [distances[0] + 1]
                for (offset, candidate) in decoded.enumerated() {
                    let substitution = distances[offset] + (word == candidate ? 0 : 1)
                    cost.append(min(substitution, cost[offset] + 1, distances[offset + 1] + 1))
                }
                distances = cost
            }
            return (distances.last!, terms.filter(decoded.contains).count)
        }
    }

    @MainActor static func main() async throws {
        guard CommandLine.arguments.count >= 2 else {
            print("Usage: voice-benchmark <fixture directory> [Balanced|Fast|Accurate|Custom] [iterations] [--capture]")
            return
        }
        let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fixtures = try [
            Case(directory: dir, name: "britain", reference: "please ask fiona to send the blue folder to bristol on friday",
                 terms: ["fiona", "bristol", "friday"]),
            Case(directory: dir, name: "america", reference: "do not cancel the meeting with martin in boston tomorrow",
                 terms: ["not", "martin", "boston"]),
            Case(directory: dir, name: "noisy", reference: "olivia will bring the annual report to london on monday",
                 terms: ["olivia", "london", "monday"])
        ]
        let profile = CommandLine.arguments.count >= 3 ? VoiceProfile(rawValue: CommandLine.arguments[2]) : .balanced
        guard let profile else { throw VoiceFailure.unavailable }
        let settings = VoiceSettings(profile: profile)
        precondition(settings.localeCode == "en-GB")
        var measured = [Double]()
        var first = [Double](), drain = [Double]()
        let capture = CommandLine.arguments.contains("--capture")
        var errors = 0, words = 0, terms = 0, hits = 0
        let samples = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3]) ?? 0 : 21
        guard (1...10_000).contains(samples) else { throw VoiceFailure.unreadable }
        for index in 0...samples {
            let original = fixtures[max(0, index - 1) % fixtures.count]
            let start = DispatchTime.now().uptimeNanoseconds
            let transcript: String
            if capture {
                let input = BenchmarkInput(original.frames)
                transcript = try await input.measure(settings: settings)
                if index > 0 {
                    first.append(Double(input.first - start) / 1_000_000)
                    drain.append(Double(DispatchTime.now().uptimeNanoseconds - input.released) / 1_000_000)
                }
            } else {
                let pass = try await SpeechPass(vocabulary: [], settings: settings)
                let format = try await pass.audioFormat()
                let source = try VoiceStream(from: original.frames[0].format, to: format) { _, _ in }
                for chunk in original.frames { source.push(chunk) }
                source.end()
                try source.check()
                let segments = try await pass.run(onPartial: { _ in }) { analyzer in
                    try await analyzer.analyzeSequence(source.inputs)
                }
                transcript = segments.map(\.text).joined()
            }
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            let score = original.score(transcript)
            print(index, elapsed, score.errors, original.reference.count, score.hits)
            if index > 0 {
                measured.append(elapsed)
                errors += score.errors
                words += original.reference.count
                hits += score.hits
                terms += original.terms.count
            }
        }
        if capture {
            first.sort()
            drain.sort()
            print("Synthetic start to first frame ms", first[(samples-1)/2], "p95", first[(samples*95-1)/100])
            print("Synthetic stop to final ms", drain[(samples-1)/2], "p95", drain[(samples*95-1)/100])
        }
        measured.sort()
        print(profile.rawValue, "warm median ms", measured[(samples-1)/2], "p95 ms", measured[(samples*95-1)/100],
              "word errors", errors, "of", words, "key terms", hits, "of", terms)
    }
}
