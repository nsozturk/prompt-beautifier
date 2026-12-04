import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class HistoryStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "dev.lamma.prompt-beautifier.history-store")

    public init(databaseURL: URL? = nil) throws {
        let url: URL
        if let databaseURL {
            url = databaseURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("PromptBeautifier", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appendingPathComponent("history.sqlite")
        }

        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        if sqlite3_open(url.path, &handle) != SQLITE_OK {
            let message = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown SQLite open error"
            sqlite3_close(handle)
            throw NSError(domain: "HistoryStore", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        self.db = handle
        try configureSchema()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private func configureSchema() throws {
        try exec("""
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            CREATE TABLE IF NOT EXISTS records (
                id TEXT PRIMARY KEY,
                created_at REAL NOT NULL,
                original_text TEXT NOT NULL,
                beautified_text TEXT NOT NULL,
                raw_output_text TEXT,
                reasoning_text TEXT,
                model_id TEXT NOT NULL,
                platform TEXT NOT NULL DEFAULT 'Web Bridge',
                reasoning_level TEXT NOT NULL DEFAULT 'off',
                preset_name TEXT NOT NULL,
                source_app_name TEXT NOT NULL,
                latency_ms INTEGER NOT NULL,
                parsed_ok INTEGER NOT NULL DEFAULT 1,
                verdict TEXT NOT NULL DEFAULT 'unrated',
                raw_response_json TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_records_created_at ON records(created_at DESC);
        """)

        // Safe additive migrations for pre-existing local databases
        try? exec("ALTER TABLE records ADD COLUMN raw_output_text TEXT;")
        try? exec("ALTER TABLE records ADD COLUMN parsed_ok INTEGER NOT NULL DEFAULT 1;")
        try? exec("ALTER TABLE records ADD COLUMN verdict TEXT NOT NULL DEFAULT 'unrated';")
    }

    public func insert(_ record: BeautifyRecord) throws {
        try queue.sync {
            guard let db else { return }
            let sql = """
            INSERT OR REPLACE INTO records
            (id, created_at, original_text, beautified_text, raw_output_text, reasoning_text, model_id, platform, reasoning_level, preset_name, source_app_name, latency_ms, parsed_ok, verdict, raw_response_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw sqliteError(db)
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, record.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 2, record.createdAt.timeIntervalSince1970)
            sqlite3_bind_text(stmt, 3, record.originalText, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, record.beautifiedText, -1, SQLITE_TRANSIENT)
            if let rawOut = record.rawOutputText, !rawOut.isEmpty {
                sqlite3_bind_text(stmt, 5, rawOut, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 5)
            }
            if let reasoning = record.reasoningText, !reasoning.isEmpty {
                sqlite3_bind_text(stmt, 6, reasoning, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            sqlite3_bind_text(stmt, 7, record.modelId, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 8, record.platform, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 9, record.reasoningLevel, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 10, record.presetName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 11, record.sourceAppName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 12, Int32(record.latencyMs))
            sqlite3_bind_int(stmt, 13, record.parsedOk ? 1 : 0)
            sqlite3_bind_text(stmt, 14, record.verdict.rawValue, -1, SQLITE_TRANSIENT)
            if let raw = record.rawResponseJSON {
                sqlite3_bind_text(stmt, 15, raw, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 15)
            }

            if sqlite3_step(stmt) != SQLITE_DONE {
                throw sqliteError(db)
            }
        }
    }

    public func updateVerdict(id: UUID, verdict: RunVerdict) throws {
        try queue.sync {
            guard let db else { return }
            let sql = "UPDATE records SET verdict = ? WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw sqliteError(db)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, verdict.rawValue, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, id.uuidString, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) != SQLITE_DONE {
                throw sqliteError(db)
            }
        }
    }

    public func presetPassRates() throws -> [String: (passed: Int, rated: Int)] {
        try queue.sync {
            guard let db else { return [:] }
            let sql = """
            SELECT preset_name,
                   SUM(CASE WHEN verdict = 'pass' THEN 1 ELSE 0 END) AS passed,
                   SUM(CASE WHEN verdict != 'unrated' THEN 1 ELSE 0 END) AS rated
            FROM records
            GROUP BY preset_name;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw sqliteError(db)
            }
            defer { sqlite3_finalize(stmt) }

            var map: [String: (passed: Int, rated: Int)] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let nameC = sqlite3_column_text(stmt, 0) else { continue }
                let name = String(cString: nameC)
                let passed = Int(sqlite3_column_int(stmt, 1))
                let rated = Int(sqlite3_column_int(stmt, 2))
                if rated > 0 {
                    map[name] = (passed, rated)
                }
            }
            return map
        }
    }

    public func fetchRecent(limit: Int = 200, search: String = "") throws -> [BeautifyRecord] {
        try queue.sync {
            guard let db else { return [] }
            let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let sql: String
            if trimmed.isEmpty {
                sql = """
                SELECT id, created_at, original_text, beautified_text, raw_output_text, reasoning_text, model_id, platform, reasoning_level, preset_name, source_app_name, latency_ms, parsed_ok, verdict, raw_response_json
                FROM records
                ORDER BY created_at DESC
                LIMIT ?;
                """
            } else {
                sql = """
                SELECT id, created_at, original_text, beautified_text, raw_output_text, reasoning_text, model_id, platform, reasoning_level, preset_name, source_app_name, latency_ms, parsed_ok, verdict, raw_response_json
                FROM records
                WHERE original_text LIKE ? OR beautified_text LIKE ? OR model_id LIKE ? OR preset_name LIKE ? OR platform LIKE ?
                ORDER BY created_at DESC
                LIMIT ?;
                """
            }

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw sqliteError(db)
            }
            defer { sqlite3_finalize(stmt) }

            if trimmed.isEmpty {
                sqlite3_bind_int(stmt, 1, Int32(limit))
            } else {
                let pattern = "%\(trimmed)%"
                sqlite3_bind_text(stmt, 1, pattern, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, pattern, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 3, pattern, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 4, pattern, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 5, pattern, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int(stmt, 6, Int32(limit))
            }

            var results: [BeautifyRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let idC = sqlite3_column_text(stmt, 0),
                      let origC = sqlite3_column_text(stmt, 2),
                      let beautC = sqlite3_column_text(stmt, 3),
                      let modelC = sqlite3_column_text(stmt, 6),
                      let platC = sqlite3_column_text(stmt, 7),
                      let rLevelC = sqlite3_column_text(stmt, 8),
                      let presetC = sqlite3_column_text(stmt, 9),
                      let appC = sqlite3_column_text(stmt, 10) else {
                    continue
                }
                let id = UUID(uuidString: String(cString: idC)) ?? UUID()
                let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
                let rawOutC = sqlite3_column_text(stmt, 4)
                let reasonC = sqlite3_column_text(stmt, 5)
                let parsedOk = sqlite3_column_int(stmt, 12) != 0
                let verdictStr = sqlite3_column_text(stmt, 13).map { String(cString: $0) } ?? "unrated"
                let rawC = sqlite3_column_text(stmt, 14)

                results.append(
                    BeautifyRecord(
                        id: id,
                        createdAt: createdAt,
                        originalText: String(cString: origC),
                        beautifiedText: String(cString: beautC),
                        rawOutputText: rawOutC.map { String(cString: $0) },
                        reasoningText: reasonC.map { String(cString: $0) },
                        modelId: String(cString: modelC),
                        platform: String(cString: platC),
                        reasoningLevel: String(cString: rLevelC),
                        presetName: String(cString: presetC),
                        sourceAppName: String(cString: appC),
                        latencyMs: Int(sqlite3_column_int(stmt, 11)),
                        parsedOk: parsedOk,
                        verdict: RunVerdict(rawValue: verdictStr) ?? .unrated,
                        rawResponseJSON: rawC.map { String(cString: $0) }
                    )
                )
            }
            return results
        }
    }

    public func delete(id: UUID) throws {
        try queue.sync {
            guard let db else { return }
            let sql = "DELETE FROM records WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw sqliteError(db)
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) != SQLITE_DONE {
                throw sqliteError(db)
            }
        }
    }

    public func clearAll() throws {
        try queue.sync {
            try exec("DELETE FROM records;")
        }
    }

    private func exec(_ sql: String) throws {
        guard let db else { return }
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite error"
            sqlite3_free(errMsg)
            throw NSError(domain: "HistoryStore", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
        }
    }

    private func sqliteError(_ db: OpaquePointer) -> NSError {
        let msg = String(cString: sqlite3_errmsg(db))
        return NSError(domain: "HistoryStore", code: 3, userInfo: [NSLocalizedDescriptionKey: msg])
    }
}
