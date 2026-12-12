import AppKit
import AVFoundation
import Combine

/// Acquisition owns permission, the input node and device notifications.
/// Tests replace this physical boundary with a file of synthetic PCM.
@MainActor protocol VoiceInput: AnyObject {
    func open() async throws -> AVAudioFormat
    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) throws
    func stop()
}

@MainActor final class Microphone: VoiceInput {
    private var device: AVAudioEngine?
    private var tapped = false
    private var observations = Set<AnyCancellable>()

    func open() async throws -> AVAudioFormat {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceFailure.permission }
        case .authorized: break
        default: throw VoiceFailure.permission
        }
        try Task.checkCancellation()
        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw VoiceFailure.device }
        device = engine
        return format
    }

    func start(_ stream: VoiceStream, interrupted: @escaping @MainActor () -> Void) throws {
        guard let device, !tapped else { throw VoiceFailure.device }
        device.inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            stream.push(buffer)
        }
        tapped = true
        device.prepare()
        do { try device.start() }
        catch { throw VoiceFailure.device }

        let route = NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: device)
        let sleep = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
        route.merge(with: sleep).receive(on: DispatchQueue.main).sink { _ in
            interrupted()
        }.store(in: &observations)
    }

    func stop() {
        observations.removeAll()
        if tapped { device?.inputNode.removeTap(onBus: 0) }
        tapped = false
        device?.stop()
        device = nil
    }
}
