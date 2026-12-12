import Foundation
@main struct LibraryChecks {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let db = LocalStore(directory: dir)
        try db.write("dictionary", Data([0, 1, 255]))
        let bytes = try LocalStore(directory: dir).read("dictionary")
        precondition(bytes == Data([0, 1, 255]))
        let entry = Entry(raw: "don't send", text: "Don’t send.", app: "Editor", outcome: .held)
        try db.save(entry)
        let result = try db.search("send")
        precondition(result.first == entry)
        let secret = UUID().uuidString
        let archive = try db.sealHistory(password: secret)
        try db.delete(entry.id)
        let removed = try db.search("send")
        precondition(removed.isEmpty)
        do {
            try db.restoreHistory(archive, password: UUID().uuidString)
            fatalError("accepted a wrong key")
        } catch {}
        var flipped = archive
        flipped[flipped.count - 2] ^= 1
        do {
            try db.restoreHistory(flipped, password: secret)
            fatalError("accepted modified data")
        } catch {}
        try db.restoreHistory(archive, password: secret)
        try db.restoreHistory(archive, password: secret)
        let reopened = try db.search("send")
        precondition(reopened == [entry])
        try db.purge()
        let empty = try db.search("")
        precondition(empty.isEmpty)
        print("Library checks passed")
    }
}
