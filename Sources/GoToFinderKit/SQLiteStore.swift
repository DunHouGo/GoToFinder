import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum StoreError: Error, LocalizedError {
    case openFailed(String)
    case sqlFailed(String, Int32, String?)
    case prepareFailed(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let m): return "无法打开数据库：\(m)"
        case .sqlFailed(let sql, let code, let msg):
            return "SQL 失败（\(code)）：\(msg ?? "") — \(sql)"
        case .prepareFailed(let sql, let code):
            return "SQL 预编译失败（\(code)）：\(sql)"
        }
    }
}

public struct FinderDirectoryState: Equatable, Sendable {
    public let path: String
    public let updatedAt: Date
    public let source: String

    public init(path: String, updatedAt: Date, source: String) {
        self.path = path
        self.updatedAt = updatedAt
        self.source = source
    }
}

public struct RecentFolderRow: Codable, Equatable, Sendable {
    public let path: String
    public let visits: Int
    public let lastVisited: Date?
    public let isFavorite: Bool

    public init(path: String, visits: Int, lastVisited: Date?, isFavorite: Bool) {
        self.path = path
        self.visits = visits
        self.lastVisited = lastVisited
        self.isFavorite = isFavorite
    }
}

public struct AppMemoryRow: Codable, Equatable, Sendable {
    public let bundleID: String
    public let path: String
    public let lastUsed: Date
    public let useCount: Int
    public let autoJump: Bool
    public let pinned: Bool
}

/// 收藏行：`isMissing` 用于在设置页标记“目录已失效”，点击跳转时也据此降级。
public struct FavoriteRow: Codable, Equatable, Sendable {
    public let path: String
    public let isMissing: Bool

    public init(path: String, isMissing: Bool) {
        self.path = path
        self.isMissing = isMissing
    }
}

/// 设置页“导出 JSON”用的快照。只包含可重建的记忆，不带任何密钥或机器标识。
public struct MemoryExport: Codable, Equatable, Sendable {
    public struct Counts: Codable, Equatable, Sendable {
        public let folders: Int
        public let visits: Int
        public let favorites: Int
        public let appMemory: Int

        public init(folders: Int, visits: Int, favorites: Int, appMemory: Int) {
            self.folders = folders
            self.visits = visits
            self.favorites = favorites
            self.appMemory = appMemory
        }
    }

    public let exportedAt: Date
    public let favorites: [FavoriteRow]
    public let recent: [RecentFolderRow]
    public let appMemory: [AppMemoryRow]
    public let counts: Counts

    public init(exportedAt: Date, favorites: [FavoriteRow], recent: [RecentFolderRow],
                appMemory: [AppMemoryRow], counts: Counts) {
        self.exportedAt = exportedAt
        self.favorites = favorites
        self.recent = recent
        self.appMemory = appMemory
        self.counts = counts
    }
}

public final class SQLiteStore {
    private var db: OpaquePointer?
    private let fileURL: URL
    /// 预编译语句缓存：面板出现时不再每次 prepare/finalize。
    /// SQLiteStore 的所有读写都在主线程，无需额外加锁。
    private var statements: [String: OpaquePointer] = [:]

    public init(url: URL = SQLiteStore.defaultURL(),
                dedupeHistoricalRows: Bool = true) throws {
        self.fileURL = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(url.path, &db, flags, nil) != SQLITE_OK {
            let msg = String(cString: sqlite3_errmsg(db))
            sqlite3_close(db)
            throw StoreError.openFailed(msg)
        }
        try migrate()
        // 旧版在大小写敏感卷上留下过重复行；合并是幂等的，每次打开都检查一次。
        if dedupeHistoricalRows {
            try dedupeHistoricalFolders()
        }
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close(db)
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("GoToFinder", isDirectory: true)
            .appendingPathComponent("gotofinder.sqlite")
    }

    // MARK: - Schema

    private func migrate() throws {
        try exec("""
        PRAGMA journal_mode=WAL;
        PRAGMA foreign_keys=ON;
        CREATE TABLE IF NOT EXISTS folders (
          id            INTEGER PRIMARY KEY,
          path          TEXT NOT NULL,
          path_key      TEXT NOT NULL,
          volume_uuid   TEXT NOT NULL DEFAULT '',
          display_name  TEXT NOT NULL,
          bookmark      BLOB,
          created_at    INTEGER NOT NULL,
          updated_at    INTEGER NOT NULL,
          is_missing    INTEGER NOT NULL DEFAULT 0,
          UNIQUE(path_key, volume_uuid)
        );
        CREATE INDEX IF NOT EXISTS idx_folders_path_key ON folders(path_key, volume_uuid);
        CREATE TABLE IF NOT EXISTS visits (
          id             INTEGER PRIMARY KEY,
          folder_id      INTEGER NOT NULL REFERENCES folders(id) ON DELETE CASCADE,
          app_bundle_id  TEXT,
          app_name       TEXT,
          source         TEXT NOT NULL,
          visited_at     INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_visits_time ON visits(visited_at);
        CREATE INDEX IF NOT EXISTS idx_visits_app ON visits(app_bundle_id, visited_at);
        CREATE TABLE IF NOT EXISTS app_memory (
          app_bundle_id  TEXT PRIMARY KEY,
          folder_id      INTEGER NOT NULL REFERENCES folders(id) ON DELETE CASCADE,
          last_used_at   INTEGER NOT NULL,
          use_count      INTEGER NOT NULL DEFAULT 1,
          auto_jump      INTEGER NOT NULL DEFAULT 1,
          pinned         INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS favorites (
          folder_id      INTEGER PRIMARY KEY REFERENCES folders(id) ON DELETE CASCADE,
          sort_order     INTEGER NOT NULL,
          shortcut_index INTEGER,
          note           TEXT
        );
        CREATE TABLE IF NOT EXISTS finder_state (
          id         INTEGER PRIMARY KEY CHECK (id = 1),
          path       TEXT NOT NULL,
          path_key   TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          source     TEXT NOT NULL DEFAULT ''
        );
        """)
    }

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        defer { sqlite3_free(err) }
        if rc != SQLITE_OK {
            throw StoreError.sqlFailed(sql, rc, err.map { String(cString: $0) })
        }
    }

    /// 复用预编译语句：命中缓存时 reset + 清空绑定，调用方不再 finalize。
    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let cached = statements[sql] {
            sqlite3_reset(cached)
            sqlite3_clear_bindings(cached)
            return cached
        }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw StoreError.prepareFailed(sql, rc)
        }
        statements[sql] = stmt
        return stmt
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let bytes = sqlite3_column_text(stmt, index) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(stmt, index))),
                      as: UTF8.self)
    }

    // MARK: - 写入

    @discardableResult
    public func record(_ record: JumpRecord, now: Date = Date()) throws -> Int64 {
        let path = PathKey.standardized(record.path)
        let ts = Int64(now.timeIntervalSince1970)
        let folderID = try upsertFolder(path: path, timestamp: ts)

        let visit = try prepare("""
        INSERT INTO visits (folder_id, app_bundle_id, app_name, source, visited_at)
        VALUES (?, ?, ?, ?, ?);
        """)
        sqlite3_bind_int64(visit, 1, folderID)
        bindText(visit, 2, record.bundleID)
        bindText(visit, 3, record.appName)
        bindText(visit, 4, record.source.rawValue)
        sqlite3_bind_int64(visit, 5, ts)
        guard sqlite3_step(visit) == SQLITE_DONE else {
            throw StoreError.sqlFailed("insert visit", sqlite3_errcode(db), String(cString: sqlite3_errmsg(db)))
        }

        if let bundleID = record.bundleID {
            let memory = try prepare("""
            INSERT INTO app_memory (app_bundle_id, folder_id, last_used_at, use_count)
            VALUES (?, ?, ?, 1)
            ON CONFLICT(app_bundle_id) DO UPDATE SET
              folder_id = CASE WHEN app_memory.pinned = 1
                               THEN app_memory.folder_id ELSE excluded.folder_id END,
              last_used_at = excluded.last_used_at,
              use_count = app_memory.use_count + 1;
            """)
            bindText(memory, 1, bundleID)
            sqlite3_bind_int64(memory, 2, folderID)
            sqlite3_bind_int64(memory, 3, ts)
            _ = sqlite3_step(memory)
        }
        return folderID
    }

    /// 收藏是**追加**语义：只插 favorites 行，不重置 visits / app_memory / finder_state，
    /// 也不改已有目录行的 created_at / updated_at。同路径已存在时 `INSERT OR IGNORE`
    /// 保留原 sort_order，不重排其它收藏。删除收藏只删标记，目录历史仍在。
    public func setFavorite(path: String, favorite: Bool) throws {
        let normalized = PathKey.standardized(path)
        if favorite {
            // 目录已存在就复用；只有从未出现过的路径才新建行（此时时间戳就是它的真实首次出现）。
            let id: Int64
            if let existing = try folderID(forKey: PathKey.normalize(normalized)) {
                id = existing
            } else {
                id = try upsertFolder(path: normalized,
                                      timestamp: Int64(Date().timeIntervalSince1970))
            }
            let maxStmt = try prepare("SELECT COALESCE(MAX(sort_order), 0) + 1 FROM favorites;")
            var order: Int32 = 1
            if sqlite3_step(maxStmt) == SQLITE_ROW {
                order = sqlite3_column_int(maxStmt, 0)
            }
            let ins = try prepare("INSERT OR IGNORE INTO favorites (folder_id, sort_order) VALUES (?, ?);")
            sqlite3_bind_int64(ins, 1, id)
            sqlite3_bind_int(ins, 2, order)
            _ = sqlite3_step(ins)
        } else {
            guard let id = try folderID(forKey: PathKey.normalize(normalized)) else { return }
            let del = try prepare("DELETE FROM favorites WHERE folder_id = ?;")
            sqlite3_bind_int64(del, 1, id)
            _ = sqlite3_step(del)
        }
    }

    /// 诊断/测试用：读取目录行的创建/更新时间，验证“加收藏不改时间戳”。
    public func folderTimestamps(forPath path: String) throws -> (createdAt: Date, updatedAt: Date)? {
        let stmt = try prepare("""
        SELECT created_at, updated_at FROM folders WHERE path_key = ? ORDER BY id ASC LIMIT 1;
        """)
        bindText(stmt, 1, PathKey.normalize(path))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return (Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(stmt, 0))),
                Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(stmt, 1)))
        )
    }

    /// 记录 Finder 当前激活目录。与 visits/folders 完全分表，语义是“Finder 状态”而不是“用户跳转”。
    public func setFinderDirectory(path: String, source: String, at date: Date = Date()) throws {
        let normalized = PathKey.standardized(path)
        let key = PathKey.normalize(normalized)
        let ts = Int64(date.timeIntervalSince1970)
        let stmt = try prepare("""
        INSERT INTO finder_state (id, path, path_key, updated_at, source)
        VALUES (1, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          path = excluded.path,
          path_key = excluded.path_key,
          updated_at = excluded.updated_at,
          source = excluded.source;
        """)
        bindText(stmt, 1, normalized)
        bindText(stmt, 2, key)
        sqlite3_bind_int64(stmt, 3, ts)
        bindText(stmt, 4, source)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw StoreError.sqlFailed("upsert finder_state", sqlite3_errcode(db),
                                       String(cString: sqlite3_errmsg(db)))
        }
    }

    private func upsertFolder(path: String, timestamp: Int64) throws -> Int64 {
        let normalized = PathKey.standardized(path)
        let key = PathKey.normalize(normalized)
        let name = PathKey.displayName(for: normalized)
        let uuid = PathKey.volumeUUID(for: normalized)
        // 旧数据把 volume_uuid 留空；首次写入真实 UUID 时复用旧行，避免同路径重复建文件夹。
        if let legacy = try adoptLegacyFolder(pathKey: key, uuid: uuid,
                                               path: normalized, name: name, timestamp: timestamp) {
            return legacy
        }
        let upsert = try prepare("""
        INSERT INTO folders (path, path_key, volume_uuid, display_name, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(path_key, volume_uuid) DO UPDATE SET
          path = excluded.path,
          display_name = excluded.display_name,
          updated_at = excluded.updated_at
        RETURNING id;
        """)
        bindText(upsert, 1, normalized)
        bindText(upsert, 2, key)
        bindText(upsert, 3, uuid)
        bindText(upsert, 4, name)
        sqlite3_bind_int64(upsert, 5, timestamp)
        sqlite3_bind_int64(upsert, 6, timestamp)
        guard sqlite3_step(upsert) == SQLITE_ROW else {
            throw StoreError.sqlFailed("upsert folder", sqlite3_errcode(db),
                                       String(cString: sqlite3_errmsg(db)))
        }
        return sqlite3_column_int64(upsert, 0)
    }

    private func adoptLegacyFolder(pathKey: String, uuid: String, path: String,
                                   name: String, timestamp: Int64) throws -> Int64? {
        guard !uuid.isEmpty else { return nil }
        let find = try prepare("SELECT id FROM folders WHERE path_key = ? AND volume_uuid = '' LIMIT 1;")
        bindText(find, 1, pathKey)
        guard sqlite3_step(find) == SQLITE_ROW else { return nil }
        let id = sqlite3_column_int64(find, 0)
        let update = try prepare("""
        UPDATE folders SET path = ?, volume_uuid = ?, display_name = ?, updated_at = ? WHERE id = ?;
        """)
        bindText(update, 1, path)
        bindText(update, 2, uuid)
        bindText(update, 3, name)
        sqlite3_bind_int64(update, 4, timestamp)
        sqlite3_bind_int64(update, 5, id)
        _ = sqlite3_step(update)
        return id
    }

    /// 诊断/测试用：读取某个路径真实写入的卷 UUID。
    public func volumeUUID(forPath path: String) throws -> String? {
        let stmt = try prepare("SELECT volume_uuid FROM folders WHERE path_key = ? LIMIT 1;")
        bindText(stmt, 1, PathKey.normalize(path))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let uuid = columnText(stmt, 0)
        return uuid.isEmpty ? nil : uuid
    }

    public func removeMissing(now: Date = Date()) throws {
        let cutoff = Int64(now.addingTimeInterval(-7 * 86_400).timeIntervalSince1970)
        let stmt = try prepare("""
        DELETE FROM folders
        WHERE id NOT IN (SELECT folder_id FROM favorites)
          AND updated_at < ?
          AND path NOT IN (SELECT f.path FROM folders f JOIN app_memory m ON m.folder_id = f.id);
        """)
        sqlite3_bind_int64(stmt, 1, cutoff)
        _ = sqlite3_step(stmt)
    }

    public func clearAll() throws {
        try exec("DELETE FROM favorites; DELETE FROM app_memory; DELETE FROM visits; "
            + "DELETE FROM folders; DELETE FROM finder_state;")
    }

    /// 设置页展示用：三类记忆各自有多少、Finder 最后目录是什么。
    public struct MemorySummary: Equatable, Sendable {
        public let recentFolders: Int
        public let recentVisits: Int
        public let appMemory: Int
        public let favorites: Int
        public let finderPath: String?
        public let finderUpdatedAt: Date?

        public init(recentFolders: Int, recentVisits: Int, appMemory: Int, favorites: Int,
                    finderPath: String?, finderUpdatedAt: Date?) {
            self.recentFolders = recentFolders
            self.recentVisits = recentVisits
            self.appMemory = appMemory
            self.favorites = favorites
            self.finderPath = finderPath
            self.finderUpdatedAt = finderUpdatedAt
        }
    }

    public func memorySummary() throws -> MemorySummary {
        let counts = try memoryCounts()
        let recentStmt = try prepare("SELECT COUNT(DISTINCT folder_id) FROM visits;")
        let distinct = sqlite3_step(recentStmt) == SQLITE_ROW ? Int(sqlite3_column_int64(recentStmt, 0)) : 0
        let finder = try finderDirectory()
        return MemorySummary(recentFolders: distinct, recentVisits: counts.visits,
                             appMemory: counts.appMemory, favorites: counts.favorites,
                             finderPath: finder?.path, finderUpdatedAt: finder?.updatedAt)
    }

    public func exportSnapshot(now: Date = Date(), limit: Int = 200) throws -> MemoryExport {
        let counts = try memoryCounts()
        return MemoryExport(
            exportedAt: now,
            favorites: try favoriteRows(),
            recent: try recentFolders(limit: limit),
            appMemory: try appMemoryRows(limit: limit),
            counts: MemoryExport.Counts(folders: counts.folders, visits: counts.visits,
                                        favorites: counts.favorites, appMemory: counts.appMemory)
        )
    }

    /// 按保留周期清理历史访问；收藏与按 App 记忆不受影响。`keepingDays <= 0` 表示永久保留。
    public func pruneHistory(keepingDays: Int, now: Date = Date()) throws {
        guard keepingDays > 0 else { return }
        let cutoff = Int64(now.addingTimeInterval(-Double(keepingDays) * 86_400).timeIntervalSince1970)
        let stmt = try prepare("DELETE FROM visits WHERE visited_at < ?;")
        sqlite3_bind_int64(stmt, 1, cutoff)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw StoreError.sqlFailed("prune visits", sqlite3_errcode(db), String(cString: sqlite3_errmsg(db)))
        }
        try pruneOrphanFolders()
    }

    /// 从“最近”移除：删掉该目录的跳转记录与按 App 记忆；收藏保留。
    /// 这样右键移除后条目会立即从浮层消失，而不是换个分组继续出现。
    public func removeFromRecent(path: String) throws {
        guard let id = try folderID(forKey: PathKey.normalize(path)) else { return }
        let visits = try prepare("DELETE FROM visits WHERE folder_id = ?;")
        sqlite3_bind_int64(visits, 1, id)
        _ = sqlite3_step(visits)
        let memory = try prepare("DELETE FROM app_memory WHERE folder_id = ?;")
        sqlite3_bind_int64(memory, 1, id)
        _ = sqlite3_step(memory)
        let folder = try prepare("""
        DELETE FROM folders WHERE id = ?
          AND id NOT IN (SELECT folder_id FROM favorites);
        """)
        sqlite3_bind_int64(folder, 1, id)
        _ = sqlite3_step(folder)
    }

    /// 清空最近访问（不动收藏与按 App 记忆）。
    public func clearRecent() throws {
        try exec("DELETE FROM visits;")
        try pruneOrphanFolders()
    }

    /// 清空按 App 记忆（不动最近访问与收藏）。
    public func clearAppMemory() throws {
        try exec("DELETE FROM app_memory;")
        try pruneOrphanFolders()
    }

    /// 清掉 Finder 最后目录（下一次跳转不会主动跟随 Finder）。
    public func clearFinderState() throws {
        try exec("DELETE FROM finder_state;")
    }

    /// 清空收藏（不动最近访问与按 App 记忆）。
    public func clearFavorites() throws {
        try exec("DELETE FROM favorites;")
        try pruneOrphanFolders()
    }

    private func pruneOrphanFolders() throws {
        try exec("""
        DELETE FROM folders
        WHERE id NOT IN (SELECT folder_id FROM visits)
          AND id NOT IN (SELECT folder_id FROM app_memory)
          AND id NOT IN (SELECT folder_id FROM favorites);
        """)
    }

    // MARK: - 读取

    public func folderID(forKey key: String) throws -> Int64? {
        let stmt = try prepare("SELECT id FROM folders WHERE path_key = ? LIMIT 1;")
        bindText(stmt, 1, key)
        return sqlite3_step(stmt) == SQLITE_ROW ? sqlite3_column_int64(stmt, 0) : nil
    }

    public func suggestions(for bundleID: String?, now: Date = Date(), limit: Int = 12,
                            exclusions: ExclusionRules = ExclusionRules(),
                            trace: LatencyTrace? = nil) throws -> [FolderSuggestion] {
        trace?.mark("query")
        let stmt = try prepare("""
        SELECT f.id, f.path, f.display_name, f.is_missing,
               COUNT(v.id) AS visit_count,
               MAX(v.visited_at) AS last_visit,
               SUM(CASE WHEN v.app_bundle_id = ? THEN 1 ELSE 0 END) AS app_count,
               EXISTS(SELECT 1 FROM favorites fav WHERE fav.folder_id = f.id) AS is_fav
        FROM folders f
        LEFT JOIN visits v ON v.folder_id = f.id
        GROUP BY f.id;
        """)
        bindText(stmt, 1, bundleID)

        struct Raw {
            let id: Int64
            let path: String
            let name: String
            let missing: Bool
            let visits: Int
            let last: Date?
            let appVisits: Int
            let fav: Bool
        }
        var rows: [Raw] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            let path = columnText(stmt, 1)
            let name = columnText(stmt, 2)
            rows.append(Raw(
                id: id,
                path: path,
                name: name,
                missing: sqlite3_column_int(stmt, 3) != 0,
                visits: Int(sqlite3_column_int64(stmt, 4)),
                last: sqlite3_column_int64(stmt, 5) == 0 ? nil
                    : Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(stmt, 5))),
                appVisits: Int(sqlite3_column_int64(stmt, 6)),
                fav: sqlite3_column_int(stmt, 7) != 0
            ))
        }
        trace?.mark("db")
        // 卷根 / 挂载点 / 系统目录不是用户选过的目录，不进入候选。
        // 用户显式收藏的路径优先保留（收藏本身就是明确意图）。
        let mounts = PathKey.mountPoints()
        rows.removeAll { row in
            // 用户排除的目录整棵子树不参与建议，收藏也不例外。
            if exclusions.isExcluded(path: row.path, isDirectory: true) { return true }
            guard !row.fav else { return false }
            return PathKey.isExcluded(row.path) || PathKey.isVolumeRoot(row.path, mountPoints: mounts)
        }
        let maxCount = rows.map(\.visits).max() ?? 1
        let scored = rows.map { r in
            let score = Frecency.score(visitCount: r.visits, lastVisited: r.last, now: now,
                                       maxCount: maxCount, isFavorite: r.fav,
                                       isSameApp: r.appVisits > 0)
            return FolderSuggestion(id: r.id, path: r.path, displayName: r.name,
                                    score: score, visitCount: r.visits, lastVisited: r.last,
                                    isFavorite: r.fav, isAppMemory: r.appVisits > 0,
                                    isMissing: r.missing, appVisitCount: r.appVisits)
        }
        // 统一走 SuggestionRanking：frecency 同分时按该 App 访问次数、最近时间、路径排序，
        // 同时按规范化路径去重，保证同一目录在浮层里只出现一次。
        let ranked = SuggestionRanking.ordered(scored)

        // 只对真正会展示的前 limit 行做存在性检查（带 30s 缓存），
        // 不再为全部历史目录逐行 stat 磁盘。
        let top = Array(ranked.prefix(limit)).map { suggestion -> FolderSuggestion in
            guard !suggestion.isMissing else { return suggestion }
            let exists = DirectoryExistenceCache.isExistingDirectory(suggestion.path)
            return exists ? suggestion : suggestion.withMissing(true)
        }
        trace?.mark("build")
        return top
    }

    /// 按 App 记忆：最近一次通过跳转记录的目标。
    public func appMemory(for bundleID: String) throws -> (path: String, lastUsed: Date)? {
        let stmt = try prepare("""
        SELECT f.path, m.last_used_at
        FROM app_memory m JOIN folders f ON f.id = m.folder_id
        WHERE m.app_bundle_id = ? AND m.auto_jump = 1;
        """)
        bindText(stmt, 1, bundleID)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let path = columnText(stmt, 0)
        let ts = sqlite3_column_int64(stmt, 1)
        return (path, Date(timeIntervalSince1970: TimeInterval(ts)))
    }

    /// 该 App 是否允许自动跳转。没有记忆行时默认允许。
    public func appAutoJumpAllowed(bundleID: String) throws -> Bool {
        let stmt = try prepare("SELECT auto_jump FROM app_memory WHERE app_bundle_id = ?;")
        bindText(stmt, 1, bundleID)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return true }
        return sqlite3_column_int(stmt, 0) != 0
    }

    public func setAppAutoJump(bundleID: String, enabled: Bool) throws {
        let stmt = try prepare("UPDATE app_memory SET auto_jump = ? WHERE app_bundle_id = ?;")
        sqlite3_bind_int(stmt, 1, enabled ? 1 : 0)
        bindText(stmt, 2, bundleID)
        _ = sqlite3_step(stmt)
    }

    /// 把任意目录设为某个 App 的默认目录：复用/新建目录行，写入 app_memory 并 pinned。
    /// 已存在的行只改 folder_id 与 pinned，不重置其它 App 的记忆。
    public func setAppDefault(bundleID: String, path: String) throws {
        let normalized = PathKey.standardized(path)
        let id: Int64
        if let existing = try folderID(forKey: PathKey.normalize(normalized)) {
            id = existing
        } else {
            id = try upsertFolder(path: normalized,
                                  timestamp: Int64(Date().timeIntervalSince1970))
        }
        let stmt = try prepare("""
        INSERT INTO app_memory (app_bundle_id, folder_id, last_used_at, use_count, pinned)
        VALUES (?, ?, ?, 1, 1)
        ON CONFLICT(app_bundle_id) DO UPDATE SET
          folder_id = excluded.folder_id,
          last_used_at = excluded.last_used_at,
          use_count = app_memory.use_count + 1,
          pinned = 1;
        """)
        bindText(stmt, 1, bundleID)
        sqlite3_bind_int64(stmt, 2, id)
        sqlite3_bind_int64(stmt, 3, Int64(Date().timeIntervalSince1970))
        _ = sqlite3_step(stmt)
    }

    /// 固定某个 App 的默认目录（F1-2 的 pinned 语义），与“关闭自动跳”分开存储。
    public func setAppPinned(bundleID: String, pinned: Bool) throws {
        let stmt = try prepare("UPDATE app_memory SET pinned = ? WHERE app_bundle_id = ?;")
        sqlite3_bind_int(stmt, 1, pinned ? 1 : 0)
        bindText(stmt, 2, bundleID)
        _ = sqlite3_step(stmt)
    }

    public func finderDirectory() throws -> FinderDirectoryState? {
        let stmt = try prepare("SELECT path, updated_at, source FROM finder_state WHERE id = 1;")
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return FinderDirectoryState(
            path: columnText(stmt, 0),
            updatedAt: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(stmt, 1))),
            source: columnText(stmt, 2)
        )
    }

    public func recentFolders(limit: Int = 10) throws -> [RecentFolderRow] {
        let stmt = try prepare("""
        SELECT f.path, COUNT(v.id) AS visit_count, COALESCE(MAX(v.visited_at), 0),
               EXISTS(SELECT 1 FROM favorites fav WHERE fav.folder_id = f.id)
        FROM folders f
        JOIN visits v ON v.folder_id = f.id
        GROUP BY f.id
        ORDER BY COALESCE(MAX(v.visited_at), 0) DESC, visit_count DESC, f.path ASC
        LIMIT ?;
        """)
        sqlite3_bind_int(stmt, 1, Int32(limit))
        var rows: [RecentFolderRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let ts = sqlite3_column_int64(stmt, 2)
            rows.append(RecentFolderRow(
                path: columnText(stmt, 0),
                visits: Int(sqlite3_column_int64(stmt, 1)),
                lastVisited: ts == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(ts)),
                isFavorite: sqlite3_column_int(stmt, 3) != 0
            ))
        }
        return rows
    }

    public func favoritePaths() throws -> [String] {
        let stmt = try prepare("""
        SELECT f.path FROM favorites fav JOIN folders f ON f.id = fav.folder_id
        ORDER BY fav.sort_order ASC, f.path ASC;
        """)
        var rows: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(columnText(stmt, 0))
        }
        return rows
    }

    /// 收藏行 + 目录存在性。批量检查只在设置页打开时发生，不影响面板路径。
    public func favoriteRows() throws -> [FavoriteRow] {
        try favoritePaths().map { path in
            FavoriteRow(path: path, isMissing: !DirectoryExistenceCache.isExistingDirectory(path))
        }
    }

    /// 拖拽排序后整体重写 sort_order，保持收藏顺序跨启动持久化。
    public func reorderFavorites(paths: [String]) throws {
        for (index, path) in paths.enumerated() {
            let key = PathKey.normalize(path)
            guard let id = try folderID(forKey: key) else { continue }
            let stmt = try prepare("UPDATE favorites SET sort_order = ? WHERE folder_id = ?;")
            sqlite3_bind_int(stmt, 1, Int32(index + 1))
            sqlite3_bind_int64(stmt, 2, id)
            _ = sqlite3_step(stmt)
        }
    }

    public func appMemoryRows(limit: Int = 20) throws -> [AppMemoryRow] {
        let stmt = try prepare("""
        SELECT m.app_bundle_id, f.path, m.last_used_at, m.use_count, m.auto_jump, m.pinned
        FROM app_memory m JOIN folders f ON f.id = m.folder_id
        ORDER BY m.last_used_at DESC LIMIT ?;
        """)
        sqlite3_bind_int(stmt, 1, Int32(limit))
        var rows: [AppMemoryRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(AppMemoryRow(
                bundleID: columnText(stmt, 0),
                path: columnText(stmt, 1),
                lastUsed: Date(timeIntervalSince1970: TimeInterval(sqlite3_column_int64(stmt, 2))),
                useCount: Int(sqlite3_column_int64(stmt, 3)),
                autoJump: sqlite3_column_int(stmt, 4) != 0,
                pinned: sqlite3_column_int(stmt, 5) != 0
            ))
        }
        return rows
    }

    public func memoryCounts() throws -> (folders: Int, visits: Int, favorites: Int, appMemory: Int) {
        let stmt = try prepare("""
        SELECT (SELECT COUNT(*) FROM folders),
               (SELECT COUNT(*) FROM visits),
               (SELECT COUNT(*) FROM favorites),
               (SELECT COUNT(*) FROM app_memory);
        """)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return (0, 0, 0, 0) }
        return (Int(sqlite3_column_int64(stmt, 0)), Int(sqlite3_column_int64(stmt, 1)),
                Int(sqlite3_column_int64(stmt, 2)), Int(sqlite3_column_int64(stmt, 3)))
    }

    public func folderCount() throws -> Int {
        let stmt = try prepare("SELECT COUNT(*) FROM folders;")
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    // MARK: - path_key 历史数据合并

    public struct DedupResult: Equatable, Sendable {
        public let removedFolders: Int
        public let movedVisits: Int
        public let backupPath: String?

        public init(removedFolders: Int, movedVisits: Int, backupPath: String?) {
            self.removedFolders = removedFolders
            self.movedVisits = movedVisits
            self.backupPath = backupPath
        }
    }

    /// 合并“同一目录在大小写敏感卷上留下两行”的历史数据。
    /// 先 `VACUUM INTO` 备份，再在事务里把访问记录、收藏、App 记忆迁到保留行。
    /// 没有重复行时什么都不做；重复执行结果不变。
    @discardableResult
    public func dedupeHistoricalFolders(backup: Bool = true) throws -> DedupResult {
        let groups = HistoryDedup.plan(rows: try historyRows())
        guard !groups.isEmpty else {
            return DedupResult(removedFolders: 0, movedVisits: 0, backupPath: nil)
        }

        let backupPath = backup ? try backupDatabase() : nil
        var removed = 0
        var movedVisits = 0
        try exec("BEGIN IMMEDIATE;")
        do {
            for group in groups {
                for loser in group.losers {
                    movedVisits += try moveVisits(from: loser, to: group.keeper)
                    try mergeAppMemory(from: loser, to: group.keeper)
                    try mergeFavorite(from: loser, to: group.keeper)
                    try deleteFolder(loser)
                    removed += 1
                }
                try refreshCanonicalKey(for: group.keeper)
            }
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
        return DedupResult(removedFolders: removed, movedVisits: movedVisits, backupPath: backupPath)
    }

    private func historyRows() throws -> [HistoryDedup.Row] {
        let stmt = try prepare("""
        SELECT f.id, f.path, f.path_key, f.volume_uuid,
               (SELECT COUNT(*) FROM visits v WHERE v.folder_id = f.id), f.created_at
        FROM folders f;
        """)
        var rows: [HistoryDedup.Row] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(HistoryDedup.Row(
                id: sqlite3_column_int64(stmt, 0),
                path: columnText(stmt, 1),
                pathKey: columnText(stmt, 2),
                volumeUUID: columnText(stmt, 3),
                visits: Int(sqlite3_column_int64(stmt, 4)),
                createdAt: sqlite3_column_int64(stmt, 5)
            ))
        }
        return rows
    }

    private func backupDatabase() throws -> String {
        let target = fileURL.path + ".backup"
        try? FileManager.default.removeItem(atPath: target)
        let stmt = try prepare("VACUUM INTO ?;")
        bindText(stmt, 1, target)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw StoreError.sqlFailed("VACUUM INTO", sqlite3_errcode(db),
                                       String(cString: sqlite3_errmsg(db)))
        }
        return target
    }

    private func moveVisits(from loser: Int64, to keeper: Int64) throws -> Int {
        let stmt = try prepare("UPDATE visits SET folder_id = ? WHERE folder_id = ?;")
        sqlite3_bind_int64(stmt, 1, keeper)
        sqlite3_bind_int64(stmt, 2, loser)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw StoreError.sqlFailed("move visits", sqlite3_errcode(db),
                                       String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_changes(db))
    }

    /// 同一 App 只能有一条记忆：保留已有的那条，把旧行的使用次数与时间并进去。
    private func mergeAppMemory(from loser: Int64, to keeper: Int64) throws {
        try exec("""
        INSERT INTO app_memory (app_bundle_id, folder_id, last_used_at, use_count, auto_jump, pinned)
        SELECT app_bundle_id, \(keeper), last_used_at, use_count, auto_jump, pinned
        FROM app_memory WHERE folder_id = \(loser)
        ON CONFLICT(app_bundle_id) DO UPDATE SET
          folder_id = \(keeper),
          last_used_at = MAX(app_memory.last_used_at, excluded.last_used_at),
          use_count = app_memory.use_count + excluded.use_count,
          pinned = MAX(app_memory.pinned, excluded.pinned);
        DELETE FROM app_memory WHERE folder_id = \(loser);
        """)
    }

    private func mergeFavorite(from loser: Int64, to keeper: Int64) throws {
        try exec("""
        INSERT OR IGNORE INTO favorites (folder_id, sort_order, shortcut_index, note)
        SELECT \(keeper), sort_order, shortcut_index, note FROM favorites WHERE folder_id = \(loser);
        DELETE FROM favorites WHERE folder_id = \(loser);
        """)
    }

    private func deleteFolder(_ id: Int64) throws {
        try exec("DELETE FROM folders WHERE id = \(id);")
    }

    /// 保留行的键可能仍是旧的小写形式；改回按当前卷大小写策略算出的规范键，
    /// 保证后续按 `folderID(forKey:)` 能直接命中。冲突时保持原样，交给下一次启动再处理。
    private func refreshCanonicalKey(for keeper: Int64) throws {
        let stmt = try prepare("""
        UPDATE folders SET path_key = ?
        WHERE id = ?
          AND NOT EXISTS (SELECT 1 FROM folders x
                          WHERE x.path_key = ? AND x.volume_uuid = folders.volume_uuid AND x.id <> folders.id);
        """)
        let current = try prepare("SELECT path FROM folders WHERE id = ?;")
        sqlite3_bind_int64(current, 1, keeper)
        guard sqlite3_step(current) == SQLITE_ROW else { return }
        let path = columnText(current, 0)
        let key = PathKey.normalize(path)
        bindText(stmt, 1, key)
        sqlite3_bind_int64(stmt, 2, keeper)
        bindText(stmt, 3, key)
        _ = sqlite3_step(stmt)
    }

    /// 诊断/测试用：确认某个表是否存在（防止再次留下无人读写的死表）。
    public func hasTable(_ name: String) throws -> Bool {
        let stmt = try prepare("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=?;")
        bindText(stmt, 1, name)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return false }
        return sqlite3_column_int64(stmt, 0) > 0
    }
}
