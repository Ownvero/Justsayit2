import SwiftUI

struct ExcerptEditor: View {
    @State var line: MeetingLine
    let note: MeetingNote
    let save: (MeetingLine, Bool) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var all = false
    @State private var failed = false

    var body: some View {
        let original = note.lines.first { $0.id == line.id }?.speaker ?? ""
        let count = note.lines.filter { $0.speaker == original }.count
        let name = line.speaker.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit excerpt").font(.title2.weight(.medium))
            Text("Speaker").font(.headline)
            HStack {
                TextField("Speaker name", text: $line.speaker).textFieldStyle(.roundedBorder)
                Menu("Use existing") {
                    ForEach(Set(note.lines.map(\.speaker)).sorted(), id: \.self) { speaker in
                        Button(speaker) { line.speaker = speaker }
                    }
                }.fixedSize()
            }
            if count > 1 && name != original && !name.isEmpty {
                Toggle("Rename all \(count) excerpts labelled “\(original)” in this meeting", isOn: $all)
                Text("One audio channel can include several people. Check the other excerpts first.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text("Transcript").font(.headline)
            TextField("Transcript", text: $line.text, axis: .vertical)
                .lineLimit(4...10).textFieldStyle(.roundedBorder)
            if failed { Text("Couldn’t save. Check the library and try again.") }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var changed = line
                    changed.speaker = name
                    do { try save(changed, all); dismiss() } catch { failed = true }
                }.keyboardShortcut(.defaultAction)
                    .disabled(name.isEmpty || line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 460)
    }
}

struct MeetingItemEditor: View {
    @State var item: MeetingItem
    let source: MeetingLine
    let existing: Bool
    let save: (MeetingItem?) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var confirm = false

    private func commit(_ value: MeetingItem?) {
        do { try save(value); dismiss() } catch { failed = true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(existing ? "Edit note" : "Add to notes").font(.title2.weight(.medium))
                Spacer()
                Picker("Type", selection: $item.kind) {
                    ForEach(MeetingItem.Kind.allCases, id: \.self) { kind in Text(kind.rawValue).tag(kind) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: MeetingNote.stamp(source.start) + " · " + source.speaker)
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                ScrollView {
                    Text(verbatim: source.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 68)
            }
            Divider()
            Text(item.kind == .action ? "What needs doing?" : "What was decided?").font(.headline)
            TextField("Note", text: $item.text, axis: .vertical)
                .lineLimit(3...6).textFieldStyle(.roundedBorder)
            if item.kind == .action {
                HStack(spacing: 16) {
                    VStack(alignment: .leading) {
                        Text("Owner")
                        TextField("Optional", text: $item.owner)
                    }
                    VStack(alignment: .leading) {
                        Text("Due")
                        TextField("Optional", text: $item.due)
                    }
                }.textFieldStyle(.roundedBorder)
                Toggle("Completed", isOn: $item.done)
            }
            if failed { Text("Couldn’t save. Check the source excerpt and try again.") }
            HStack {
                if existing {
                    Button("Delete note…", role: .destructive) { confirm = true }
                        .confirmationDialog("Delete this note? The transcript stays unchanged.",
                                            isPresented: $confirm, titleVisibility: .visible) {
                            Button("Delete note", role: .destructive) { commit(nil) }
                        }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(existing ? "Save" : "Add to notes") { commit(item) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 480)
    }
}
