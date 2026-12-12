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
        // A broken row prevents the desk from loading any notes. Purge still owns
        // every meeting row and recording, including orphan files.
        try library.save(recording)
        let validMedia = try library.createFolder(for: recording.id)
        let orphan = try library.createFolder(for: UUID())
        for folder in [validMedia, orphan] {
            try FileManager.default.copyItem(at: directory.appending(path: first.file), to: folder.appending(path: first.file))
        }
        let corrupt = "meeting/v1/" + UUID().uuidString
        try store.write(corrupt, Data("invalid".utf8))
        let unrelated = Data("other settings".utf8)
        try store.write("writing.v2", unrelated)
        let damaged = MeetingDesk(store: store)
        precondition(damaged.error != nil && damaged.notes.isEmpty)
        try damaged.eraseAll()
        let brokenRow = try store.read(corrupt)
        let untouched = try store.read("writing.v2")
        guard brokenRow == nil, (try library.open()).isEmpty,
              !FileManager.default.fileExists(atPath: validMedia.path),
              !FileManager.default.fileExists(atPath: orphan.path),
              untouched == unrelated, FileManager.default.fileExists(atPath: directory.appending(path: first.file).path)
        else { print("Purge failed with a damaged catalogue"); exit(1) }
        try damaged.eraseAll() // repeated purge with no audio directory
        if let input = CommandLine.arguments.dropFirst().first {
            let desk = MeetingDesk(store: store)
            let url = URL(fileURLWithPath: input)
            let defaults = UserDefaults.standard
            let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            defer { defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain) }
            defaults.setVolatileDomain(["voice.locale": "en-GB"], forName: UserDefaults.argumentDomain)
            desk.addFiles([url, url], keep: false)
            do { try desk.eraseAll(); preconditionFailure("Purge accepted while importing") }
            catch MeetingFailure.busy {}
            defaults.setVolatileDomain(["voice.locale": "zz-ZZ"], forName: UserDefaults.argumentDomain)
            while desk.busy { try await Task.sleep(for: .milliseconds(100)) }
            if let error = desk.error { print(error); exit(1) }
            precondition(desk.notes.count == 2 && desk.notes.allSatisfy { !$0.lines.isEmpty && $0.pending.isEmpty })
            let restored = try library.open()
            precondition(restored.count == 2 && restored[0].lines.count == desk.notes[0].lines.count)
            precondition(restored.allSatisfy { $0.localeCode == "en-GB" })
            try desk.eraseAll()
            // Simulate a restart with a different active language. Older notes
            // require the language shown on the resume button before processing.
            for language in ["en-GB", nil] as [String?] {
                var pending = MeetingNote(title: "Resume", keepAudio: false, interrupted: true, localeCode: language)
                for part in try await library.importTrack(from: url, into: pending.id) { pending.append(part) }
                try library.save(pending)
                let restarted = MeetingDesk(store: store)
                restarted.resume(pending.id)
                if language == nil {
                    precondition(!restarted.busy && restarted.error != nil)
                    restarted.resume(pending.id, legacyLocale: "en-GB")
                }
                while restarted.busy { try await Task.sleep(for: .milliseconds(100)) }
                let finished = try library.open()
                precondition(finished.count == 1 && finished[0].localeCode == "en-GB")
                precondition(!finished[0].lines.isEmpty && finished[0].pending.isEmpty)
                try restarted.eraseAll()
            }
            let cleared = try library.open()
            precondition(cleared.isEmpty)
            print("Batch media import, recognition and purge passed")
        }
        print("Meeting checkpoints, editing, audio, interrupted recovery and exports passed")
    }
}
