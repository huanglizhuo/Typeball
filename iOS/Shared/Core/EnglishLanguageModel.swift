import Foundation
import SQLite3

/// A read-only projection of KenLM's ARPA triples (history, word, log10 probability)
/// and backoff weights. SQLite pages the index on demand in the keyboard extension.
final class EnglishLanguageModel: @unchecked Sendable {
    private let lock = NSLock()
    private var database: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    convenience init?(bundle: Bundle) {
        guard let url = bundle.url(forResource: "english", withExtension: "sqlite") else { return nil }
        self.init(url: url)
    }
    init?(url: URL) {
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_exec(database, "PRAGMA cache_size=-128", nil, nil, nil)
    }
    deinit {
        lock.lock()
        for statement in statements.values { sqlite3_finalize(statement) }
        statements.removeAll()
        sqlite3_close(database)
        database = nil
        lock.unlock()
    }

    func shrinkMemory() {
        lock.lock()
        defer { lock.unlock() }
        if let database { sqlite3_db_release_memory(database) }
    }

    private func query<T>(_ sql: String, _ parameters: [String] = [], row: (OpaquePointer) -> T) -> [T] {
        lock.lock()
        defer { lock.unlock() }
        guard let database else { return [] }
        if statements[sql] == nil {
            var handle: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &handle, nil) == SQLITE_OK else { return [] }
            statements[sql] = handle
        }
        guard let stmt = statements[sql] else { return [] }
        defer { sqlite3_reset(stmt); sqlite3_clear_bindings(stmt) }
        for (index, param) in parameters.enumerated() {
            sqlite3_bind_text(stmt, Int32(index+1), param, -1, transient)
        }
        var output: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW { output.append(row(stmt)) }
        return output
    }
    private func word(_ stmt: OpaquePointer) -> String { String(cString: sqlite3_column_text(stmt, 0)) }
    /// R44 next.sqlite：最长的上下文说了算，空行表示什么也不给。缺表或坏库时是空的。
    func nextWords(after context: String) -> [String] {
        let contexts = NextWords.contexts(context)
        guard !contexts.isEmpty else { return [] }
        let marks = contexts.map { _ in "?" }.joined(separator: ",")
        let sql = "SELECT words FROM next WHERE context IN (\(marks)) ORDER BY length(context) DESC LIMIT 1"
        let rows = query(sql, contexts) { sqlite3_column_text($0, 0).map { String(cString: $0) } ?? "" }
        return NextWords.split(rows.first ?? "")
    }
    var vocabularyCount: Int { query("SELECT count(*) FROM grams WHERE ctx=''") { Int(sqlite3_column_int($0, 0)) }.first ?? 0 }
    var vocabulary: [String] { query("SELECT word FROM grams WHERE ctx=''", row: word) }

    func ranked(history: [String], prefix: String, limit: Int) -> [String] {
        let contexts = history.indices.map { history[$0...].joined(separator: " ") } + [""]
        if prefix.isEmpty {
            guard let last = history.last,
                  !query("SELECT 1 FROM grams WHERE ctx='' AND word=?", [last], row: { _ in true }).isEmpty else { return [] }
        }
        var ranked: [(String, Double)] = []
        var skipped: [String] = []
        var penalty: Double = 0
        for context in contexts {
            // Higher-order entries replace lower-order entries, even when their probability is lower.
            var bindings = [context]
            var predicates = ["g.ctx=?"]
            if !prefix.isEmpty {
                predicates.append("g.word>? AND g.word<?")
                bindings += [prefix, prefix+"{"]
            }
            for previous in skipped {
                predicates.append("NOT EXISTS (SELECT 1 FROM grams h WHERE h.ctx=? AND h.word=g.word)")
                bindings.append(previous)
            }
            let index = prefix.isEmpty ? "INDEXED BY best" : "INDEXED BY sqlite_autoindex_grams_1"
            let sql = "SELECT word,prob FROM grams AS g " + index + " WHERE " + predicates.joined(separator: " AND ") +
                " ORDER BY prob DESC,word LIMIT " + String(limit)
            let matches = query(sql, bindings) { (word($0), sqlite3_column_double($0, 1) + penalty) }
            // For an empty prefix, prefer actually observed continuations of
            // the longest history before filling empty slots by backing off.
            ranked += matches
            if prefix.isEmpty, ranked.count >= limit { return ranked.prefix(limit).map(\.0) }
            if !context.isEmpty {
                skipped.append(context)
                penalty += query("SELECT weight FROM backoff WHERE ctx=?", [context]) { sqlite3_column_double($0, 0) }.first ?? 0
            }
        }
        return ranked.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    func logFrequency(_ word: String) -> Double? {
        query("SELECT prob FROM grams WHERE ctx='' AND word=?", [word]) { sqlite3_column_double($0, 0) }.first
    }

    /// 以 letters 开头、比它长的最常见的纯字母词。
    func completion(of letters: String, atLeast: Double) -> String? {
        query("SELECT word,prob FROM grams WHERE ctx='' AND word>? AND word<? ORDER BY prob DESC,word LIMIT 4",
              [letters, letters + "{"]) { (word($0), sqlite3_column_double($0, 1)) }
            .first { $0.1 >= atLeast && $0.0.allSatisfy(\.isLetter) }?.0
    }

    func logProbability(of word: String, history: [String]) -> Double {
        var penalty = 0.0
        for i in history.indices {
            let context = history[i...].joined(separator: " ")
            if let value = query("SELECT prob FROM grams WHERE ctx=? AND word=?", [context, word],
                                 row: { sqlite3_column_double($0, 0) }).first { return value + penalty }
            penalty += query("SELECT weight FROM backoff WHERE ctx=?", [context]) { sqlite3_column_double($0, 0) }.first ?? 0
        }
        return penalty + (logFrequency(word) ?? -12)
    }

    func nearMatches(_ prefix: String) -> [String] {
        guard prefix.count <= 32 else { return [] }
        var signatures = Set([prefix])
        for i in prefix.indices {
            var shortened = prefix
            shortened.remove(at: i)
            signatures.insert(shortened)
        }
        let slots = Array(repeating: "?", count: signatures.count).joined(separator: ",")
        // Drive the join from the few matching delete signatures. Starting at
        // the frequency index would scan the entire vocabulary for each typo.
        return query("""
            SELECT DISTINCT e.word,g.prob FROM edits e CROSS JOIN grams g ON g.ctx='' AND g.word=e.word
            WHERE e.signature IN (\(slots)) ORDER BY g.prob DESC,e.word
            """, Array(signatures), row: word)
    }
}
