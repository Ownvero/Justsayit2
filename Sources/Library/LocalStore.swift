import Foundation
import SQLite3

enum StorageFailure: LocalizedError {
    case unavailable, newer, invalid
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Couldn’t save or read the local library. Check disk space and folder permissions."
        case .newer: return "This library needs a newer version of Just Say It."
        case .invalid: return "The archive could not be verified."
        }
    }
}

/// A private connection for each transaction. Never pass a handle to views or hold a lock over audio work.
final class LocalStore: Sendable {
    #if SNAPSHOTS
    static let shared = LocalStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    #else
    static let shared = LocalStore(directory: URL.applicationSupportDirectory.appending(path: "JustSayIt2"))
    #endif
    let directory: URL
    init(directory: URL) { self.directory = directory }

    func read(_ key: String) throws -> Data? {
        try transaction { db in
            try db.rows("SELECT value FROM library WHERE name=?", [.text(key)]) { $0.data(0) }.first
        }
    }
    func write(_ key: String, _ data: Data) throws {
        try transaction { db in
            try db.run("INSERT OR REPLACE INTO library VALUES(?,?)", [.text(key), .data(data)])
        }
    }

    func transaction<T>(_ work: (Connection) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var handle: OpaquePointer?
        guard let resolved = realpath(directory.path, nil) else { throw StorageFailure.unavailable }
        defer { free(resolved) }
        let code = sqlite3_open_v2(String(cString: resolved) + "/Library.sqlite", &handle,
                                   SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOFOLLOW, nil)
        defer { sqlite3_close(handle) }
        guard code == SQLITE_OK, let handle else { throw StorageFailure.unavailable }
        sqlite3_busy_timeout(handle, 2000)
        let db = Connection(handle: handle)
        try db.run("PRAGMA secure_delete=ON")
        try db.run("PRAGMA temp_store=MEMORY")
        try db.run("BEGIN IMMEDIATE")
        do {
            let version = try db.rows("PRAGMA user_version") { $0.int(0) }.first ?? -1
            guard (0...2).contains(version) else { throw StorageFailure.newer }
            if version == 0 {
                try db.run("CREATE TABLE library(name TEXT PRIMARY KEY, value BLOB NOT NULL)")
                try db.run("PRAGMA user_version=1")
            }
            if version < 2 {
                try db.run("CREATE TABLE history(id TEXT UNIQUE, at REAL, raw TEXT, body TEXT, app TEXT, outcome TEXT)")
                try db.run("CREATE INDEX history_time ON history(at DESC)")
                try db.run("CREATE VIRTUAL TABLE words USING fts5(raw, body, app, content='history', content_rowid='rowid')")
                try db.run("INSERT INTO words(words, rank) VALUES('secure-delete', 1)")
                try db.run("CREATE TRIGGER add_words AFTER INSERT ON history BEGIN INSERT INTO words(rowid,raw,body,app) VALUES(new.rowid,new.raw,new.body,new.app); END")
                try db.run("CREATE TRIGGER remove_words AFTER DELETE ON history BEGIN INSERT INTO words(words,rowid,raw,body,app) VALUES('delete',old.rowid,old.raw,old.body,old.app); END")
                try db.run("PRAGMA user_version=2")
            }
            let value = try work(db)
            try db.run("COMMIT")
            return value
        } catch {
            try? db.run("ROLLBACK")
            throw error
        }
    }
}

enum BindingValue { case text(String), data(Data), number(Double) }

struct Row {
    fileprivate let stmt: OpaquePointer
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func string(_ i: Int32) -> String { String(decoding: data(i), as: UTF8.self) }
    func data(_ i: Int32) -> Data {
        guard let bytes = sqlite3_column_blob(stmt, i) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, i)))
    }
}

struct Connection {
    fileprivate let handle: OpaquePointer
    func run(_ sql: String, _ values: [BindingValue] = []) throws {
        _ = try rows(sql, values) { _ in true }
    }
    func rows<T>(_ sql: String, _ values: [BindingValue] = [], _ project: (Row) throws -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { throw StorageFailure.unavailable }
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let i = Int32(index+1)
            let code: Int32
            switch value {
            case .text(let text):
                code = sqlite3_bind_text(statement, i, text, Int32(text.utf8.count), copy)
            case .data(let data):
                code = data.isEmpty ? sqlite3_bind_zeroblob(statement, i, 0) : data.withUnsafeBytes {
                    sqlite3_bind_blob64(statement, i, $0.baseAddress, UInt64($0.count), copy)
                }
            case .number(let d): code = sqlite3_bind_double(statement, i, d)
            }
            guard code == SQLITE_OK else { throw StorageFailure.unavailable }
        }
        var items = [T]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: items.append(try project(Row(stmt: statement)))
            case SQLITE_DONE: return items
            default: throw StorageFailure.unavailable
            }
        }
    }
}
