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

/// One analyser consumes this stream. Conversion happens on demand off the
/// tap thread, including filter drain when release precedes consumer startup.
private final class VoiceReader: @unchecked Sendable {
    private var cursor: VoiceStream.Raw.Iterator
    private let converter: VoiceConverter
    private var drained = false

    init(_ raw: VoiceStream.Raw, from source: AVAudioFormat, to destination: AVAudioFormat) throws {
        cursor = raw.makeAsyncIterator()
        converter = try VoiceConverter(from: source, to: destination)
    }

    func next() async throws -> AnalyzerInput? {
        guard !drained else { return nil }
        while let packet = try await cursor.next() {
            try Task.checkCancellation()
            let output = try converter.convert(packet)
            if output.frameLength > 0 { return AnalyzerInput(buffer: output) }
        }
        drained = true
        try Task.checkCancellation()
        let tail = try converter.finish()
        return tail.frameLength > 0 ? AnalyzerInput(buffer: tail) : nil
    }
}

/// The tap can start before a recogniser exists. Buffer at most 64 owned PCM
/// packets of at most 128 KiB each. Never hide overflow by dropping words.
final class VoiceStream: @unchecked Sendable {
    typealias Input = AsyncThrowingStream<AnalyzerInput, Error>
    typealias Raw = AsyncThrowingStream<AVAudioPCMBuffer, Error>
    private let raw: Raw
    private let sink: Raw.Continuation
    private let destination: AVAudioFormat?
    private let source: AVAudioFormat
    var inputs: Input {
        do {
            guard let destination else { throw VoiceFailure.unavailable }
            return try converted(to: destination)
        } catch { return Input { $0.finish(throwing: error) } }
    }
    private let onFailure: @Sendable (VoiceFailure) -> Void
    private let observe: @Sendable (Double, Bool) -> Void
    private let lock = NSLock()
    private var detector: VoiceActivity
    private var ended = false
    private var failure: VoiceFailure?

    init(from source: AVAudioFormat, to destination: AVAudioFormat? = nil, endpoint: Double = 1.4,
         onFailure: @escaping @Sendable (VoiceFailure) -> Void = { _ in },
         observe: @escaping @Sendable (Double, Bool) -> Void) throws {
        guard source.sampleRate > 0, source.channelCount > 0 else { throw VoiceFailure.device }
        self.source = source
        (raw, sink) = Raw.makeStream(bufferingPolicy: .bufferingOldest(64))
        self.destination = destination
        detector = VoiceActivity(endpoint: endpoint)
        self.onFailure = onFailure
        self.observe = observe
    }

    func converted(to destination: AVAudioFormat) throws -> Input {
        try check()
        let reader = try VoiceReader(raw, from: source, to: destination)
        return Input(unfolding: { try await reader.next() })
    }

    func push(_ pcm: AVAudioPCMBuffer) {
        lock.withLock {
            guard !ended, pcm.frameLength > 0 else { return }
            guard pcm.format == source else { return fail(.interrupted) }
            let channels = source.isInterleaved ? 1 : Int(source.channelCount)
            let stride = Int(source.streamDescription.pointee.mBytesPerFrame)
            guard Int(pcm.frameCapacity) * channels * stride <= 128 * 1024 else { return fail(.overload) }
            guard let snapshot = pcm.copy() as? AVAudioPCMBuffer else { return fail(.device) }
            if case .dropped = sink.yield(snapshot) { return fail(.overload) }
            if let samples = pcm.floatChannelData {
                var rms: Float = 0
                vDSP_rmsqv(samples[0], vDSP_Stride(pcm.stride), &rms, vDSP_Length(pcm.frameLength))
                let activity = detector.observe(rms: rms, seconds: Double(pcm.frameLength) / pcm.format.sampleRate)
                observe(activity.level, activity.stop)
            }
        }
    }

    private func fail(_ error: VoiceFailure) {
        ended = true
        failure = error
        sink.finish(throwing: error)
        onFailure(error)
    }

    func check() throws {
        if let error = lock.withLock({ failure }) { throw error }
    }

    func end(discard: Bool = false) {
        lock.withLock {
            guard !ended else { return }
            ended = true
            if discard { sink.finish(throwing: CancellationError()) }
            else { sink.finish() }
        }
    }
}
