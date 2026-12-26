import Foundation
import SQLite3

/// A single current manuscript. Old edit journals are folded into this row once.
final class TrialDraftStore {
    private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private var lastSaved: (String, NSRange)?

    static func open() throws -> TrialDraftStore? {
        var name = "trial-draft.sqlite"
        #if DEBUG
        if let run = UserDefaults.standard.string(forKey: "ct-draft-qa"), let id = UUID(uuidString: run) { name = "trial-qa-\(id).sqlite" }
        #endif
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        return try TrialDraftStore(url: directory.appendingPathComponent(name))
    }

    init(url: URL) throws {
        try check(sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil))
        try execute("PRAGMA journal_mode=WAL")
        // Commit on every edit so a process kill cannot lose the last key.
        // WAL normal sync keeps device fsync off the per-keystroke path.
        try execute("PRAGMA synchronous=NORMAL")
        try execute("BEGIN IMMEDIATE")
        do {
            try execute("CREATE TABLE IF NOT EXISTS manuscript (id INTEGER PRIMARY KEY CHECK(id=1), ink TEXT NOT NULL, pos INTEGER NOT NULL, len INTEGER NOT NULL)")
            if try hasLegacyJournal() {
                try migrateJournal()
                try execute("DROP TABLE edits")
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
        // R40.3 旁边的文件在连接关闭时删掉、再开时新建：每次打开都重标。此时它们已经建好。
        for suffix in ["", "-wal", "-shm"] { URL(fileURLWithPath: url.path + suffix).excludeFromBackup() }
    }
    deinit { sqlite3_close(db) }

    private func check(_ result: Int32) throws {
        if result != SQLITE_OK { throw NSError(domain: "TrialDraft", code: Int(result)) }
    }
    private func execute(_ sql: String) throws { try check(sqlite3_exec(db, sql, nil, nil, nil)) }

    private func statement(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        try check(sqlite3_prepare_v2(db, sql, -1, &stmt, nil))
        return stmt
    }
    private func string(_ stmt: OpaquePointer?, _ column: Int32) -> String {
        let bytes = UnsafeBufferPointer(start: sqlite3_column_text(stmt,column), count: Int(sqlite3_column_bytes(stmt,column)))
        return String(decoding: bytes, as: UTF8.self)
    }
    private func hasLegacyJournal() throws -> Bool {
        let stmt = try statement("SELECT 1 FROM sqlite_master WHERE type='table' AND name='edits'")
        defer { sqlite3_finalize(stmt) }
        let result = sqlite3_step(stmt)
        if result == SQLITE_ROW { return true }
        if result != SQLITE_DONE { try check(result) }
        return false
    }

    private func migrateJournal() throws {
        let stmt = try statement("SELECT key,pos,len,ink FROM edits ORDER BY id")
        defer { sqlite3_finalize(stmt) }
        let paper = NSMutableString(string: "")
        var last: NSRange?
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            let pos = Int(sqlite3_column_int64(stmt,1)), len = Int(sqlite3_column_int64(stmt,2))
            guard pos >= 0, pos <= paper.length, len >= 0, len <= paper.length-pos else { try check(SQLITE_CORRUPT); return }
            let range = NSRange(location: pos,length: len)
            if string(stmt,0) == "cursor" { last = range }
            else {
                let ink = string(stmt,3)
                paper.replaceCharacters(in: range, with: ink)
                last = NSRange(location: pos + ink.utf16.count,length: 0)
            }
            status = sqlite3_step(stmt)
        }
        if status != SQLITE_DONE { try check(status) }
        if let last { try save(paper as String, selection: last) }
    }

    func load() throws -> (String, NSRange)? {
        let stmt = try statement("SELECT ink,pos,len FROM manuscript WHERE id=1")
        defer { sqlite3_finalize(stmt) }
        let result = sqlite3_step(stmt)
        if result == SQLITE_DONE { return nil }
        guard result == SQLITE_ROW else { try check(result); return nil }
        let text = string(stmt,0)
        let pos = min(text.utf16.count,max(0,Int(sqlite3_column_int64(stmt,1))))
        let len = min(text.utf16.count-pos,max(0,Int(sqlite3_column_int64(stmt,2))))
        lastSaved = (text,NSRange(location: pos,length: len))
        return lastSaved
    }

    func save(_ text: String, selection: NSRange) throws {
        let sameText = lastSaved?.0.utf8.elementsEqual(text.utf8) == true
        if sameText && lastSaved?.1 == selection { return }
        let sql = sameText ? "UPDATE manuscript SET pos=?1,len=?2 WHERE id=1"
                           : "INSERT OR REPLACE INTO manuscript(id,pos,len,ink) VALUES(1,?1,?2,?3)"
        let stmt = try statement(sql)
        defer { sqlite3_finalize(stmt) }
        try check(sqlite3_bind_int64(stmt,1,Int64(selection.location)))
        try check(sqlite3_bind_int64(stmt,2,Int64(selection.length)))
        if !sameText { try check(sqlite3_bind_text(stmt,3,text,Int32(text.utf8.count),transient)) }
        let result = sqlite3_step(stmt)
        if result != SQLITE_DONE { try check(result) }
        lastSaved = (text,selection)
    }
}
