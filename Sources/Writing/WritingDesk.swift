import Combine
import Foundation

@MainActor final class WritingDesk: ObservableObject {
    static let shared = WritingDesk(store: .shared)
    private static let key = "writing.v2"
    private let store: LocalStore
    @Published private(set) var rules = WritingRules()
    private(set) var locked = false

    init(store: LocalStore) {
        self.store = store
        do {
            if let data = try store.read(Self.key) {
                let loaded = try JSONDecoder().decode(WritingRules.self, from: data)
                guard loaded.version == 2 else { throw WritingError.format }
                rules = loaded
            }
        } catch {
            locked = true
            rules.literal = true
        }
    }

    var modeName: String { rules.literal ? WritingMode.verbatim.name : rules.mode.name }
    var hints: [String] {
        var observed = Set<String>()
        return Array(rules.entries.sorted { ($0.weight ?? 1) > ($1.weight ?? 1) }
            .map(\.preferred).filter { $0.count <= 100 && !$0.contains(where: \.isNewline)
                && observed.insert($0.lowercased()).inserted }.prefix(100))
    }

    func format(_ raw: String, bundle: String?) -> String {
        let locale = UserDefaults.standard.string(forKey: "voice.locale") ?? "en-GB"
        return rules.format(raw, bundle: bundle, english: locale.lowercased().hasPrefix("en"))
    }

    func snippet(_ name: String) -> String? { rules.snippet(name) }

    func update(_ edit: (inout WritingRules) throws -> Void) throws {
        guard !locked else { throw WritingError.unavailable }
        var next = rules
        try edit(&next)
        let data = try JSONEncoder().encode(next)
        guard data.count <= 8_000_000, next.entries.count <= 5000, next.snippets.count <= 5000 else {
            throw WritingError.tooLarge
        }
        try store.write(Self.key, data)
        rules = next
    }

    func remember(heard: String, preferred: String) throws {
        try save(WritingEntry(heard: heard, preferred: preferred), snippet: false)
    }

    func save(_ entry: WritingEntry, snippet: Bool) throws {
        let candidate = try entry.validated()
        try update { content in
            let path = snippet ? \WritingRules.snippets : \WritingRules.entries
            let others = content[keyPath: path].filter { $0.id != candidate.id }
            guard !others.contains(where: { $0.conflicts(with: candidate) }) else { throw WritingError.duplicate }
            content[keyPath: path] = others + [candidate]
        }
    }

    func remove(_ id: UUID, snippet: Bool) throws {
        try update { content in
            if snippet { content.snippets.removeAll { $0.id == id } }
            else { content.entries.removeAll { $0.id == id } }
        }
    }

    @discardableResult func merge(_ incoming: [WritingEntry]) throws -> Int {
        var added = 0
        try update { content in
            var known = Dictionary(grouping: content.entries, by: \.key)
            for entry in incoming {
                var row = try entry.validated()
                if known[row.key]?.contains(where: { $0.conflicts(with: row) }) == true { continue }
                row.id = UUID()
                known[row.key, default: []].append(row)
                content.entries.append(row)
                added += 1
            }
        }
        return added
    }

    /// Propose a single spelling edit. This never persists text or learns from a keystroke.
    func suggestion(before: String, after: String) -> WritingEntry? {
        guard !locked, before.utf8.count <= 16_384, after.utf8.count <= 16_384,
              before != after else { return nil }
        let source = before.split(whereSeparator: \.isWhitespace)
        let edited = after.split(whereSeparator: \.isWhitespace)
        let limit = min(source.count, edited.count)
        var prefix = 0, suffix = 0
        while prefix < limit && source[prefix] == edited[prefix] { prefix += 1 }
        while suffix < limit - prefix && source[source.count - suffix - 1] == edited[edited.count - suffix - 1] { suffix += 1 }
        guard prefix + suffix < limit, max(source.count, edited.count) - prefix - suffix <= 3 else { return nil }

        // The material around the changed words, including punctuation, must agree exactly.
        func phrase(_ text: String, _ words: [Substring]) -> Substring {
            let start = words[prefix].startIndex
            let end = words[words.count - suffix - 1].endIndex
            return text[start..<end].drop(while: { "“(\"".contains($0) })
                .dropLast(text[start..<end].reversed().prefix(while: { ".,?!;:)”\"".contains($0) }).count)
        }
        let left = phrase(before, source), right = phrase(after, edited)
        guard before[..<left.startIndex] == after[..<right.startIndex],
              before[left.endIndex...] == after[right.endIndex...],
              left != right, left.count <= 48, right.count <= 48,
              left.allSatisfy({ $0.isLetter || $0 == " " }),
              right.allSatisfy({ $0.isLetter || $0 == " " }) else { return nil }

        let old = left.lowercased().split(separator: " "), new = right.lowercased().split(separator: " ")
        // Two independent substitutions, a shared pivot or a duplicate source are ambiguous.
        guard min(old.count, new.count) == 1,
              before.lowercased().components(separatedBy: left.lowercased()).count == 2 else { return nil }
        let sensitiveWords: Set<Substring> = [
            "no", "nor", "not", "never", "nothing", "neither", "without", "cannot", "none",
            "will", "would", "shall", "should", "must", "can", "could", "may", "might", "agree", "agreed",
            "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
            "january", "february", "march", "april", "june", "july", "august", "september", "october",
            "november", "december", "yesterday", "today", "tomorrow", "one", "two", "three", "four",
            "five", "six", "seven", "eight", "nine", "ten", "zero", "hundred", "thousand", "million",
            "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
            "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"
        ]
        guard sensitiveWords.isDisjoint(with: old + new) else { return nil }
        func normalise(_ words: [Substring]) -> String {
            words.joined().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }
        let a = normalise(old), b = normalise(new)
        guard min(a.count, b.count) >= 4, a.first == b.first,
              left.range(of: #"\p{Ll}\p{Lu}"#, options: .regularExpression) == nil,
              Self.similarity(a, b) >= 0.7, (max(old.count, new.count) == 1 || a == b),
              !rules.entries.contains(where: { $0.key == left.lowercased() }) else { return nil }
        return WritingEntry(heard: String(left), preferred: String(right), collection: "Approved corrections")
    }

    func suggestions(for input: String) -> [WritingEntry] {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let sound = Self.sound(term), term.count <= 64 else { return [] }
        return rules.entries.filter { row in
            guard row.key != term, !row.excluded.contains(term), Self.sound(row.key) == sound else { return false }
            return Self.similarity(term, row.key) >= rules.similarity
        }
    }

    func exclude(_ term: String, from row: WritingEntry) throws {
        var entry = row
        entry.excluded.append(term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        try save(entry, snippet: false)
    }

    // A Soundex match only proposes a rule for review. It never edits dictated text.
    private static func sound(_ text: String) -> String? {
        guard (4...64).contains(text.count), let first = text.first,
              text.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let groups = ["bfpv", "cgjkqsxz", "dt", "l", "mn", "r"]
        var last = groups.firstIndex { $0.contains(first) }
        var code = String(first)
        for c in text.dropFirst() {
            if c == "h" || c == "w" { continue }
            let next = groups.firstIndex { $0.contains(c) }
            if let next, next != last { code += String(next + 1) }
            last = next
            if code.count >= 4 { break }
        }
        return code
    }

    private static func similarity(_ lhs: String, _ rhs: String) -> Double {
        var costs = Array(0...rhs.count)
        for (i, a) in lhs.enumerated() {
            var next = [i + 1]
            for (j, b) in rhs.enumerated() {
                next.append(min(costs[j + 1] + 1, next[j] + 1, costs[j] + (a == b ? 0 : 1)))
            }
            costs = next
        }
        return 1 - Double(costs[rhs.count]) / Double(max(lhs.count, rhs.count))
    }
}

private extension WritingEntry {
    func conflicts(with other: Self) -> Bool {
        sensitive && other.sensitive ? heard == other.heard : key == other.key
    }
}
