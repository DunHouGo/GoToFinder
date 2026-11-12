import Foundation
import SQLite3
import GoToFinderKit

/// 持久化健壮性：写失败必须能被上层感知，读失败不能伪装成“空”，清空失败不能伪装成“已清空”。
enum PersistenceTests {
    private static func tempDatabase(_ tag: String) throws -> (url: URL, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-persist-\(tag)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory.appendingPathComponent("test.sqlite"), directory)
    }

    /// 用第二条连接直接写 SQL：这里要模拟的是“数据库拒绝写入/读取”的故障，现有 API 造不出来。
    private static func sql(_ url: URL, _ statement: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            throw failure("sql: cannot open \(url.path)")
        }
        defer { sqlite3_close(db) }
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, statement, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw failure("sql failed: \(message)")
        }
    }

    private static func expectThrow(_ body: () throws -> Void, _ label: String) throws {
        var threw = false
        do { try body() } catch { threw = true }
        try expect(threw, "\(label): expected an error, got success")
    }

    static func register(_ suite: TestSuite) {
        suite.test("a rejected app memory write is reported instead of looking saved") {
            let (url, directory) = try tempDatabase("record")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: url)
            try sql(url, "CREATE TRIGGER reject_memory BEFORE INSERT ON app_memory "
                + "BEGIN SELECT RAISE(ABORT, 'deny'); END;")
            try expectThrow({
                _ = try store.record(JumpRecord(path: "/Users/Shared/gtf-deny",
                                                bundleID: "com.example.deny", appName: "Deny",
                                                source: .dialogOpen))
            }, "record must surface the rejected app_memory write")
        }

        suite.test("a rejected favorite delete is reported instead of looking removed") {
            let (url, directory) = try tempDatabase("favorite")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: url)
            let path = directory.appendingPathComponent("Data").path
            try store.setFavorite(path: path, favorite: true)
            try sql(url, "CREATE TRIGGER reject_favorite_delete BEFORE DELETE ON favorites "
                + "BEGIN SELECT RAISE(ABORT, 'deny'); END;")
            try expectThrow({
                try store.setFavorite(path: path, favorite: false)
            }, "unfavorite must surface the rejected delete")
        }

        suite.test("a rejected recent delete is reported instead of looking removed") {
            let (url, directory) = try tempDatabase("recent")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: url)
            let path = directory.appendingPathComponent("Data").path
            try store.record(JumpRecord(path: path, bundleID: "com.example.recent",
                                        appName: "Recent", source: .dialogOpen))
            try sql(url, "CREATE TRIGGER reject_visit_delete BEFORE DELETE ON visits "
                + "BEGIN SELECT RAISE(ABORT, 'deny'); END;")
            try expectThrow({
                try store.removeFromRecent(path: path)
            }, "removeFromRecent must surface the rejected delete")
        }

        suite.test("folder lookup prefers the row on the same volume") {
            let (url, directory) = try tempDatabase("volume")
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try SQLiteStore(url: url)
            try sql(url, """
            INSERT INTO folders (id, path, path_key, volume_uuid, display_name, created_at, updated_at)
            VALUES (1, '/Users/Shared/gtf-cross', '/users/shared/gtf-cross', 'VOL-A', 'gtf-cross', 1000, 1000),
                   (2, '/Users/Shared/gtf-cross', '/users/shared/gtf-cross', 'VOL-B', 'gtf-cross', 1000, 1000);
            """)
            let store = try SQLiteStore(url: url)
            try expectEqual(try store.folderID(forKey: "/users/shared/gtf-cross", volume: "VOL-B"), 2,
                            "同路径跨卷必须命中本卷那一行")
            try expectEqual(try store.folderID(forKey: "/users/shared/gtf-cross", volume: "VOL-A"), 1,
                            "同路径跨卷必须命中本卷那一行")
            try expectEqual(try store.folderID(forKey: "/users/shared/gtf-cross", volume: ""), 1,
                            "没有卷信息时才退回第一行")
        }

        suite.test("same path on another volume cannot hijack this volume's history") {
            let (url, directory) = try tempDatabase("cross")
            defer { try? FileManager.default.removeItem(at: directory) }
            let data = directory.appendingPathComponent("Cross")
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            let path = data.path
            let key = PathKey.normalize(path)
            let real = PathKey.volumeUUID(for: path)
            try expect(!real.isEmpty, "test volume uuid must be readable")
            _ = try SQLiteStore(url: url)
            try sql(url, """
            INSERT INTO folders (id, path, path_key, volume_uuid, display_name, created_at, updated_at)
            VALUES (1, '\(path)', '\(key)', 'OTHER-VOLUME', 'Cross', 1000, 1000),
                   (2, '\(path)', '\(key)', '\(real)', 'Cross', 1000, 1000);
            INSERT INTO visits (folder_id, source, visited_at) VALUES (1, 'dialogJump', 100), (2, 'dialogJump', 200);
            INSERT INTO visits (folder_id, source, visited_at) VALUES (2, 'dialogJump', 300),
                                                                    (2, 'dialogJump', 400),
                                                                    (2, 'dialogJump', 500);
            """)
            let store = try SQLiteStore(url: url)
            try store.removeFromRecent(path: path)
            try expectEqual(try store.memoryCounts().visits, 1,
                            "只应清掉本卷那一行的 4 条访问，另一卷的 1 条不受影响")
        }

        suite.test("startup dedupe degrades to a recorded failure instead of blocking launch") {
            let (url, directory) = try tempDatabase("dedupe")
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try SQLiteStore(url: url)
            try sql(url, """
            INSERT INTO folders (id, path, path_key, volume_uuid, display_name, created_at, updated_at)
            VALUES (1, '/Users/Shared/gtf-merge', '/users/shared/gtf-merge', '', 'gtf-merge', 1000, 1000),
                   (2, '/Users/Shared/gtf-merge', '/Users/Shared/gtf-merge', '', 'gtf-merge', 2000, 3000);
            """)
            // 备份目标被占成一个不能删除的目录：removeItem 失败，VACUUM INTO 也无法写进去。
            let blocker = URL(fileURLWithPath: url.path + ".backup")
            try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
            try "blocked".write(to: blocker.appendingPathComponent("keep.txt"),
                                atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o500],
                                                  ofItemAtPath: blocker.path)
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o700],
                                                       ofItemAtPath: blocker.path)
            }

            let store = try SQLiteStore(url: url)
            let recorded = try expectNotNil(store.startupDedupeFailure,
                                            "dedupe failure must be observable")
            try expect(recorded.contains("VACUUM") || recorded.contains("sql"),
                       "failure must name the real operation, got \(recorded)")
            try expectEqual(try store.folderCount(), 2,
                            "备份失败时跳过迁移，数据保持原样")
            try expectEqual(try store.dedupeHistoricalFolders(backup: false).removedFolders, 1,
                            "同一进程内仍可显式重跑迁移")
        }

        suite.test("read failures are not disguised as empty results") {
            let (url, directory) = try tempDatabase("read")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: url)
            // 先跑一次，让语句进入缓存；随后把表改名，cached 语句 step 会失败。
            _ = try store.favoritePaths()
            _ = try store.folderCount()
            try sql(url, "ALTER TABLE folders RENAME TO folders_hidden;")
            try expectThrow({
                _ = try store.favoritePaths()
            }, "favoritePaths must not answer [] when the query fails")
            try expectThrow({
                _ = try store.folderCount()
            }, "folderCount must not answer 0 when the query fails")
        }

        suite.test("clearAll reports rows that survived the delete") {
            let (url, directory) = try tempDatabase("clear")
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: url)
            try store.record(JumpRecord(path: directory.appendingPathComponent("Data").path,
                                        bundleID: "com.example.clear", appName: "Clear",
                                        source: .dialogOpen))
            try store.setFinderDirectory(path: directory.path, source: "test")
            // DELETE 被静默忽略：数据还在，函数却返回成功就是伪装成“已清空”。
            try sql(url, """
            CREATE TRIGGER keep_finder BEFORE DELETE ON finder_state BEGIN SELECT RAISE(IGNORE); END;
            """)
            try expectThrow({
                try store.clearAll()
            }, "clearAll must report rows that survived")
        }
    }
}
