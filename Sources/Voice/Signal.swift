import Accelerate
import AVFoundation
import Speech

/// Endpoint detection only. No syllables are dropped at the gate.
struct VoiceActivity {
    private var floorDB = -62.0
    private var quiet = 0.0, sounding = 0.0, elapsed = 0.0
    private var heardSpeech = false

    private let endpoint: Double

    init(endpoint: Double = 1.4) { self.endpoint = endpoint }

    mutating func observe(rms: Float, seconds: Double) -> (level: Double, stop: Bool) {
        let db = 20 * log10(max(Double(rms), 0.000001))
        elapsed += seconds
        let isLoud = db > max(-54, floorDB + 10)
        if isLoud {
            sounding += seconds
            if sounding >= 0.12 { heardSpeech = true }
            quiet = 0
        } else {
            sounding = 0
            quiet += seconds
        }
        let weight = 1 - exp(-seconds / (db < floorDB ? 0.25 : isLoud ? 12 : 1.5))
        floorDB += weight * (min(-38, db) - floorDB)
        let level = min(1, max(0, (db - max(floorDB, -62)) / 48))
        return (level, heardSpeech ? quiet >= endpoint : elapsed >= 12)
    }
}

/// One resampler per stream. The consumer alone accesses its filter state.
final class VoiceConverter {
    private let converter: AVAudioConverter
    private let ratio: Double

    init(from: AVAudioFormat, to: AVAudioFormat) throws {
        guard from.sampleRate > 0, to.sampleRate > 0,
              let bridge = AVAudioConverter(from: from, to: to) else { throw VoiceFailure.device }
        converter = bridge
        ratio = to.sampleRate / from.sampleRate
    }

    func finish() throws -> AVAudioPCMBuffer {
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 8192) else {
            throw VoiceFailure.device
        }
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            flag.pointee = .endOfStream
            return nil
        }
        guard status != .error, error == nil else { throw VoiceFailure.device }
        return output
    }

    func convert(_ source: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        guard source.format == converter.inputFormat else { throw VoiceFailure.interrupted }
        let capacity = AVAudioFrameCount(ceil(Double(source.frameLength) * ratio)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity)
        else { throw VoiceFailure.device }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            if supplied {
                flag.pointee = .noDataNow
                return nil
            }
            supplied = true
            flag.pointee = .haveData
            return source
        }
        guard status != .error, error == nil else { throw VoiceFailure.device }
        return output
    }
}

/// The tap hands the analyser independent buffers. A stalled consumer aborts
/// the whole turn, since silently dropping a single word could invert meaning.
final class VoiceStream: @unchecked Sendable {
    typealias Input = AsyncThrowingStream<AnalyzerInput, Error>
    let inputs: Input
    private let sink: Input.Continuation
    private let converter: VoiceConverter
    private let observe: @Sendable (Double, Bool) -> Void
    private let lock = NSLock()
    private var detector: VoiceActivity
    private var ended = false
    private var failure: VoiceFailure?

    init(from source: AVAudioFormat, to destination: AVAudioFormat, endpoint: Double = 1.4,
         observe: @escaping @Sendable (Double, Bool) -> Void) throws {
        converter = try VoiceConverter(from: source, to: destination)
        (inputs, sink) = Input.makeStream(bufferingPolicy: .bufferingOldest(64))
        detector = VoiceActivity(endpoint: endpoint)
        self.observe = observe
    }

    func push(_ pcm: AVAudioPCMBuffer) {
        lock.withLock {
            guard !ended, pcm.frameLength > 0 else { return }
            do {
                try enqueue(converter.convert(pcm))
                if let samples = pcm.floatChannelData {
                    var rms: Float = 0
                    vDSP_rmsqv(samples[0], vDSP_Stride(pcm.stride), &rms, vDSP_Length(pcm.frameLength))
                    let activity = detector.observe(rms: rms, seconds: Double(pcm.frameLength) / pcm.format.sampleRate)
                    observe(activity.level, activity.stop)
                }
            } catch { fail(error) }
        }
    }

    private func enqueue(_ output: AVAudioPCMBuffer) throws {
        guard output.frameLength > 0 else { return }
        if case .dropped = sink.yield(AnalyzerInput(buffer: output)) { throw VoiceFailure.overload }
    }

    private func fail(_ error: Error) {
        ended = true
        failure = error as? VoiceFailure ?? .device
        sink.finish(throwing: error)
    }

    func check() throws {
        if let error = lock.withLock({ failure }) { throw error }
    }

    func end(discard: Bool = false) {
        lock.withLock {
            guard !ended else { return }
            do {
                if !discard { try enqueue(converter.finish()) }
                ended = true
                sink.finish()
            } catch { fail(error) }
        }
    }
}
