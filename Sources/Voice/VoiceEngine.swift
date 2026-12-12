import Foundation
import Combine
import Speech

enum VoicePhase: Equatable { case idle, starting, listening, finishing }

/// Each turn owns its input tap and transcription task. Invalidating the ID
/// first keeps a late permission response or final result out of the next turn.
@MainActor final class VoiceEngine: ObservableObject {
    @Published private(set) var phase: VoicePhase = .idle
    @Published private(set) var partial = ""
    @Published private(set) var level = 0.0
    var onFinal: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private var turn: UUID?
    private var job: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private let makeInput: @MainActor () -> any VoiceInput
    private let prepare: @MainActor ([String], VoiceSettings) async throws -> SpeechPass
    private var input: (any VoiceInput)?
    private var stream: VoiceStream?

    init(input: @escaping @MainActor () -> any VoiceInput = { Microphone() },
         prepare: @escaping @MainActor ([String], VoiceSettings) async throws -> SpeechPass = {
             try await SpeechPass(vocabulary: $0, settings: $1)
         }) {
        self.makeInput = input
        self.prepare = prepare
    }

    func start(handsFree: Bool = false, vocabulary: [String] = [], settings: VoiceSettings = VoiceSettings()) {
        guard phase == .idle else { return }
        let id = UUID()
        turn = id
        partial = ""
        phase = .starting
        job = Task { [weak self] in
            guard let self, turn == id, !Task.isCancelled else { return }
            do {
                try await listen(id: id, handsFree: handsFree, vocabulary: vocabulary, settings: settings)
            } catch {
                guard turn == id else { return }
                fail(error as? VoiceFailure ?? .busy)
            }
        }
    }

    func stop() {
        if phase == .starting {
            cancel()
            onError?("Recording wasn’t ready. Hold the shortcut until the microphone is listening.")
            return
        }
        guard phase == .listening, let turn else { return }
        phase = .finishing
        disconnect(discard: false)
        timeout(id: turn, seconds: 15)
    }

    func cancel() {
        turn = nil
        job?.cancel()
        job = nil
        deadline?.cancel()
        deadline = nil
        disconnect(discard: true)
        partial = ""
        phase = .idle
    }

    private func fail(_ error: VoiceFailure) {
        let preview = partial
        cancel()
        partial = preview
        onError?(error.localizedDescription)
    }

    private func listen(id: UUID, handsFree: Bool, vocabulary: [String], settings: VoiceSettings) async throws {
        let mic = makeInput()
        input = mic
        let device = try await mic.open()
        try Task.checkCancellation()
        guard turn == id else { return }
        let buffers = try VoiceStream(from: device, endpoint: settings.endpoint, onFailure: { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, self.turn == id else { return }
                self.fail(error)
            }
        }) { [weak self] level, stop in
            Task { @MainActor [weak self] in
                guard let self, self.turn == id, self.phase == .listening else { return }
                self.level = level
                if handsFree && stop { self.stop() }
            }
        }
        stream = buffers
        try mic.start(buffers) { [weak self] in
            guard let self, self.turn == id, self.phase == .listening else { return }
            self.fail(.interrupted)
        }
        // Release closes the producer. Already captured frames remain available
        // even when model inspection and format negotiation have not completed.
        phase = .listening
        timeout(id: id, seconds: 15)
        let pass = try await prepare(vocabulary, settings)
        try Task.checkCancellation()
        let format = try await pass.audioFormat()
        try Task.checkCancellation()
        guard turn == id else { return }
        let frames = try buffers.converted(to: format)
        if phase == .listening { timeout(id: id, seconds: 600, finish: true) }
        let result = try await pass.run(onPartial: { [weak self] text in
            Task { @MainActor [weak self] in
                guard let self, self.turn == id else { return }
                self.partial = text
            }
        }) { analyzer in
            try await analyzer.analyzeSequence(frames)
        }
        try buffers.check()
        guard turn == id else { return }
        guard phase == .finishing else { throw VoiceFailure.interrupted }
        let text = result.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw VoiceFailure.quiet }
        turn = nil
        deadline?.cancel()
        deadline = nil
        job = nil
        phase = .idle
        partial = ""
        onFinal?(text)
    }

    private func disconnect(discard: Bool) {
        input?.stop()
        input = nil
        stream?.end(discard: discard)
        stream = nil
        level = 0
    }

    private func timeout(id: UUID, seconds: Int, finish: Bool = false) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.turn == id else { return }
            if finish && self.phase == .listening { self.stop() }
            else { self.fail(.stalled) }
        }
    }
}
