import Foundation
import AVFoundation

@main struct VoiceSignal {
    static func main() throws {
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
        print("Adaptive endpoint and stereo resampling passed")
    }
}
