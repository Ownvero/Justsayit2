import SwiftUI

struct HistoryView: View {
    @ObservedObject var session: Session
    @State private var query = ""
    @State private var rows: [Entry] = []
    @State private var limit = 100
    @State private var editing: Entry?
    @State private var deleting: Entry?
    @AppStorage("keepDays") private var retention = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                TextField("Search words or apps", text: $query).textFieldStyle(.roundedBorder)
                if retention == 0 {
                    Button("History is off") { session.page = .settings }
                }
            }
            if rows.isEmpty {
                ContentUnavailableView {
                    Label(query.isEmpty ? "No saved dictations" : "No matches", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text(query.isEmpty ? (retention == 0 ? "Turn on history in Settings to keep your original words and edits on this Mac." : "Your next dictation will appear here.") : "Try another word or app name.")
                } actions: {
                    if query.isEmpty && retention == 0 { Button("Open Settings") { session.page = .settings } }
                    else if !query.isEmpty { Button("Clear search") { query = "" } }
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(rows) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                    Text("·")
                                    Text(item.app)
                                    Spacer()
                                    Text(item.outcome.rawValue)
                                }.font(.callout).foregroundStyle(.secondary)
                                Text(item.text).lineLimit(5).textSelection(.enabled).lineSpacing(3)
                                HStack {
                                    Button("Copy") { session.copy(item.text) }
                                    Button("Compare and edit…") { editing = item }
                                    Spacer()
                                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = item }.labelsHidden()
                                }.controlSize(.small)
                            }
                            Divider()
                        }
                        if rows.count == limit {
                            Button("Show older entries") { limit += 100; reload() }
                        }
                    }.padding(.horizontal, 4)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: session.libraryRevision) { reload() }
        .onChange(of: query) { limit = 100; reload() }
        .sheet(item: $editing, onDismiss: reload) { EditorSheet(item: $0, session: session, stored: true) }
        .alert("Delete this dictation and its original?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { entry in
            Button("Delete", role: .destructive) {
                do {
                    try LocalStore.shared.delete(entry.id)
                    if session.latest?.id == entry.id { session.latest = nil }
                    reload()
                } catch { session.announce(error.localizedDescription, warning: true) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
    private func reload() {
        do { rows = try LocalStore.shared.search(query, limit: limit) }
        catch { session.announce(error.localizedDescription, warning: true) }
    }
}

struct EditorSheet: View {
    let item: Entry
    @ObservedObject var session: Session
    var stored = false
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var beforeTyping = ""
    @State private var undo: String?
    @State private var issue = ""
    @State private var submission: String?
    @State private var instruction = ""
    @State private var task: Task<Void,Never>?
    @State private var heard = ""
    @State private var correction = ""
    @AppStorage("translation") private var target = "fr"
    @AppStorage("direction") private var direction = "Correct punctuation and keep the original tone."
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Review dictation").font(.title2)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading) {
                    Text("Original").font(.headline)
                    ScrollView { Text(item.raw).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                Divider()
                VStack(alignment: .leading) {
                    Text("Edited text").font(.headline)
                    TextEditor(text: $draft).font(.body)
                }
            }.padding(12).background(.background, in: RoundedRectangle(cornerRadius: 8)).disabled(task != nil)
            HStack {
                Menu("Rewrite on this Mac") {
                    ForEach(Rewrite.allCases) { mode in
                        Button(mode == .translate ? "Translate to " + target : mode.rawValue) { run(mode) }
                    }
                }.fixedSize().disabled(task != nil)
                if let destination = Provider.destination {
                    Button("Use provider…") { submission = destination; instruction = Provider.instruction }
                        .disabled(task != nil)
                }
                if task != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Undo edit") { if let undo { draft = undo; beforeTyping = undo; self.undo = nil } }.disabled(undo == nil || task != nil)
                Button("Restore original") { undo = draft; draft = item.raw; beforeTyping = item.raw }.disabled(task != nil)
            }
            CorrectionSuggestion(before: beforeTyping, after: draft).disabled(task != nil)
            DisclosureGroup("Add another correction") {
                HStack {
                    TextField("What was heard", text: $heard)
                    Image(systemName: "arrow.right")
                    TextField("Preferred wording", text: $correction)
                    Button("Add to dictionary") {
                        do {
                            try WritingDesk.shared.remember(heard: heard, preferred: correction)
                            heard = ""; correction = ""; issue = "Correction saved in Dictionary"
                        } catch { issue = error.localizedDescription }
                    }.disabled(heard.isEmpty || correction.isEmpty)
                }.textFieldStyle(.roundedBorder).padding(.top, 8)
            }
            if !issue.isEmpty { Text(issue).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                Button("Copy") { session.copy(draft) }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Keep edit", action: save).keyboardShortcut(.defaultAction).disabled(task != nil || draft.isEmpty)
            }
        }.padding(24).frame(width: 720, height: 484)
        .onAppear { draft = item.text; beforeTyping = item.text }
        .onDisappear { task?.cancel() }
        .alert("Send this draft for editing?", isPresented: Binding(get: { submission != nil }, set: { if !$0 { submission = nil } }), presenting: submission) { destination in
            Button("Send draft") { run(nil, destination: destination) }
            Button("Cancel", role: .cancel) {}
        } message: { destination in
            Text("The edited text and this instruction will go to " + destination + ".\n\n" + instruction)
        }
    }
    private func run(_ mode: Rewrite?, destination: String? = nil) {
        let passage = draft
        issue = ""
        task = Task {
            defer { task = nil }
            do {
                let result: String
                if let mode {
                    result = try await mode.apply(passage, language: VoiceSettings().localeCode,
                                                  target: target, instruction: direction)
                } else if let destination {
                    result = try await Provider.edit(passage, instruction: instruction, expectedDestination: destination)
                } else { return }
                try Task.checkCancellation()
                guard !result.isEmpty, result != passage else { issue = "Your text is unchanged."; return }
                undo = passage; draft = result; beforeTyping = result
                issue = "Review names, numbers and meaning before keeping this edit."
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
    private func save() {
        var updated = item
        updated.text = draft
        do {
            if stored || session.keepDays != 0 { try LocalStore.shared.save(updated) }
            if session.latest?.id == item.id { session.latest = updated }
            session.libraryRevision += 1
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
