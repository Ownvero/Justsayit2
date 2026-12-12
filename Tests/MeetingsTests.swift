import Foundation
import PDFKit
import AVFoundation
import SwiftUI

@main struct MeetingsTests {
    @MainActor static func main() async throws {
        if CommandLine.arguments.dropFirst().first == "--layout" {
            try layouts()
            return
        }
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
        var reviewed = decoded
        precondition(reviewed.items.isEmpty && reviewed.notesText.isEmpty)
        var decision = MeetingItem(sourceID: line.id, kind: .decision, text: "Delay until Friday")
        try reviewed.save(decision)
        decision.text = "Delay until Friday afternoon"
        try reviewed.save(decision)
        precondition(reviewed.items.count == 1)
        let orphaned = MeetingItem(sourceID: UUID(), kind: .action, text: "No evidence")
        do { try reviewed.save(orphaned); preconditionFailure("Accepted a missing source") }
        catch MeetingFailure.invalid {}
        precondition(reviewed.notesText.contains("Delay until Friday afternoon"))
        precondition(reviewed.notesText.contains("00:00:02") && !reviewed.notesText.contains("We agreed"))
        precondition(reviewed.matches("afternoon") && !reviewed.matches("No evidence"))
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
        // A delayed UI callback must never play the rest of the recording.
        var sample = MeetingNote(title: "Trim", keepAudio: true)
        let clip = sealed.last!
        let clipFolder = try library.createFolder(for: sample.id)
        try FileManager.default.copyItem(at: directory.appending(path: clip.file), to: clipFolder.appending(path: clip.file))
        sample.append(clip)
        sample.complete(clip, transcript: [
            .init(text: "A", start: 0.25, duration: 0.125), .init(text: "B", start: 0.75, duration: 1.5)
        ])
        let trim = try library.excerpt(sample.lines[0], in: sample)
        precondition(trim.start == 4000 && trim.count == 2000)
        let tail = try library.excerpt(sample.lines[1], in: sample)
        precondition(tail.start == 12000 && tail.count == 4000)
        precondition((try? library.excerpt(line, in: sample)) == nil)
        sample.keepAudio = false
        precondition((try? library.excerpt(sample.lines[0], in: sample)) == nil)
        try library.remove(sample.id)
        let later = MeetingPart(file: "5000-Microphone.caf", offset: 5, source: "Microphone")
        reviewed.append(later)
        reviewed.complete(later, transcript: [
            .init(text: "I will send the plan", start: 0, duration: 1),
            .init(text: "Not a commitment", start: 1, duration: 1)
        ])
        try library.save(reviewed)
        let workspace = MeetingDesk(store: store)
        precondition(workspace.open(reviewed.id, matching: "send"))
        let source = reviewed.lines[1]
        precondition(workspace.focus?.lineID == source.id)
        var action = MeetingItem(sourceID: source.id, kind: .action, text: "Send plan", owner: "Team A", due: "Monday")
        try workspace.update(reviewed.id) { try $0.save(action) }
        action.done = true
        try workspace.update(reviewed.id) { try $0.save(action) }
        var speaker = source
        speaker.speaker = "Guest"
        try workspace.update(reviewed.id) { $0.edit(speaker, allMatching: true) }
        let after = MeetingDesk(store: store)
        precondition(after.open(reviewed.id, matching: "team a"))
        precondition(after.focus?.itemID == action.id && after.current?.items.count == 2)
        precondition(after.current?.lines.map(\.speaker) == ["=Name", "Guest", "Guest"])
        precondition(after.current?.notesText.contains("[x] Send plan · Owner Team A · Due Monday · Guest [00:00:05]") == true)
        precondition(after.current?.notesText.contains("Not a commitment") == false)
        try after.update(reviewed.id) { $0.removeItem(action.id) }
        precondition(after.current?.items.count == 1 && after.current?.lines.count == 3)
        try after.eraseAll()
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
        print("Meeting checkpoints, linked notes, speaker corrections, audio ranges, recovery and exports passed")
    }

    // Opt-in layout review uses only synthetic labels in a fresh, temporary catalogue.
    @MainActor private static func layouts() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalStore(directory: directory)
        let output = URL(fileURLWithPath: ".build/tests/meeting-layouts", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        func draw(_ name: String, desk: MeetingDesk, dark: Bool = false) throws {
            let bounds = NSRect(x: 0, y: 0, width: 700, height: 550)
            let view = NSHostingView(rootView: MeetingsView(desk: desk).padding(12)
                .frame(width: bounds.width, height: bounds.height)
                .background(.background).environment(\.colorScheme, dark ? .dark : .light))
            let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = view
            window.orderBack(nil)
            defer { window.orderOut(nil) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.35))
            let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds)!
            view.cacheDisplay(in: bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: output.appending(path: name + ".png"))
        }
        try draw("empty", desk: MeetingDesk(store: store))
        var note = MeetingNote(title: "Workspace layout · 01", keepAudio: true)
        let part = MeetingPart(file: "0-Audio.caf", offset: 0, source: "Audio")
        note.append(part)
        note.complete(part, transcript: (1...18).map { index in
            VoiceSegment(text: "Placeholder row \(index) • " + String(repeating: "Aa ", count: 20),
                         start: Double(index * 14), duration: 8)
        })
        for index in 0..<4 {
            try note.save(MeetingItem(sourceID: note.lines[index].id, kind: index < 2 ? .action : .decision,
                                      text: "Sample item \(index + 1)", owner: "Group A", due: "Day 5", done: index == 1))
        }
        try MeetingLibrary(store: store).save(note)
        let desk = MeetingDesk(store: store)
        try draw("archive", desk: desk)
        desk.open(note.id, matching: "row 14")
        try draw("evidence", desk: desk)
        desk.open(note.id, matching: "Sample item 3")
        try draw("notes", desk: desk, dark: true)
        print("Rendered four synthetic meeting layouts")
    }
}
