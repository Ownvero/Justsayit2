import Foundation
import AVFoundation

@main struct VoiceSignal {
    static func main() async throws {
        var detector = VoiceActivity()
        let quiet = Float(0.001)
        for _ in 0..<30 {
            precondition(!detector.observe(rms: quiet, seconds: 0.05).stop)
        }
        for _ in 0..<8 {
            precondition(!detector.observe(rms: 0.12, seconds: 0.05).stop)
        }
        for _ in 0..<22 {
            precondition(!detector.observe(rms: quiet, seconds: 0.05).stop)
        }
        precondition(detector.observe(rms: quiet, seconds: 0.5).stop)
        var fast = VoiceActivity(endpoint: VoiceSettings(profile: .fast).endpoint)
        _ = fast.observe(rms: 0.2, seconds: 0.5)
        precondition(fast.observe(rms: quiet, seconds: 1.1).stop)
        var deliberate = VoiceActivity(endpoint: VoiceSettings(profile: .accurate).endpoint)
        _ = deliberate.observe(rms: 0.2, seconds: 0.5)
        precondition(!deliberate.observe(rms: quiet, seconds: 1.6).stop)
        precondition(deliberate.observe(rms: quiet, seconds: 0.6).stop)
        let native = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let speech = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false)!
        let input = AVAudioPCMBuffer(pcmFormat: native, frameCapacity: 4800)!
        input.frameLength = 4800
        for channel in 0..<2 {
            for i in 0..<4800 { input.floatChannelData![channel][i] = sin(Float(i) * 0.15) * 0.25 }
        }
        let converter = try VoiceConverter(from: native, to: speech)
        let normalized = try converter.convert(input)
        precondition(normalized.format == speech && (1300...1600).contains(normalized.frameLength))
        precondition(normalized.int16ChannelData![0][20] != 0)
        let additional = try converter.convert(input)
        let remainder = try converter.finish()
        let frames = normalized.frameLength + additional.frameLength + remainder.frameLength
        precondition(abs(Int(frames) - 3200) <= 1)
        // Simulate reusing the tap's memory before the speech module is ready.
        let early = try VoiceStream(from: native) { _, _ in }
        early.push(input)
        for channel in 0..<2 {
            for i in 0..<4800 { input.floatChannelData![channel][i] = 0 }
        }
        early.push(input)
        early.end()
        let retained = try early.converted(to: speech)
        var pcm: [Int16] = []
        for try await packet in retained {
            let audio = packet.buffer
            pcm += UnsafeBufferPointer(start: audio.int16ChannelData![0], count: Int(audio.frameLength))
        }
        precondition(abs(pcm.count - 3_200) <= 1)
        precondition(pcm.prefix(1_500).contains { abs(Int($0)) > 2_000 })
        precondition(pcm.suffix(1_500).allSatisfy { $0 == 0 })
        print("Endpoint, stereo resampling and pre-release PCM ownership passed")

        let empty = try VoiceStream(from: native) { _, _ in }
        empty.end()
        let emptySource = try empty.converted(to: speech)
        for try await _ in emptySource { preconditionFailure("An empty press emitted audio") }

        let switched = try VoiceStream(from: native) { _, _ in }
        switched.push(normalized)
        do { try switched.check(); preconditionFailure("Route change was ignored") }
        catch VoiceFailure.interrupted {}

        let large = AVAudioPCMBuffer(pcmFormat: native, frameCapacity: 16_385)!
        large.frameLength = 1
        let oversized = try VoiceStream(from: native) { _, _ in }
        oversized.push(large)
        do { try oversized.check(); preconditionFailure("Oversized packet was accepted") }
        catch VoiceFailure.overload {}
        print("Empty input, route format change and maximum packet checks passed")
    }
}
