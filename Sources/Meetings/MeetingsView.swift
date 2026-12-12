import SwiftUI
import UniformTypeIdentifiers

struct MeetingsView: View {
    @ObservedObject private var desk: MeetingDesk
    init(desk: MeetingDesk) { self.desk = desk }
    init() { desk = .shared }

    @State private var query = ""
    @State private var showConsent = false
    @State private var importing = [URL]()
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let message = desk.error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { desk.error = nil }
                }
            }
            if desk.busy { progress }
            if let note = desk.current {
                MeetingWorkspace(desk: desk, note: note).id(note.id)
            } else if desk.notes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "waveform.and.mic").font(.system(size: 32))
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("No meetings yet").font(.title3.weight(.medium))
                    Text("Record with permission or transcribe an audio or video file on this Mac.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        .frame(maxWidth: 320).fixedSize(horizontal: false, vertical: true)
                    actions.fixedSize().padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    actions
                    Spacer()
                    TextField("Search meetings and notes", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                }
                archive
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showConsent) { MeetingConsent(files: importing, desk: desk) }
        .onDisappear { desk.stopPlaying() }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button {
                importing = []
                showConsent = true
            } label: { Label("Record meeting", systemImage: "record.circle") }
                .buttonStyle(.borderedProminent)
            Button {
                let panel = NSOpenPanel()
                panel.allowsMultipleSelection = true
                panel.canChooseDirectories = false
                panel.allowedContentTypes = [.audio, .movie, .video]
                if panel.runModal() == .OK {
                    importing = panel.urls
                    showConsent = true
                }
            } label: { Label("Import", systemImage: "square.and.arrow.down") }
        }
        .disabled(desk.busy)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if desk.isRecording {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                } else { ProgressView().controlSize(.small) }
                Text(desk.progress)
                Spacer()
                if desk.isRecording {
                    Button("Stop recording", role: .destructive) { desk.stop() }.disabled(desk.stopping)
                } else {
                    Button("Cancel") { desk.pause() }
                }
            }
            if !desk.preview.isEmpty {
                Text(verbatim: desk.preview).foregroundStyle(.secondary).lineLimit(3).truncationMode(.head)
            }
        }.accessibilityElement(children: .contain)
    }

    @ViewBuilder private var archive: some View {
        let results = desk.notes.filter { $0.matches(query) }
        if results.isEmpty {
            ContentUnavailableView {
                Label("No matching meetings", systemImage: "magnifyingglass")
            } actions: {
                Button("Clear search") { query = "" }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { note in
                        Divider()
                        Button {
                            desk.open(note.id, matching: query)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: note.title).font(.headline).lineLimit(1)
                                    Text(verbatim: description(note))
                                        .foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if note.interrupted || !note.pending.isEmpty { Text("Review").foregroundStyle(.secondary) }
                                Text(note.created.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary).fixedSize()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 16).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(desk.busy)
                    }
                }
            }
        }
    }

    private func description(_ note: MeetingNote) -> String {
        if !query.isEmpty {
            if let line = note.lines.first(where: { $0.matches(query) }) {
                return MeetingNote.stamp(line.start) + " · " + line.text
            }
            if let item = note.items.first(where: { $0.matches(query) }) { return item.text }
        }
        let open = note.items.filter { $0.kind == .action && !$0.done }.count
        if open != 0 { return open == 1 ? "1 open action" : "\(open) open actions" }
        return note.items.first?.text ?? note.lines.first?.text ?? (note.pending.isEmpty ? "No speech found" : "Awaiting transcription")
    }
}

private struct MeetingConsent: View {
    let files: [URL]
    let desk: MeetingDesk
    @Environment(\.dismiss) private var dismiss
    @State private var system = false
    @State private var keep = false
    @State private var permission = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(files.isEmpty ? "Record a meeting" : "Transcribe \(files.count) file\(files.count == 1 ? "" : "s")")
                .font(.title2.weight(.medium))
            if files.isEmpty {
                Text("Just Say It will use your microphone until you stop recording.")
                Toggle("Also record audio from other apps", isOn: $system)
                if system {
                    Text("This includes notifications and calls. Use headphones to reduce echoes. macOS may request screen access. Only audio is saved.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Each file’s first audio track will be transcribed locally. The originals stay unchanged.")
            }
            Toggle("Keep audio for playback", isOn: $keep)
            Text(keep ? "Delete the meeting to remove the transcript and local audio." :
                 "Each audio section is stored temporarily until transcribed. Delete the meeting to remove unfinished audio.")
                .foregroundStyle(.secondary)
            Divider()
            Toggle(files.isEmpty ? "Everyone has agreed to be recorded" : "I have permission to transcribe these files", isOn: $permission)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(files.isEmpty ? "Start recording" : "Transcribe") {
                    dismiss()
                    if files.isEmpty { desk.record(includeSystem: system, keep: keep) }
                    else { desk.addFiles(files, keep: keep) }
                }.disabled(!permission).buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 440).fixedSize(horizontal: false, vertical: true)
    }
}
