#if SNAPSHOTS
import AppKit
import AVFoundation

@MainActor private final class Fixture: VoiceInput {
    let file: AVAudioFile
    init(_ url: URL) throws { file = try AVAudioFile(forReading: url) }
    func open() async throws -> AVAudioFormat { file.processingFormat }
    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) throws {
        let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2048)!
        while file.framePosition < file.length {
            try file.read(into: chunk)
            stream.push(chunk)
        }
    }
    func stop() {}
}

/// Exercise recognition, the actual desktop controller, review and AX together.
/// Only this disposable editor may receive text. Never use the person's library.
@main struct SessionCheck {
    @MainActor static func main() async throws {
        guard AXIsProcessTrusted() else { exit(2) }
        _ = NSApplication.shared
        UserDefaults.standard.setVolatileDomain(["keepDays": 0, "voice.locale": "en-GB", "edgeSpacing": true],
                                                forName: UserDefaults.argumentDomain)
        defer { try? FileManager.default.removeItem(at: LocalStore.shared.directory) }
        let dir = URL(fileURLWithPath: CommandLine.arguments[2])
        var takes = try ["britain", "america", "britain"].map { try Fixture(dir.appending(path: $0 + ".wav")) }
        let session = Session(voice: VoiceEngine(input: { takes.removeFirst() }))
        session.setUp()
        let editor = Process()
        editor.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        try editor.run()
        defer { if editor.isRunning { editor.terminate() } }
        let pid = editor.processIdentifier
        func wait(for condition: () -> Bool) async throws {
            for _ in 0..<360 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(25))
            }
            throw DeliveryFailure.unsupported
        }
        try await wait { (try? Destination.capture(expectedPID: pid).range) == NSRange(location: 6, length: 4) }
        let app = Element(ref: AXUIElementCreateApplication(pid))
        guard let field = app.child(kAXFocusedUIElementAttribute) else { throw DeliveryFailure.changed }
        func value() -> String { field.read(kAXValueAttribute) as? String ?? "" }
        func record(_ action: Action, invalidate: Bool = false) async throws {
            session.start(action, outside: true, expectedPID: pid)
            guard session.busy else { throw DeliveryFailure.changed }
            try await wait { session.voice.phase == .listening }
            if invalidate { session.latest = nil }
            session.handle(action, down: true)
            try await wait { !session.busy || session.pending }
        }
        try Destination.capture(expectedPID: pid).move(right: true)
        try await record(.toggle)
        let first = value()
        precondition(session.canRetake && first.hasPrefix("Alpha beta ") && first.contains("Bristol"))
        try await record(.retake)
        precondition(session.pending && session.preview.contains("Boston") && session.previous.contains("Bristol"))
        precondition(value() == first)
        session.apply()
        let second = value()
        precondition(second.hasPrefix("Alpha beta ") && second.contains("Boston") && !second.contains("Bristol"))
        session.apply()
        precondition(value() == second && session.canRetake)
        try await record(.retake, invalidate: true)
        guard value() == second, session.latest?.outcome == .held, session.warning else {
            print("FAIL: invalidation while speaking must keep new text on Home and leave the editor untouched")
            editor.terminate()
            exit(1)
        }
        print("Session passed: on-device speech, spacing, Retake preview, one replacement and safe invalidation")
    }
}
#endif
