import Foundation

@main struct SearchTests {
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LocalStore(directory: dir)
        let old = Entry(raw: "Bristol draft", text: "Bristol final", app: "Writer", outcome: .local)
        try store.save(old)
        let phrase = QuickMatch(title: "Bristol", detail: "Shipping address", action: .copy("Bristol, UK"), kind: .snippet)
        let menu = QuickMatch(title: "Settings", detail: "Keyboard shortcuts", action: .page("Settings"), kind: .page)
        let index = QuickIndex(commands: [menu], items: [phrase])
        let empty = try index.find("", in: store)
        precondition(empty.count == 1 && empty[0].title == "Settings", "Do not disclose history on open")
        let result = try index.find("Bristol", in: store)
        precondition(result.count == 2 && result[0].title == "Bristol" && result[1].title == old.text)
        let mixed = try index.find("SHIPPING bris", in: store)
        precondition(mixed.first?.action == .copy("Bristol, UK"))
        let punctuation = try index.find("?!", in: store)
        precondition(punctuation.isEmpty)
        try store.delete(old.id)
        let after = try index.find("bristol", in: store)
        precondition(after.count == 1)
        print("Private search, term ranking and deleted entry checks passed")
    }
}
