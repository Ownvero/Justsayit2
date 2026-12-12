import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DictionaryView: View {
    var body: some View { VocabularyView(snippet: false) }
}

struct SnippetsView: View {
    var body: some View { VocabularyView(snippet: true) }
}

private struct EntryImport: Identifiable {
    let id = UUID()
    let rows: [WritingEntry]
}

private struct VocabularyView: View {
    let snippet: Bool
    @ObservedObject private var desk = WritingDesk.shared
    @State private var query = ""
    @State private var collection = ""
    @State private var editing: WritingEntry?
    @State private var removing: WritingEntry?
    @State private var proposal: EntryImport?
    @State private var issue = ""
    @State private var notice = ""

    private var original: [WritingEntry] { snippet ? desk.rules.snippets : desk.rules.entries }
    private var groups: [String] { Set(original.map(\.collection)).sorted() }
    private var rows: [WritingEntry] {
        original.filter {
            (collection.isEmpty || $0.collection == collection) &&
            (query.isEmpty || $0.heard.localizedCaseInsensitiveContains(query)
                || $0.preferred.localizedCaseInsensitiveContains(query))
        }.sorted { $0.heard.localizedStandardCompare($1.heard) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                TextField(snippet ? "Find a snippet" : "Find a word or pronunciation", text: $query)
                    .textFieldStyle(.roundedBorder)
                if !groups.isEmpty {
                    Picker("Collection", selection: $collection) {
                        Text("All collections").tag("")
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(maxWidth: 156)
                }
                if !snippet { dictionaryMenu }
                Button(action: create) { Label(snippet ? "New snippet" : "Add word", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).keyboardShortcut("n", modifiers: [.command, .shift])
            }
            if desk.locked { Text(WritingError.unavailable.localizedDescription).foregroundStyle(.red) }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
            if !snippet && !query.isEmpty { suggestions }
            if rows.isEmpty {
                ContentUnavailableView {
                    Label(original.isEmpty ? (snippet ? "Save a phrase you often say" : "Teach Just Say It a name") : "No matches",
                          systemImage: original.isEmpty ? (snippet ? "text.quote" : "character.book.closed") : "magnifyingglass")
                } description: {
                    if original.isEmpty {
                        Text(snippet ? "Reuse a signature or reply by saying “insert snippet” and its name."
                             : "Add a spelling and how it sounds, or import a dictionary from Just Say It.")
                    } else {
                        Text("Try a different spelling or collection.")
                    }
                } actions: {
                    if original.isEmpty && !snippet { Button("Import dictionary…", action: load) }
                    if !original.isEmpty { Button("Clear filters") { query = ""; collection = "" } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { entry in
                            row(entry)
                            Divider()
                        }
                    }
                }
                Text(snippet ? "Say “insert snippet” followed by the name. The expansion is inserted as written."
                     : "Exact phrases apply automatically. Search for a similar spelling to review a suggestion.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .disabled(desk.locked)
        .sheet(item: $editing) { entry in
            EntryEditor(snippet: snippet, entry: entry) { saved in
                query = ""; collection = ""; notice = ""; issue = ""
            }
        }
        .sheet(item: $proposal) { pending in
            VStack(alignment: .leading, spacing: 16) {
                Text("Review \(pending.rows.count) entries").font(.title2)
                Text("Existing phrases take priority. Only add rules from a source you trust. They can change future dictation.")
                List(pending.rows.indices, id: \.self) { index in
                    let value = pending.rows[index]
                    VStack(alignment: .leading, spacing: 4) {
                        Text(value.heard)
                        Text(value.preferred).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button("Cancel") { proposal = nil }.keyboardShortcut(.cancelAction)
                    Button("Add new entries") {
                        proposal = nil
                        perform {
                            let count = try desk.merge(pending.rows)
                            notice = "Added \(count) · Skipped \(pending.rows.count - count)"
                            query = ""; collection = ""
                        }
                    }.buttonStyle(.borderedProminent).disabled(pending.rows.isEmpty)
                }
            }.padding(24).frame(width: 500, height: 440)
        }
        .confirmationDialog("Delete this entry?", isPresented: Binding(get: { removing != nil },
                                                                   set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { item in
            Button("Delete", role: .destructive) {
                perform { try desk.remove(item.id, snippet: snippet); collection = "" }
            }
        } message: { item in Text(item.heard) }
    }

    private func row(_ item: WritingEntry) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.heard).fontWeight(.medium).lineLimit(1)
                Text(item.preferred).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Text(item.collection).foregroundStyle(.secondary).lineLimit(1)
            Button("Edit") { editing = item }.accessibilityLabel("Edit " + item.heard)
            Button { removing = item } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).accessibilityLabel("Delete " + item.heard)
        }.padding(.vertical, 12)
    }

    @ViewBuilder private var suggestions: some View {
        let matches = desk.suggestions(for: query)
        if !matches.isEmpty {
            ForEach(Array(matches.prefix(3))) { entry in
                HStack {
                    Text("Sounds like “\(entry.preferred)”").lineLimit(1)
                    Spacer()
                    Button("Dismiss") { perform { try desk.exclude(query, from: entry) } }
                    Button("Review alias…") {
                        editing = WritingEntry(heard: query, preferred: entry.preferred, collection: entry.collection)
                    }
                }
            }
        }
    }

    private var dictionaryMenu: some View {
        Menu("Tools") {
            Button("Import CSV or JSON…", action: load)
            Button("Export CSV…") { export(csv: true) }.disabled(original.isEmpty)
            Button("Export JSON…") { export(csv: false) }.disabled(original.isEmpty)
            Divider()
            Menu("Vocabulary packs") {
                Button("Software engineering") { pack("Engineering", ["GitHub", "macOS", "SwiftUI", "PostgreSQL", "TypeScript", "GraphQL", "Kubernetes", "JavaScript", "SQLite", "Core ML"]) }
                Button("Film production") { pack("Film", ["B-roll", "ADR", "Foley", "dailies", "colour grading", "diegetic", "gimbal", "lavalier", "Steadicam", "timecode"]) }
            }
            Picker("Minimum spelling similarity", selection: Binding(
                get: { desk.rules.similarity },
                set: { score in perform { try desk.update { $0.similarity = score } } }
            )) {
                ForEach([0.5, 0.7, 0.9], id: \.self) { value in Text(value, format: .percent).tag(value) }
            }
        }.fixedSize()
    }

    private func pack(_ name: String, _ words: [String]) {
        proposal = EntryImport(rows: words.map { WritingEntry(heard: $0, preferred: $0, collection: name) })
    }

    private func create() {
        editing = .init(heard: query, preferred: snippet ? "" : query, collection: collection.isEmpty ? "Personal" : collection)
    }

    private func perform(_ action: () throws -> Void) {
        issue = ""; notice = ""
        do { try action() }
        catch { issue = error.localizedDescription }
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .commaSeparatedText]
        guard panel.runModal() == .OK, let file = panel.url else { return }
        perform {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 8_000_000 else { throw WritingError.tooLarge }
            let entries = try WritingArchive.read(Data(contentsOf: file), csv: file.pathExtension.lowercased() == "csv")
            proposal = EntryImport(rows: entries)
        }
    }

    private func export(csv: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [csv ? .commaSeparatedText : .json]
        panel.nameFieldStringValue = "Dictionary." + (csv ? "csv" : "json")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        perform {
            try WritingArchive.write(original, csv: csv).write(to: file, options: .atomic)
            notice = "Exported \(original.count) entries"
        }
    }
}

private struct EntryEditor: View {
    let snippet: Bool
    @State var entry: WritingEntry
    let onSave: (WritingEntry) -> Void
    @State private var issue = ""
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(snippet ? "Snippet" : "Word or phrase").font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(snippet ? "Spoken name" : "What you say")
                TextField(snippet ? "Signature" : "Type script", text: $entry.heard)
                    .focused($focused).accessibilityLabel(snippet ? "Spoken name" : "What you say")
                if snippet && !entry.key.isEmpty {
                    Text("Say “insert snippet \(entry.heard)”").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(snippet ? "Text to insert" : "Preferred spelling")
                if snippet {
                    TextEditor(text: $entry.preferred).font(.body)
                        .accessibilityLabel("Text to insert").frame(height: 132)
                } else {
                    TextField("TypeScript", text: $entry.preferred, axis: .vertical)
                        .lineLimit(1...4).accessibilityLabel("Preferred spelling")
                    Text("Use the same spelling in both fields to add a recognition hint.")
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent("Collection") { TextField("Personal", text: $entry.collection) }
            if !snippet {
                Toggle("Match capitalisation exactly", isOn: $entry.sensitive)
                if !entry.excluded.isEmpty {
                    HStack {
                        Text("Ignored suggestions").foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore all (\(entry.excluded.count))") { entry.excluded = [] }
                    }
                }
            }
            if !issue.isEmpty { Text(issue).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try WritingDesk.shared.save(entry, snippet: snippet)
                        onSave(entry)
                        dismiss()
                    } catch { issue = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(entry.key.isEmpty || entry.preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .frame(width: 400).padding(24)
        .onAppear { focused = true }
    }
}
