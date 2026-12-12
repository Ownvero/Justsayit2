import Foundation

enum Outcome: String, Codable {
    case held = "Ready to copy", delivered = "Inserted", uncertain = "Check destination", local = "On this Mac"
}
struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    let raw: String
    var text: String
    let app: String
    var outcome: Outcome
}

extension Connection {
    func insert(_ item: Entry) throws {
        try run("INSERT OR IGNORE INTO history VALUES(?,?,?,?,?,?)", [
            .text(item.id.uuidString), .number(item.date.timeIntervalSinceReferenceDate),
            .text(item.raw), .text(item.text), .text(item.app), .text(item.outcome.rawValue)
        ])
    }
    func entries(matching query: String, limit: Int) throws -> [Entry] {
        let tokens = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).prefix(24)
        let base = "SELECT id,at,raw,body,app,outcome FROM history "
        let filter = tokens.isEmpty ? "" : "WHERE rowid IN (SELECT rowid FROM words WHERE words MATCH ?) "
        let term = tokens.map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
        let params: [BindingValue] = tokens.isEmpty ? [] : [.text(term)]
        return try rows(base + filter + "ORDER BY at DESC LIMIT ?", params + [.number(Double(limit))]) { row in
            guard let id = UUID(uuidString: row.string(0)),
                  let outcome = Outcome(rawValue: row.string(5)) else { throw StorageFailure.invalid }
            return Entry(id: id, date: Date(timeIntervalSinceReferenceDate: row.double(1)), raw: row.string(2),
                         text: row.string(3), app: row.string(4), outcome: outcome)
        }
    }
}

extension LocalStore {
    func save(_ entry: Entry) throws {
        try transaction { db in
            try db.run("DELETE FROM history WHERE id=?", [.text(entry.id.uuidString)])
            try db.insert(entry)
        }
    }
    func search(_ text: String, limit: Int = 250) throws -> [Entry] {
        try transaction { try $0.entries(matching: text, limit: limit) }
    }
    func delete(_ id: UUID) throws {
        try transaction { try $0.run("DELETE FROM history WHERE id=?", [.text(id.uuidString)]) }
    }
    func purge(before: Date = .distantFuture) throws {
        try transaction { try $0.run("DELETE FROM history WHERE at < ?", [.number(before.timeIntervalSinceReferenceDate)]) }
    }
}
