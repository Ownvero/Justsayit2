import SwiftUI
import UniformTypeIdentifiers

struct MeetingsView: View {
    @ObservedObject private var desk: MeetingDesk
    init(desk: MeetingDesk) { self.desk = desk }
    init() { desk = .shared }

    @State private var query = ""
    @State private var lineQuery = ""
    @State private var showConsent = false
    @State private var importing = [URL]()
    @State private var editing: MeetingLine?
    @State private var confirmDelete = false
    @State private var summary = false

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
                detail(note)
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
                    TextField("Find a meeting or phrase", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                }
                archive
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $showConsent) { MeetingConsent(files: importing, desk: desk) }
        .sheet(item: $editing) { line in MeetingEdit(line: line) { desk.edit($0) } }
        .alert("Delete this meeting?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                guard let id = desk.selected else { return }
                do { try desk.remove(id) } catch { desk.report(error) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes the local transcript and any saved audio. The original import stays where it is.")
        }
        .onChange(of: desk.selected) { _, _ in lineQuery = ""; summary = false }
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
                            desk.selected = note.id
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: note.title).font(.headline).lineLimit(1)
                                    Text(verbatim: note.lines.first?.text ?? (note.pending.isEmpty ? "No speech found" : "Awaiting transcription"))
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

    @ViewBuilder private func detail(_ note: MeetingNote) -> some View {
        HStack(spacing: 12) {
            Button { desk.stopPlaying(); desk.selected = nil } label: {
                Label("All meetings", systemImage: "chevron.left")
            }.disabled(desk.busy)
            Text(verbatim: note.title).font(.headline).lineLimit(1)
            Spacer(minLength: 0)
            Menu("Export") {
                ForEach(MeetingFormat.allCases, id: \.rawValue) { format in
                    Button(format.rawValue.uppercased()) { export(note, format) }
                }
            }.fixedSize().disabled(note.lines.isEmpty || desk.busy)
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("Delete meeting", systemImage: "trash").labelStyle(.iconOnly)
            }.disabled(desk.busy)
        }
        if !desk.busy && (note.interrupted || !note.pending.isEmpty) {
            HStack(spacing: 8) {
                Text(note.interrupted ? "Interrupted. The final section may be incomplete." : "Transcription paused.")
                Spacer()
                if !note.pending.isEmpty {
                    let code = note.localeCode ?? VoiceSettings().localeCode
                    Button("Resume in " + (Locale.current.localizedString(forIdentifier: code) ?? code)) {
                        desk.resume(note.id, legacyLocale: code)
                    }
                }
            }
        }
        if !note.lines.isEmpty {
            HStack(spacing: 16) {
                Picker("View", selection: $summary) {
                    Text("Transcript").tag(false)
                    Text("Summary").tag(true)
                }.pickerStyle(.segmented).fixedSize().labelsHidden()
                Spacer()
                if !summary {
                    TextField("Find words or speakers", text: $lineQuery)
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if summary {
                        Text("Excerpts from the beginning, middle and end. Review flagged phrases in context.")
                            .foregroundStyle(.secondary).padding(.bottom, 8)
                        section("Highlights", note.highlights, note)
                        section("Possible decisions", note.decisions, note)
                        section("Possible actions", note.actions, note)
                    } else {
                        let lines = note.lines.filter {
                            lineQuery.isEmpty || $0.speaker.localizedCaseInsensitiveContains(lineQuery)
                                || $0.text.localizedCaseInsensitiveContains(lineQuery)
                        }
                        if lines.isEmpty {
                            Button("No matches · Clear search") { lineQuery = "" }
                        } else {
                            ForEach(lines) { row($0, note) }
                        }
                    }
                }
            }
        } else if desk.busy {
            Text(desk.isRecording ? "Transcript sections appear about every 12 seconds." : "Listening for speech in this file…")
                .foregroundStyle(.secondary)
        } else if note.pending.isEmpty {
            ContentUnavailableView("No speech found", systemImage: "waveform.slash",
                                   description: Text("Check the language in Models and try again."))
        }
    }

    private func section(_ title: String, _ lines: [MeetingLine], _ note: MeetingNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.top, 16)
            if lines.isEmpty { Text("No matching phrases").foregroundStyle(.secondary) }
            ForEach(lines) { row($0, note) }
        }
    }

    private func row(_ line: MeetingLine, _ note: MeetingNote) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 12) {
                if note.keepAudio {
                    Button { desk.play(line) } label: {
                        let playing = desk.playing == line.id
                        Label(playing ? "Stop playback" : "Play excerpt", systemImage: playing ? "stop.fill" : "play.fill")
                            .labelStyle(.iconOnly).frame(width: 20)
                    }.buttonStyle(.borderless).disabled(desk.isRecording)
                }
                Text(MeetingNote.stamp(line.start)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: line.speaker).fontWeight(.medium)
                    Text(verbatim: line.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { editing = line } label: {
                    Label("Edit speaker and text", systemImage: "pencil").labelStyle(.iconOnly)
                }.buttonStyle(.borderless).disabled(desk.busy)
            }
            .padding(.vertical, 12)
        }
    }

    private func export(_ note: MeetingNote, _ format: MeetingFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Transcript." + format.rawValue
        if let type = UTType(filenameExtension: format.rawValue) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try note.export(format).write(to: url, options: .atomic) } catch { desk.report(error) }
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

private struct MeetingEdit: View {
    @State var line: MeetingLine
    let save: (MeetingLine) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit excerpt").font(.title2.weight(.medium))
            TextField("Speaker", text: $line.speaker).textFieldStyle(.roundedBorder)
            TextField("Transcript", text: $line.text, axis: .vertical)
                .lineLimit(4...12).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(line); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled([line.text, line.speaker].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }.padding(24).frame(width: 440)
    }
}
