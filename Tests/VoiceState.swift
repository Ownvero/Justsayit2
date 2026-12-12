import Foundation
import AVFoundation

@MainActor private final class ControlledInput: VoiceInput {
    var waiting: CheckedContinuation<Void, Never>?
    var started = false
    var stopCount = 0
    var interrupted: (@MainActor () -> Void)?
    var stream: VoiceStream?
    let gated: Bool
    init(gated: Bool = false) { self.gated = gated }
    func open() async throws -> AVAudioFormat {
        if gated { await withCheckedContinuation { waiting = $0 } }
        return AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    }
    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) throws {
        self.stream = stream
        self.interrupted = interrupted
        started = true
    }
    func stop() { stopCount += 1 }
}

@main struct VoiceState {
    @MainActor static func main() async {
        let engine = VoiceEngine()
        var finals = 0
        var errors = 0
        engine.onFinal = { _ in finals += 1 }
        engine.onError = { _ in errors += 1 }
        for _ in 0..<1_000 {
            engine.start()
            precondition(engine.phase == .starting)
            engine.cancel()
            engine.stop()
            precondition(engine.phase == .idle)
        }
        try? await Task.sleep(for: .milliseconds(150))
        precondition(finals == 0 && errors == 0 && engine.phase == .idle)
        print("1,000 start/cancel transitions passed before permission request")

        let pending = ControlledInput(gated: true)
        let first = ControlledInput()
        let active = ControlledInput()
        let overflow = ControlledInput()
        var devices = [pending, first, active, overflow]
        let delayed = VoiceEngine(input: { devices.removeFirst() }, prepare: { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw VoiceFailure.stalled
        })
        delayed.onFinal = { _ in finals += 1 }
        delayed.onError = { _ in errors += 1 }
        delayed.start()
        for _ in 0..<100 where pending.waiting == nil { await Task.yield() }
        precondition(pending.waiting != nil)
        delayed.stop()
        pending.waiting?.resume()
        pending.waiting = nil
        delayed.start()
        for _ in 0..<100 where !first.started { await Task.yield() }
        precondition(errors == 1 && !pending.started && pending.stopCount == 1)
        precondition(delayed.phase == .listening && first.started)
        delayed.stop()
        precondition(delayed.phase == .finishing && first.stopCount == 1)
        delayed.cancel()
        delayed.start()
        for _ in 0..<100 where !active.started { await Task.yield() }
        first.interrupted?()
        precondition(delayed.phase == .listening && active.stopCount == 0 && errors == 1)
        active.interrupted?()
        active.interrupted?()
        for _ in 0..<20 { await Task.yield() }
        precondition(delayed.phase == .idle && active.stopCount == 1 && errors == 2 && finals == 0)
        print("Late permission, cancellation, stale device event and interruption checks passed")
        delayed.start()
        for _ in 0..<100 where !overflow.started { await Task.yield() }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        pcm.frameLength = 1024
        for channel in 0..<2 { pcm.floatChannelData![channel].update(repeating: 0, count: 1024) }
        for _ in 0..<65 { overflow.stream?.push(pcm) }
        for _ in 0..<100 where delayed.phase != .idle { await Task.yield() }
        precondition(overflow.stopCount == 1 && errors == 3 && finals == 0 && delayed.phase == .idle)
        print("Overload during startup closed the device before model readiness")
    }
}
