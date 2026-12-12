import Foundation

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
    }
}
