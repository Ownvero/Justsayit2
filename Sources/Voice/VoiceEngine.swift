import AppKit
import AVFoundation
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
    private var input: AVAudioEngine?
    private var stream: VoiceStream?
    private var observations = Set<AnyCancellable>()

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
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceFailure.permission }
        case .authorized: break
        default: throw VoiceFailure.permission
        }
        try Task.checkCancellation()
        timeout(id: id, seconds: 15)
        let pass = try await SpeechPass(vocabulary: vocabulary, settings: settings)
        let format = try await pass.audioFormat()
        try Task.checkCancellation()
        guard turn == id else { return }

        let mic = AVAudioEngine()
        let device = mic.inputNode.outputFormat(forBus: 0)
        guard device.channelCount > 0, device.sampleRate > 0 else { throw VoiceFailure.device }
        let buffers = try VoiceStream(from: device, to: format, endpoint: settings.endpoint) { [weak self] level, stop in
            Task { @MainActor [weak self] in
                guard let self, self.turn == id, self.phase == .listening else { return }
                self.level = level
                if handsFree && stop { self.stop() }
            }
        }
        input = mic
        stream = buffers
        mic.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            buffers.push(buffer)
        }
        mic.prepare()
        do { try mic.start() }
        catch { throw VoiceFailure.device }
        trackInterruptions(mic: mic, id: id)
        phase = .listening
        timeout(id: id, seconds: 600)
        let result = try await pass.run(onPartial: { [weak self] text in
            Task { @MainActor [weak self] in
                guard let self, self.turn == id else { return }
                self.partial = text
            }
        }) { analyzer in
            try await analyzer.analyzeSequence(buffers.inputs)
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
        observations.removeAll()
        input?.inputNode.removeTap(onBus: 0)
        input?.stop()
        input = nil
        stream?.end(discard: discard)
        stream = nil
        level = 0
    }

    private func trackInterruptions(mic: AVAudioEngine, id: UUID) {
        let route = NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: mic)
        let sleep = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
        route.merge(with: sleep).receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.turn == id, self.phase == .listening else { return }
            self.fail(.interrupted)
        }.store(in: &observations)
    }

    private func timeout(id: UUID, seconds: Int) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, self.turn == id else { return }
            if self.phase == .listening { self.stop() }
            else { self.fail(.stalled) }
        }
    }
}
