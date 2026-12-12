import SwiftUI

struct FinderSheet: View {
    @ObservedObject var session: Session
    @ObservedObject private var desk = WritingDesk.shared
    @ObservedObject private var meetings = MeetingDesk.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool
    @State private var query = ""
    @State private var results = [QuickMatch]()
    @State private var index = 0
    @State private var editing: Entry?
    @State private var issue = ""
    @State private var searching = true
    @State private var displayed: Request?
    private struct Request: Equatable {
        let query: String
        let revision: Int
        let latest: Entry?
    }
    private var request: Request { .init(query: query, revision: session.libraryRevision, latest: session.latest) }

    private var commands: [QuickMatch] {
        var options = [QuickMatch]()
        if let item = session.latest {
            options.append(.init(title: "Copy latest dictation", detail: "Use the text on Home", action: .copy(item.text), kind: .latest))
        }
        options.append(.init(title: "Shortcut guide", detail: "Dictate, retake and edit by voice", action: .help, kind: .help))
        if !desk.rules.literal {
            options += WritingMode.allCases.map { mode in
                .init(title: mode.name, detail: "Default writing mode", action: .mode(mode.rawValue), kind: .mode)
            }
        }
        return options + Page.allCases.map {
            .init(title: $0.rawValue, detail: "Just Say It", action: .page($0.rawValue), kind: .page)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find words, meetings, snippets or actions", text: $query)
                    .textFieldStyle(.plain).focused($focus).onSubmit { select(index) }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = ""; focus = true }
                        .buttonStyle(.plain).labelsHidden()
                }
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).controlSize(.small)
            }.font(.system(size: 17)).padding(20)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { i, row in
                            Button { select(i) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: icon(row)).frame(width: 24).foregroundStyle(Color.voice)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.title).lineLimit(1)
                                        Text(row.detail).lineLimit(1).foregroundStyle(.secondary).font(.callout)
                                    }
                                    Spacer()
                                    Text(row.kind.rawValue).font(.callout).foregroundStyle(.secondary)
                                    Image(systemName: "return").opacity(index == i ? 1 : 0).accessibilityHidden(true)
                                }
                                .padding(.horizontal, 12).frame(height: 52)
                                .background(index == i ? Color.voice.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }.id(i).buttonStyle(.plain).accessibilityAddTraits(index == i ? .isSelected : [])
                        }
                    }.padding(8)
                }.onChange(of: index) { reader.scrollTo(index) }
            }
            .overlay {
                if results.isEmpty {
                    if searching { ProgressView().controlSize(.small) }
                    else { ContentUnavailableView("No matches", systemImage: "magnifyingglass", description: Text("Try part of a word or meeting title.")) }
                }
            }
            Divider()
            HStack {
                Text(issue.isEmpty ? "↑ ↓  Navigate     ↩  Choose" : issue)
                Spacer()
                Label("On this Mac", systemImage: "lock")
            }.font(.callout).foregroundStyle(.secondary).padding(16)
        }.frame(width: 624, height: 446)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { focus = true }
        .task(id: request) { await refresh() }
        .sheet(item: $editing, onDismiss: { Task { await refresh() } }) { EditorSheet(item: $0, session: session, stored: true) }
    }
    private func move(_ offset: Int) {
        guard !results.isEmpty else { return }
        index = (index + results.count + offset) % results.count
    }
    private func refresh() async {
        let current = request
        searching = true; results = []; index = 0
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        issue = ""
        guard !q.isEmpty else { results = commands; displayed = current; searching = false; return }
        do {
            try await Task.sleep(for: .milliseconds(90))
            let options = commands, terms = desk.rules.entries, snippets = desk.rules.snippets, notes = meetings.notes
            let job = Task.detached(priority: .userInitiated) {
                let items = terms.map { QuickMatch(title: $0.preferred, detail: $0.heard, action: .copy($0.preferred), kind: .dictionary) }
                    + snippets.map { QuickMatch(title: $0.heard, detail: $0.preferred, action: .copy($0.preferred), kind: .snippet) }
                var found = [QuickMatch]()
                for note in notes {
                    try Task.checkCancellation()
                    guard note.matches(q) else { continue }
                    let excerpt = note.lines.first { $0.matches(q) }?.text ?? note.created.formatted()
                    found.append(QuickMatch(title: note.title, detail: excerpt, action: .meeting(note.id), kind: .meeting))
                    if found.count == 6 { break }
                }
                return try QuickIndex(commands: options, items: items).find(q, in: .shared, meetings: found)
            }
            let rows = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
            try Task.checkCancellation()
            guard current == request else { return }
            results = rows; displayed = current; index = 0
        } catch is CancellationError { return }
        catch { issue = "Couldn’t read the library." }
        searching = false
    }
    private func select(_ i: Int) {
        guard results.indices.contains(i), !searching, displayed == request else { return }
        let entry = results[i]
        switch entry.action {
        case .page(let name): session.page = Page(rawValue: name) ?? .home
        case .mode(let raw):
            guard let mode = WritingMode(rawValue: raw), !desk.rules.literal else { return }
            do { try desk.update { $0.mode = mode }; session.announce("Default mode changed to " + mode.name) }
            catch { issue = error.localizedDescription; return }
        case .copy(let value): session.copy(value)
        case .meeting(let id):
            guard meetings.open(id, matching: query.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                issue = "Finish recording or importing before opening this meeting."; return
            }
            session.page = .meetings
        case .history(let item): editing = item; return
        case .help: session.page = .home; session.showGuide = true
        }
        dismiss()
    }
    private func icon(_ row: QuickMatch) -> String {
        switch row.kind {
        case .page: Page(rawValue: row.title)?.icon ?? "arrow.right"
        case .history: Page.history.icon
        case .meeting: Page.meetings.icon
        case .mode: Page.modes.icon
        case .snippet: Page.snippets.icon
        case .dictionary: Page.dictionary.icon
        case .latest: "doc.on.doc"
        case .help: "keyboard"
        }
    }
}
