import Foundation

struct QuickMatch: Identifiable, Sendable {
    enum Kind: String, Sendable {
        case page = "Open", mode = "Use mode", snippet = "Copy snippet", dictionary = "Copy term"
        case history = "Review", meeting = "Open meeting", latest = "Copy latest", help = "Guide"
    }
    enum Command: Equatable, Sendable {
        case page(String), mode(String), copy(String), meeting(UUID), history(Entry), help
    }
    let id = UUID()
    let title: String
    let detail: String
    let action: Command
    let kind: Kind
}

struct QuickIndex: Sendable {
    let commands: [QuickMatch]
    let items: [QuickMatch]

    func find(_ query: String, in store: LocalStore, meetings: [QuickMatch] = []) throws -> [QuickMatch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return commands }
        let terms = q.split(whereSeparator: { $0.isWhitespace }).prefix(12).map(String.init)
        var scored = [(Int, QuickMatch)]()
        for item in commands + items {
            try Task.checkCancellation()
            guard terms.allSatisfy({ item.title.localizedStandardContains($0) || item.detail.localizedStandardContains($0) })
            else { continue }
            let score = item.title.localizedCaseInsensitiveCompare(q) == .orderedSame ? 0 :
                item.title.lowercased().hasPrefix(q.lowercased()) ? 1 : 2
            scored.append((score, item))
        }
        let matches = scored.sorted { $0.0 < $1.0 }.prefix(14).map(\.1)
        var result = matches + meetings.prefix(6)
        // Punctuation-only queries must not fall through to an unfiltered history read.
        if q.contains(where: { $0.isNumber || $0.isLetter }) {
            let saved = try store.search(q, limit: 8)
            result += saved.map {
                QuickMatch(title: String($0.text.prefix(120)), detail: $0.app + " · " + $0.date.formatted(),
                           action: .history($0), kind: .history)
            }
        }
        return result
    }
}
