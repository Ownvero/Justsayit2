import Foundation

struct MeetingPart: Codable, Equatable, Hashable {
    let file: String
    let offset: Double
    let source: String

    static func checkpoint(_ url: URL) -> Self? {
        let name = url.lastPathComponent
        let pieces = url.deletingPathExtension().lastPathComponent.split(separator: "-")
        guard url.pathExtension == "caf", pieces.count == 2, let ms = UInt64(pieces[0]),
              ["Microphone", "System", "Audio"].contains(pieces[1]) else { return nil }
        return .init(file: name, offset: Double(ms) / 1000, source: String(pieces[1]))
    }
}

struct MeetingLine: Codable, Identifiable, Equatable {
    var id = UUID()
    let part: MeetingPart
    var speaker: String
    var text: String
    let start: Double
    let duration: Double

    func matches(_ term: String) -> Bool {
        text.localizedStandardContains(term) || speaker.localizedStandardContains(term)
    }
}

struct MeetingItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case action = "Action", decision = "Decision"
    }
    var id = UUID()
    let sourceID: MeetingLine.ID
    var kind: Kind
    var text: String
    var owner = ""
    var due = ""
    var done = false

    func matches(_ term: String) -> Bool {
        [text, owner, due].contains { $0.localizedStandardContains(term) }
    }
}

struct MeetingNote: Codable, Identifiable {
    var id = UUID()
    var created = Date()
    var title: String
    var keepAudio: Bool
    var interrupted = false
    // Older checkpoints have no recorded language. Pin one on explicit resume.
    var localeCode: String?
    // Optional storage keeps catalogues created before meeting notes readable.
    private(set) var reviewed: [MeetingItem]?
    var items: [MeetingItem] { reviewed ?? [] }
    private(set) var lines = [MeetingLine]()
    private(set) var pending = [MeetingPart]()
    private(set) var processed = Set<String>()

    mutating func append(_ part: MeetingPart) {
        guard !processed.contains(part.file), !pending.contains(where: { $0.file == part.file }) else { return }
        pending.append(part)
        pending.sort { $0.offset < $1.offset }
    }

    mutating func complete(_ part: MeetingPart, transcript: [VoiceSegment]) {
        guard let index = pending.firstIndex(of: part) else { return }
        pending.remove(at: index)
        processed.insert(part.file)
        for result in transcript {
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            lines.append(.init(part: part, speaker: part.source, text: text,
                               start: part.offset + result.start, duration: result.duration))
        }
        lines.sort { $0.start < $1.start }
    }
}

extension MeetingNote {
    mutating func save(_ draft: MeetingItem) throws {
        var item = draft
        item.text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        item.owner = draft.kind == .action ? draft.owner.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        item.due = draft.kind == .action ? draft.due.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        item.done = draft.kind == .action && draft.done
        guard !item.text.isEmpty, lines.contains(where: { $0.id == item.sourceID }) else { throw MeetingFailure.invalid }
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            guard items[index].sourceID == item.sourceID else { throw MeetingFailure.invalid }
            reviewed?[index] = item
        } else {
            reviewed = items + [item]
        }
    }

    mutating func removeItem(_ id: MeetingItem.ID) {
        reviewed?.removeAll { $0.id == id }
    }

    mutating func edit(_ line: MeetingLine, allMatching: Bool = false) {
        guard let i = lines.firstIndex(where: { $0.id == line.id }) else { return }
        let old = lines[i].speaker
        if allMatching && old != line.speaker {
            for index in lines.indices where lines[index].speaker == old { lines[index].speaker = line.speaker }
        }
        lines[i].text = line.text
        lines[i].speaker = line.speaker
    }

    func matches(_ term: String) -> Bool {
        term.isEmpty || title.localizedStandardContains(term) ||
            lines.contains { $0.matches(term) } || items.contains { $0.matches(term) }
    }

    var decisions: [MeetingLine] {
        lines.filter { $0.text.range(of: #"(?i)\b(we decided|we agreed|the decision is|we chose)\b"#, options: .regularExpression) != nil }
    }

    var actions: [MeetingLine] {
        lines.filter { $0.text.range(of: #"(?i)\b(action item|next step|follow up|I will|we will|I['’]ll|we['’]ll)\b"#, options: .regularExpression) != nil }
    }

    var highlights: [MeetingLine] {
        let useful = lines.filter { $0.text.count > 24 }
        let candidates = useful.isEmpty ? lines : useful
        guard candidates.count > 3 else { return candidates }
        return [candidates[0], candidates[candidates.count / 2], candidates[candidates.count - 1]]
    }
}
