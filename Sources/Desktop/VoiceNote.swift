import Foundation
import AVFoundation
import Accelerate

enum NoteFailure: LocalizedError {
    case unsupported, tooLong, inCloud
    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a local audio file. For video or multiple files, use Meetings."
        case .tooLong: "This recording exceeds five minutes. Import it in Meetings for timed sections and playback."
        case .inCloud: "Download this file to your Mac first."
        }
    }
}

struct VoiceNote: Sendable {
    let raw: String
    let seconds: Double
    let peaks: [Double]

    static func read(_ url: URL, settings: VoiceSettings = VoiceSettings(), hints: [String] = [],
                     partial: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Self {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost" else { throw NoteFailure.unsupported }
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey, .volumeIsLocalKey])
        guard attributes.isRegularFile == true, attributes.volumeIsLocal == true else { throw NoteFailure.unsupported }
        if attributes.ubiquitousItemDownloadingStatus == .notDownloaded { throw NoteFailure.inCloud }
        guard let file = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              file.length > 0, file.processingFormat.sampleRate > 0 else { throw NoteFailure.unsupported }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        guard duration <= 300 else { throw NoteFailure.tooLong }
        let envelope = try waveform(file)
        let segments = try await VoiceFile.transcribe(url, vocabulary: hints, settings: settings, onPartial: partial)
        try Task.checkCancellation()
        let result = segments.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw VoiceFailure.quiet }
        return Self(raw: result, seconds: duration, peaks: envelope)
    }

    private static func waveform(_ file: AVAudioFile) throws -> [Double] {
        let bins = 96
        var peaks = [Float](repeating: 0, count: bins)
        guard let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { throw NoteFailure.unsupported }
        while file.framePosition < file.length {
            try Task.checkCancellation()
            let first = file.framePosition
            try file.read(into: pcm)
            guard let planes = pcm.floatChannelData, pcm.frameLength > 0 else { break }
            for channel in 0..<Int(pcm.format.channelCount) {
                var cursor = 0
                while cursor < pcm.frameLength {
                    let position = first + Int64(cursor)
                    let bin = min(bins-1, Int(position * Int64(bins) / file.length))
                    let next = (file.length * Int64(bin+1) + Int64(bins-1)) / Int64(bins)
                    let count = min(Int(pcm.frameLength)-cursor, max(1, Int(next-position)))
                    var peak: Float = 0
                    vDSP_maxmgv(planes[channel] + cursor, 1, &peak, vDSP_Length(count))
                    if peak.isFinite { peaks[bin] = max(peaks[bin], peak) }
                    cursor += count
                }
            }
        }
        let maximum = max(0.001, peaks.max() ?? 0)
        return peaks.map { sqrt(Double($0 / maximum)) }
    }
}
