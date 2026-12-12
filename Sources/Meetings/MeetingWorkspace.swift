import SwiftUI
import UniformTypeIdentifiers

struct MeetingWorkspace: View {
    @ObservedObject var desk: MeetingDesk
    let note: MeetingNote
    @State private var notes = false
    @State private var query = ""
    @State private var target: UUID?
    @State private var editing: MeetingLine?
    @State private var draft: MeetingItem?
    @State private var renaming = false
    @State private var title = ""
    @State private var deleting = false
    @State private var copied = false
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !desk.busy && (note.interrupted || !note.pending.isEmpty) {
                resume
            }
            if !note.lines.isEmpty {
                let matches = query.isEmpty ? [] : note.lines.filter { $0.matches(query) }
                controls(matches)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if notes { notebook }
                            else {
                                ForEach(note.lines) { line in
                                    transcriptRow(line).id(line.id)
                                }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .onChange(of: target, initial: true) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: notes) { _, _ in
                        if let target { proxy.scrollTo(target, anchor: .center) }
                    }
                    .onChange(of: desk.focus?.id) { _, _ in
                        if let id = desk.focus?.lineID ?? desk.focus?.itemID { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            } else if desk.busy {
                Text(desk.isRecording ? "Excerpts appear about every 12 seconds." : "Listening for speech in this file…")
                    .foregroundStyle(.secondary)
            } else if note.pending.isEmpty {
                ContentUnavailableView("No speech found", systemImage: "waveform.slash",
                                       description: Text("Check the language in Models and try again."))
            }
        }
        .onChange(of: desk.focus?.id, initial: true) { _, _ in
            guard let focus = desk.focus else { return }
            notes = focus.itemID != nil
            query = focus.query
            target = focus.itemID ?? focus.lineID
        }
        .sheet(item: $editing) { line in
            ExcerptEditor(line: line, note: note) { changed, all in
                try desk.update(note.id) { $0.edit(changed, allMatching: all) }
            }
        }
        .sheet(item: $draft) { item in
            if let source = note.lines.first(where: { $0.id == item.sourceID }) {
                MeetingItemEditor(item: item, source: source, existing: note.items.contains { $0.id == item.id }) { change in
                    try desk.update(note.id) { current in
                        if let change { try current.save(change) }
                        else { current.removeItem(item.id) }
                    }
                    if notes { target = change?.id }
                }
            }
        }
        .alert("Rename meeting", isPresented: $renaming) {
            TextField("Meeting name", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                do { try desk.update(note.id) { $0.title = title.trimmingCharacters(in: .whitespacesAndNewlines) } }
                catch { desk.report(error) }
            }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("Delete this meeting?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                do { try desk.remove(note.id) } catch { desk.report(error) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes notes, the transcript and any saved audio. The original import stays where it is.")
        }
        .task(id: copied) {
            if copied {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                copied = false
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { desk.stopPlaying(); desk.selected = nil } label: {
                Label("All meetings", systemImage: "chevron.left").labelStyle(.iconOnly)
            }.disabled(desk.busy).help("All meetings")
            Text(verbatim: note.title).font(.title3.weight(.medium)).lineLimit(1).help(note.title)
            Spacer(minLength: 2)
            Button {
                let board = NSPasteboard.general
                board.clearContents()
                copied = board.setString(note.notesText, forType: .string)
                if !copied { desk.error = "Couldn’t copy these notes. Try exporting them instead." }
            } label: {
                Label(copied ? "Copied" : "Copy notes", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .fixedSize().disabled(desk.busy || note.items.isEmpty)
            .help("Copy only saved decisions and actions with their source times")
            Menu("Export") {
                Button("Meeting notes (.txt)…") { export(nil) }.disabled(note.items.isEmpty)
                Menu("Transcript") {
                    ForEach(MeetingFormat.allCases, id: \.rawValue) { format in
                        Button(format.rawValue.uppercased() + "…") { export(format) }
                    }
                }
            }.fixedSize().disabled(note.lines.isEmpty || desk.busy)
            Menu {
                Button("Rename meeting…") { title = note.title; renaming = true }
                Divider()
                Button("Delete meeting…", role: .destructive) { deleting = true }
            } label: { Label("Meeting options", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }
            .menuIndicator(.hidden).fixedSize().disabled(desk.busy)
        }
    }

    private var resume: some View {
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

    private func controls(_ matches: [MeetingLine]) -> some View {
        let index = matches.firstIndex { $0.id == target } ?? 0
        func step(_ direction: Int) {
            guard !matches.isEmpty else { return }
            target = matches[(index + direction + matches.count) % matches.count].id
        }
        return HStack(spacing: 8) {
            Picker("View", selection: Binding(get: { notes }, set: { showNotes in
                notes = showNotes
                target = showNotes ? nil : matches.first?.id
            })) {
                Text("Transcript").tag(false)
                Text(note.items.isEmpty ? "Notes" : "Notes (\(note.items.count))").tag(true)
            }.pickerStyle(.segmented).fixedSize().labelsHidden()
            Spacer(minLength: 4)
            if notes {
                let count = note.items.filter { $0.kind == .action && !$0.done }.count
                if count > 0 { Text(count == 1 ? "1 open action" : "\(count) open actions").foregroundStyle(.secondary) }
            } else {
                HStack(spacing: 6) {
                    Button("Find in transcript", systemImage: "magnifyingglass") { searching = true }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                        .keyboardShortcut("f").help("Find in transcript")
                    TextField("Find words or speakers", text: $query)
                        .textFieldStyle(.plain).focused($searching)
                        .onSubmit { step(1) }
                        .onChange(of: query) { _, _ in target = matches.first?.id }
                    if !query.isEmpty {
                        Text(matches.isEmpty ? "No matches" : "\(index+1) of \(matches.count)")
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                        Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 8).frame(maxWidth: 285, minHeight: 28)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(searching ? Color.accentColor : .clear))
                if !query.isEmpty {
                    Group {
                        Button("Previous match", systemImage: "chevron.up") { step(-1) }
                        Button("Next match", systemImage: "chevron.down") { step(1) }
                    }.disabled(matches.count < 2).labelStyle(.iconOnly)
                }
            }
        }
    }

    private func export(_ format: MeetingFormat?) {
        let panel = NSSavePanel()
        let ext = format?.rawValue ?? "txt"
        panel.nameFieldStringValue = format == nil ? "Meeting notes.txt" : "Transcript." + ext
        if let type = UTType(filenameExtension: ext) { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try format.map { try note.export($0) } ?? Data(note.notesText.utf8)
            try data.write(to: url, options: .atomic)
        } catch { desk.error = "Couldn’t save the file. Check folder access and available space." }
    }

    @ViewBuilder private func playback(_ line: MeetingLine) -> some View {
        if note.keepAudio {
            let playing = desk.playing == line.id
            Button { desk.play(line) } label: {
                Label(playing ? "Stop playback" : "Play excerpt", systemImage: playing ? "stop.fill" : "play.fill")
                    .labelStyle(.iconOnly).frame(width: 18, height: 18)
            }.buttonStyle(.borderless).disabled(desk.isRecording)
        }
    }

    private func transcriptRow(_ line: MeetingLine) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 10) {
                playback(line)
                Text(MeetingNote.stamp(line.start)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    highlighted(line.speaker).fontWeight(.medium)
                    highlighted(line.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button("Edit excerpt", systemImage: "pencil") { editing = line }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(desk.busy).help("Edit speaker and text")
                Menu {
                    Button("Add action…", systemImage: "checklist") { add(.action, from: line) }
                    Button("Add decision…", systemImage: "bookmark") { add(.decision, from: line) }
                } label: {
                    Label("Add to meeting notes", systemImage: "plus.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(desk.busy).help("Add an action or decision")
            }
            .padding(.vertical, 12).padding(.horizontal, 8)
            .background(target == line.id ? Color.accentColor.opacity(0.10) : .clear)
        }
    }

    private func highlighted(_ text: String) -> Text {
        guard !query.isEmpty, let range = text.localizedStandardRange(of: query) else { return Text(verbatim: text) }
        var styled = AttributedString(text)
        if let match = Range(range, in: styled) {
            styled[match].backgroundColor = Color.yellow.opacity(0.36)
            styled[match].inlinePresentationIntent = .stronglyEmphasized
        }
        return Text(styled)
    }

    private func add(_ kind: MeetingItem.Kind, from line: MeetingLine) {
        draft = MeetingItem(sourceID: line.id, kind: kind, text: line.text)
    }

    private func evidence(_ line: MeetingLine) -> some View {
        Button {
            query = ""
            notes = false
            target = line.id
        } label: {
            Text(MeetingNote.stamp(line.start)).monospacedDigit()
        }.buttonStyle(.link).fixedSize().help("Show this excerpt in context")
    }

    @ViewBuilder private var notebook: some View {
        let savedActions = Set(note.items.filter { $0.kind == .action }.map(\.sourceID))
        let savedDecisions = Set(note.items.filter { $0.kind == .decision }.map(\.sourceID))
        let actions = note.actions.filter { !savedActions.contains($0.id) }
        let decisions = note.decisions.filter { !savedDecisions.contains($0.id) }
        let sources = Dictionary(note.lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if note.items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Build your meeting notes").font(.headline)
                Text("Use + beside an excerpt to save an action or decision. Each note links back to its source.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Browse transcript") { notes = false }.buttonStyle(.link)
            }
            .padding(.vertical, 12)
        }
        ForEach([MeetingItem.Kind.action, .decision], id: \.self) { kind in
            let items = note.items.filter { $0.kind == kind }
            if !items.isEmpty {
                Text(kind == .action ? "Actions" : "Decisions")
                    .font(.headline).padding(.top, 12).padding(.bottom, 8)
                ForEach(items) { item in
                    itemRow(item, source: sources[item.sourceID]).id(item.id)
                }
            }
        }
        if !actions.isEmpty || !decisions.isEmpty {
            Text("Review excerpts").font(.headline).padding(.top, 20).padding(.bottom, 4)
            Text("These phrases may be worth saving. They stay out of copied and exported notes until you add them.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
            ForEach(actions) { line in suggestion(.action, line) }
            ForEach(decisions) { line in suggestion(.decision, line) }
        }
        DisclosureGroup("Sample excerpts from the transcript") {
            ForEach(note.highlights) { line in
                HStack(alignment: .top, spacing: 10) {
                    evidence(line)
                    playback(line)
                    Text(verbatim: line.text).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.vertical, 8)
            }
        }.padding(.top, 16)
    }

    private func itemRow(_ item: MeetingItem, source: MeetingLine?) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 10) {
                if item.kind == .action {
                    Toggle("Completed", isOn: Binding(
                        get: { item.done }, set: { value in
                            var changed = item
                            changed.done = value
                            do { try desk.update(note.id) { try $0.save(changed) } } catch { desk.report(error) }
                        }))
                        .toggleStyle(.checkbox).labelsHidden().disabled(desk.busy)
                } else {
                    Image(systemName: "bookmark").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: item.text).strikethrough(item.done).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !item.owner.isEmpty || !item.due.isEmpty {
                        Text(verbatim: [item.owner, item.due.isEmpty ? "" : "Due " + item.due]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let source {
                        HStack(spacing: 8) {
                            evidence(source)
                            Text(verbatim: source.speaker).foregroundStyle(.secondary).lineLimit(1)
                            playback(source)
                        }.font(.callout)
                    } else { Text("Source unavailable").foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                Button("Edit note", systemImage: "pencil") { draft = item }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(desk.busy || source == nil)
            }
            .padding(.vertical, 12).padding(.horizontal, 8)
            .background(target == item.id ? Color.accentColor.opacity(0.10) : .clear)
        }
    }

    private func suggestion(_ kind: MeetingItem.Kind, _ line: MeetingLine) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .top, spacing: 10) {
                evidence(line)
                playback(line)
                Text(verbatim: line.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                Button(kind == .action ? "Add action…" : "Add decision…") { add(kind, from: line) }
                    .fixedSize().disabled(desk.busy)
            }.padding(.vertical, 12)
        }
    }
}
