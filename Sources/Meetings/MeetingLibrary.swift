import Foundation
import AVFoundation

struct MeetingLibrary {
    let store: LocalStore
    private let prefix = "meeting/v1/"
    private var root: URL { store.directory.appending(path: "Meetings", directoryHint: .isDirectory) }

    func folder(_ id: UUID) -> URL { root.appending(path: id.uuidString, directoryHint: .isDirectory) }

    func createFolder(for id: UUID) throws -> URL {
        let path = folder(id)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return path
    }

    func save(_ note: MeetingNote) throws {
        try store.write(prefix + note.id.uuidString, JSONEncoder().encode(note))
    }

    func remove(_ id: UUID) throws {
        let dir = folder(id)
        if FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
        try store.transaction { try $0.run("DELETE FROM library WHERE name=?", [.text(prefix + id.uuidString)]) }
    }

    /// Purge even if one damaged record prevented the catalogue from opening.
    /// Keep rows until audio removal succeeds so a failed purge can be retried.
    func eraseAll() throws {
        do { try FileManager.default.removeItem(at: root) }
        catch CocoaError.fileNoSuchFile { }
        try store.transaction { try $0.run("DELETE FROM library WHERE name LIKE ?", [.text(prefix + "%")]) }
    }

    func media(_ part: MeetingPart, in id: UUID) throws -> URL {
        let url = folder(id).appending(path: part.file)
        guard MeetingPart.checkpoint(url) == part,
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw MeetingFailure.invalid }
        return url
    }

    func excerpt(_ line: MeetingLine, in note: MeetingNote) throws
        -> (file: AVAudioFile, start: AVAudioFramePosition, count: AVAudioFrameCount) {
        guard note.keepAudio, note.lines.contains(line), line.duration > 0 else { throw MeetingFailure.invalid }
        let file = try AVAudioFile(forReading: media(line.part, in: note.id))
        let rate = file.processingFormat.sampleRate
        let offset = line.start - line.part.offset
        guard let start = AVAudioFramePosition(exactly: (offset * rate).rounded()), start >= 0,
              let end = AVAudioFramePosition(exactly: ((offset + line.duration) * rate).rounded()),
              let count = AVAudioFrameCount(exactly: min(file.length, end) - start), count > 0
        else { throw MeetingFailure.invalid }
        return (file, start, count)
    }

    func open() throws -> [MeetingNote] {
        var notes = try store.transaction { db in
            try db.rows("SELECT value FROM library WHERE name LIKE ?", [.text(prefix + "%")]) {
                try JSONDecoder().decode(MeetingNote.self, from: $0.data(0))
            }
        }
        for i in notes.indices {
            let directory = folder(notes[i].id)
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                guard let part = MeetingPart.checkpoint(url) else { continue }
                if !notes[i].keepAudio && notes[i].processed.contains(part.file) {
                    // An interruption can occur after the DB commit but before media removal.
                    try FileManager.default.removeItem(at: url)
                } else {
                    notes[i].append(part)
                }
            }
        }
        return notes.sorted { $0.created > $1.created }
    }

    /// Decode the first audio track in bounded buffers. Leave the source untouched.
    /// A partial import can be transcribed after an interruption.
    func importTrack(from url: URL, into id: UUID) async throws -> [MeetingPart] {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw VoiceFailure.unreadable
        }
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw VoiceFailure.unreadable }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1
        ])
        guard reader.canAdd(output) else { throw VoiceFailure.unreadable }
        reader.add(output)
        var parts = [MeetingPart]()
        let writer = MeetingWriter(folder: try createFolder(for: id), source: "Audio") { parts.append($0) }
        try reader.start()
        defer { reader.cancelReading() }
        while try autoreleasepool(invoking: {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else { return false }
            if sample.numSamples > 0 {
                try writer.write(MeetingWriter.pcm(sample), offset: max(0, sample.presentationTimeStamp.seconds))
            }
            return true
        }) {}
        writer.finish()
        guard reader.status == .completed, !parts.isEmpty else { throw VoiceFailure.unreadable }
        return parts
    }
}
