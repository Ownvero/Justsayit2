import AVFoundation
import ScreenCaptureKit

/// One writer per input. Only the capture queue touches these objects.
/// Close files before publishing them so transcription can overlap capture.
final class MeetingWriter {
    private let folder: URL
    private let source: String
    private let sealed: (MeetingPart) -> Void
    private var output: AVAudioFile?
    private var part: MeetingPart?
    private var lastTime: UInt64?

    init(folder: URL, source: String, sealed: @escaping (MeetingPart) -> Void) {
        self.folder = folder
        self.source = source
        self.sealed = sealed
    }

    func write(_ input: AVAudioPCMBuffer, offset: Double) throws {
        let format = input.format
        if let file = output, let part {
            let end = Double(file.length) / file.processingFormat.sampleRate + part.offset
            if end - part.offset >= (source == "Audio" ? 120 : 12) || file.processingFormat != format || abs(end - offset) > 0.25 { finish() }
        }
        if output == nil {
            if let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity,
               free < 128 * 1024 * 1024 { throw CocoaError(.fileWriteOutOfSpace) }
            let ms = max(lastTime.map { $0 + 1 } ?? 0, UInt64((offset * 1000).rounded()))
            let name = "\(ms)-\(source).caf"
            output = try AVAudioFile(forWriting: folder.appending(path: name), settings: format.settings,
                                     commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            lastTime = ms
            part = .init(file: name, offset: Double(ms)/1000, source: source)
        }
        try output?.write(from: input)
    }

    static func pcm(_ sample: CMSampleBuffer) throws -> AVAudioPCMBuffer {
        guard sample.presentationTimeStamp.seconds.isFinite, let description = sample.formatDescription,
              sample.numSamples > 0, sample.numSamples < Int(UInt32.max) else { throw MeetingFailure.invalid }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(sample.numSamples))
        else { throw MeetingFailure.invalid }
        buffer.frameLength = buffer.frameCapacity
        try sample.copyPCMData(fromRange: 0..<sample.numSamples, into: buffer.mutableAudioBufferList)
        return buffer
    }

    func finish() {
        output = nil
        if let part { sealed(part) }
        part = nil
    }
}

enum MeetingFailure: LocalizedError {
    case busy, system, interrupted, invalid, tooLarge
    var errorDescription: String? {
        switch self {
        case .busy: return "Stop the active recording before starting a meeting."
        case .system: return "Allow Screen & System Audio Recording in System Settings, or record just the microphone."
        case .interrupted: return "Recording stopped. Review the saved audio and resume transcription if needed."
        case .invalid: return "This local recording cannot be opened."
        case .tooLarge: return "Choose up to 50 local files at once."
        }
    }
}

final class MeetingCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, SCStreamOutput, SCStreamDelegate {
    private let samples = DispatchQueue(label: "meeting.samples", qos: .userInitiated)
    private let session = AVCaptureSession()
    private var stream: SCStream?
    private var observers = [NSObjectProtocol]()
    private var closed = false
    private var epoch: Double?
    private let mic: MeetingWriter
    private let system: MeetingWriter
    private let failed: @Sendable (Error) -> Void

    init(folder: URL, sealed: @escaping (MeetingPart) -> Void, failed: @escaping @Sendable (Error) -> Void) {
        mic = MeetingWriter(folder: folder, source: "Microphone", sealed: sealed)
        system = MeetingWriter(folder: folder, source: "System", sealed: sealed)
        self.failed = failed
    }

    func start(includeSystem: Bool) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceFailure.permission }
        try Task.checkCancellation()
        if includeSystem {
            let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            try Task.checkCancellation()
            guard let display = available.displays.first else { throw MeetingFailure.system }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.captureMicrophone = true
            config.excludesCurrentProcessAudio = true
            config.channelCount = 1
            config.sampleRate = 16000
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            let capture = SCStream(filter: filter, configuration: config, delegate: self)
            // Do not subscribe to screen frames. Both audio tracks use one stream clock.
            try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: samples)
            try capture.addStreamOutput(self, type: .microphone, sampleHandlerQueue: samples)
            stream = capture
            try await capture.startCapture()
        } else {
            guard let device = AVCaptureDevice.default(for: .audio) else { throw VoiceFailure.device }
            let input = try AVCaptureDeviceInput(device: device)
            let output = AVCaptureAudioDataOutput()
            guard session.canAddInput(input) else { throw VoiceFailure.device }
            session.addInput(input)
            guard session.canAddOutput(output) else { throw VoiceFailure.device }
            output.setSampleBufferDelegate(self, queue: samples)
            session.addOutput(output)
            for event in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: event, object: session, queue: nil) { [failed] _ in
                    failed(MeetingFailure.interrupted)
                })
            }
            try Task.checkCancellation()
            session.startRunning()
            guard session.isRunning else { throw VoiceFailure.device }
        }
    }

    func finish() async {
        for item in observers { NotificationCenter.default.removeObserver(item) }
        observers = []
        if session.isRunning { session.stopRunning() }
        if let stream { try? await stream.stopCapture() }
        stream = nil
        samples.sync {
            closed = true
            mic.finish()
            system.finish()
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { failed(MeetingFailure.interrupted) }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio || type == .microphone { ingest(sample, writer: type == .audio ? system : mic) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        ingest(sample, writer: mic)
    }

    private func ingest(_ sample: CMSampleBuffer, writer: MeetingWriter) {
        guard !closed, sample.numSamples > 0 else { return }
        do {
            let time = sample.presentationTimeStamp.seconds
            let buffer = try MeetingWriter.pcm(sample)
            let origin = epoch ?? time
            epoch = origin
            try writer.write(buffer, offset: max(0, time-origin))
        } catch {
            closed = true
            failed(error)
        }
    }
}
