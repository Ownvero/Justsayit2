import Foundation

enum WritingError: LocalizedError {
    case format, tooLarge, invalidEntry, duplicate, unavailable
    var errorDescription: String? {
        switch self {
        case .format: "Use a Just Say It dictionary JSON file or UTF-8 CSV with heard and preferred columns."
        case .tooLarge: "Split the file into groups of up to 5,000 entries and 8 MB."
        case .invalidEntry: "Use a single-line phrase of up to 128 characters and an expansion of up to 8,192 characters."
        case .duplicate: "This phrase already has a rule. Edit that rule or use another phrase."
        case .unavailable: "Writing preferences could not be read. They are protected against further changes."
        }
    }
}

struct WritingArchive: Codable {
    let version: Int
    let entries: [WritingEntry]

    static func read(_ data: Data, csv: Bool) throws -> [WritingEntry] {
        guard data.count <= 8_000_000 else { throw WritingError.tooLarge }
        let rows: [WritingEntry]
        do {
            if csv { rows = try parseCSV(data) }
            else if let file = try? JSONDecoder().decode(Self.self, from: data) {
                guard file.version == 2 else { throw WritingError.format }
                rows = file.entries
            } else {
                rows = try legacy(data)
            }
        } catch { throw WritingError.format }
        guard rows.count <= 5000 else { throw WritingError.tooLarge }
        return try rows.map { try $0.validated() }
    }

    private static func legacy(_ data: Data) throws -> [WritingEntry] {
        guard let document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              document["version"] == nil || document["version"] as? Int == 1 else { throw WritingError.format }
        var found = false, output = [WritingEntry]()
        for section in ["replacements", "customWords", "terms", "items", "entries"] {
            guard let value = document[section] else { continue }
            guard let rows = value as? [Any] else { throw WritingError.format }
            found = true
            for row in rows {
                let fields = row as? [String: Any] ?? [:]
                if let term = row as? String ?? fields["text"] as? String {
                    output.append(.init(heard: term, preferred: term, collection: "Vocabulary",
                                        weight: fields["weight"] as? Double))
                } else {
                    let sources = fields["from"] ?? fields["triggers"]
                    let triggers = sources as? [String] ?? (sources as? String).map { [$0] } ?? []
                    guard !triggers.isEmpty, let preferred = (fields["to"] ?? fields["replacement"]) as? String,
                          let sensitive = (fields["caseSensitive"] ?? false) as? Bool else { throw WritingError.format }
                    for phrase in triggers {
                        output.append(.init(heard: phrase, preferred: preferred, collection: "Imported", sensitive: sensitive))
                    }
                }
            }
        }
        guard found else { throw WritingError.format }
        return output
    }

    private static let header = ["heard", "preferred", "collection", "caseSensitive", "weight", "excluded"]
    private static let dangerous = CharacterSet(charactersIn: "=+-@'").union(.whitespacesAndNewlines)

    static func write(_ rows: [WritingEntry], csv: Bool) throws -> Data {
        let encoder = JSONEncoder()
        guard csv else {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(Self(version: 2, entries: rows))
        }
        var output = header.joined(separator: ",") + "\r\n"
        for row in rows {
            let negatives = String(decoding: try encoder.encode(row.excluded), as: UTF8.self)
            let columns = [row.heard, row.preferred, row.collection, String(row.sensitive),
                           row.weight.map { String($0) } ?? "", negatives]
            output += columns.map { cell in
                let safe = cell.unicodeScalars.first.map { dangerous.contains($0) } == true ? "'" + cell : cell
                return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",") + "\r\n"
        }
        return Data(output.utf8)
    }

    private static func parseCSV(_ data: Data) throws -> [WritingEntry] {
        guard var input = String(data: data, encoding: .utf8) else { throw WritingError.format }
        if input.first == "\u{FEFF}" { input.removeFirst() }
        var quoted = false, closed = false, field = "", row = [String](), table = [[String]]()
        for char in input + "\n" {
            if quoted {
                if char == "\"" { closed = true; quoted = false }
                else { field.append(char) }
            } else if char == "," || char.isNewline {
                row.append(field)
                guard row.count <= header.count, table.count <= 5001 else { throw WritingError.format }
                field = ""
                closed = false
                if char.isNewline {
                    if row != [""] { table.append(row) }
                    row = []
                }
            } else if char == "\"" && (field.isEmpty || closed) {
                if closed { field.append("\"") }
                quoted = true
                closed = false
            } else {
                guard !closed && char != "\"" else { throw WritingError.format }
                field.append(char)
            }
        }
        guard !quoted, let titles = table.first,
              titles == header || titles == Array(header.prefix(2)) || titles == ["from", "to"] else {
            throw WritingError.format
        }
        return try table.dropFirst().map { columns in
            guard columns.count == titles.count else { throw WritingError.format }
            if columns.count == 2 { return WritingEntry(heard: columns[0], preferred: columns[1]) }
            let cells = columns.map { cell in
                cell.hasPrefix("'") && cell.dropFirst().unicodeScalars.first.map({ dangerous.contains($0) }) == true
                ? String(cell.dropFirst()) : cell
            }
            guard let sensitive = Bool(cells[3]), cells[4].isEmpty || Double(cells[4]) != nil else { throw WritingError.format }
            return try WritingEntry(heard: cells[0], preferred: cells[1], collection: cells[2],
                                    sensitive: sensitive, weight: Double(cells[4]),
                                    excluded: JSONDecoder().decode([String].self, from: Data(cells[5].utf8)))
        }
    }
}

extension WritingEntry {
    func validated() throws -> Self {
        var entry = self
        entry.heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.collection = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        if entry.collection.isEmpty { entry.collection = "Personal" }
        guard !entry.heard.isEmpty, !entry.heard.contains(where: \.isNewline), entry.heard.count <= 128,
              !preferred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, preferred.count <= 8192,
              entry.collection.count <= 80, (weight ?? 1).isFinite, excluded.count <= 64,
              excluded.allSatisfy({ $0.count <= 128 }), !entry.heard.contains("\0"), !preferred.contains("\0")
        else { throw WritingError.invalidEntry }
        return entry
    }
}
