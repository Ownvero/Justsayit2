import AVFoundation
import Foundation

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

        func score(_ segments: [VoiceSegment]) -> (errors: Int, hits: Int) {
            let decoded = segments.map(\.text).joined().lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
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

    static func main() async throws {
        guard CommandLine.arguments.count >= 2 else {
            print("Usage: voice-benchmark <fixture directory> [Balanced|Fast|Accurate|Custom]")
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
        var errors = 0, words = 0, terms = 0, hits = 0
        let samples = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3]) ?? 0 : 21
        guard (1...10_000).contains(samples) else { throw VoiceFailure.unreadable }
        for index in 0...samples {
            let original = fixtures[max(0, index - 1) % fixtures.count]
            let start = DispatchTime.now().uptimeNanoseconds
            let pass = try await SpeechPass(vocabulary: [], settings: settings)
            let format = try await pass.audioFormat()
            let source = try VoiceStream(from: original.frames[0].format, to: format) { _, _ in }
            for chunk in original.frames { source.push(chunk) }
            source.end()
            try source.check()
            let segments = try await pass.run(onPartial: { _ in }) { analyzer in
                try await analyzer.analyzeSequence(source.inputs)
            }
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            let score = original.score(segments)
            print(index, elapsed, score.errors, original.reference.count, score.hits)
            if index > 0 {
                measured.append(elapsed)
                errors += score.errors
                words += original.reference.count
                hits += score.hits
                terms += original.terms.count
            }
        }
        measured.sort()
        print(profile.rawValue, "warm median ms", measured[(samples-1)/2], "p95 ms", measured[(samples*95-1)/100],
              "word errors", errors, "of", words, "key terms", hits, "of", terms)
    }
}
