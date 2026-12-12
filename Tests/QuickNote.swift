import Foundation
@main struct QuickNoteChecks {
    static func main() async throws {
        do {
            _ = try await VoiceNote.read(URL(string: "https://example.invalid/note.wav")!)
            fatalError("Non-local input accepted")
        } catch NoteFailure.unsupported {}
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        let note = try await VoiceNote.read(file)
        precondition(note.seconds > 2 && note.seconds < 6 && note.peaks.count == 96)
        precondition(note.peaks.max()! > 0.25 && note.peaks.max()! <= 1 && note.peaks.min()! < 0.1)
        precondition(note.raw.lowercased().contains("bristol"))
        print("Local voice note, real envelope, duration, transcript and non-file rejection passed")
    }
}
