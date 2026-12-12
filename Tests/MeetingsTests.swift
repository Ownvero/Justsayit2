import Foundation
import PDFKit
import AVFoundation

@main struct MeetingsTests {
    @MainActor static func main() async throws {
        var note = MeetingNote(title: "Release", keepAudio: false)
        let part = MeetingPart(file: "1234-Microphone.caf", offset: 1.234, source: "Microphone")
        note.append(part)
        note.append(part)
        precondition(note.pending.count == 1)
        note.complete(part, transcript: [.init(text: "We decided to delay.", start: 1, duration: 2)])
        note.complete(part, transcript: [.init(text: "Duplicate", start: 1, duration: 2)])
        precondition(note.pending.isEmpty && note.lines.count == 1)
        precondition(note.lines[0].start == 2.234)
        var line = note.lines[0]
        line.speaker = "=Name"
        line.text = "We agreed to delay, until Friday."
        note.edit(line)
        let decoded = try JSONDecoder().decode(MeetingNote.self, from: JSONEncoder().encode(note))
        precondition(decoded.decisions.first?.text == line.text && decoded.actions.isEmpty)
        precondition(decoded.matches("FRIDAY") && !decoded.matches("Monday"))
        for format in MeetingFormat.allCases {
            let bytes = try decoded.export(format)
            if format == .pdf {
                precondition(PDFDocument(data: bytes)?.string?.contains("Friday") == true)
            } else {
                let body = String(decoding: bytes, as: UTF8.self)
                precondition(body.contains("Friday"))
                if format == .srt { precondition(body.contains("00:00:02,234 --> 00:00:04,234")) }
                if format == .vtt { precondition(body.hasPrefix("WEBVTT\n\n00:00:02.234")) }
                if format == .csv { precondition(body.contains("'=Name")) }
            }
        }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16000)!
        pcm.frameLength = 16000
        pcm.floatChannelData![0].initialize(repeating: 0, count: 16000)
        var sealed = [MeetingPart]()
        let writer = MeetingWriter(folder: directory, source: "Microphone") { sealed.append($0) }
        for i in 0..<13 { try writer.write(pcm, offset: Double(i)) }
        writer.finish()
        precondition(sealed.count >= 2)
        let frames = try sealed.map { part -> Int64 in
            let url = directory.appending(path: part.file)
            precondition(MeetingPart.checkpoint(url) == part)
            return try AVAudioFile(forReading: url).length
        }
        precondition(frames.reduce(0, +) == 13 * 16000)
        let store = LocalStore(directory: directory)
        let library = MeetingLibrary(store: store)
        let recording = MeetingNote(title: "Interrupted", keepAudio: false, interrupted: true)
        let media = try library.createFolder(for: recording.id)
        try library.save(recording)
        let first = sealed.first!
        let copy = media.appending(path: first.file)
        try FileManager.default.copyItem(at: directory.appending(path: first.file), to: copy)
        var reopened = try library.open()
        precondition(reopened.count == 1 && reopened[0].pending == [first])
        reopened[0].complete(first, transcript: [])
        try library.save(reopened[0])
        let resumed = try library.open()
        precondition(resumed[0].pending.isEmpty && !FileManager.default.fileExists(atPath: copy.path))
        try library.remove(recording.id)
        let remaining = try library.open()
        precondition(remaining.isEmpty && !FileManager.default.fileExists(atPath: media.path))
        if let input = CommandLine.arguments.dropFirst().first {
            let desk = MeetingDesk(store: store)
            let url = URL(fileURLWithPath: input)
            desk.addFiles([url, url], keep: false)
            while desk.busy { try await Task.sleep(for: .milliseconds(100)) }
            if let error = desk.error { print(error) }
            precondition(desk.notes.count == 2 && desk.notes.allSatisfy { !$0.lines.isEmpty && $0.pending.isEmpty })
            let restored = try library.open()
            precondition(restored.count == 2 && restored[0].lines.count == desk.notes[0].lines.count)
            try desk.eraseAll()
            let cleared = try library.open()
            precondition(cleared.isEmpty)
            print("Batch media import, recognition and purge passed")
        }
        print("Meeting checkpoints, editing, audio, interrupted recovery and exports passed")
    }
}
