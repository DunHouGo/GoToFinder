import Foundation
import SQLite3
import GoToFinderKit

/// `path_key` 历史数据迁移：旧版在大小写敏感卷上也把键折叠成小写，
/// 同一条目录可能留下两行（一行旧键、一行新键）。这里先备份，再合并重复行。
enum HistoryDedupTests {
    private static func row(_ id: Int64, _ path: String, _ pathKey: String,
                            _ uuid: String = "", _ visits: Int, _ createdAt: Int64 = 1000) -> HistoryDedup.Row {
        HistoryDedup.Row(id: id, path: path, pathKey: pathKey, volumeUUID: uuid,
                         visits: visits, createdAt: createdAt)
    }

    private static func tempDatabase(_ tag: String) throws -> (url: URL, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-dedup-\(tag)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (directory.appendingPathComponent("test.sqlite"), directory)
    }

    /// 直接写 SQL：迁移要处理的是“旧版留下的行”，不能靠现在这套会做规范化写入的 API 造数据。
    private static func seed(_ url: URL, _ sql: String) throws {
        var db: OpaquePointer?
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            throw failure("seed: cannot open \(url.path)")
        }
        defer { sqlite3_close(db) }
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let message = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw failure("seed sql failed: \(message)")
        }
    }

    static func register(_ suite: TestSuite) {
        suite.test("stale lowercased key merges into the row with more visits") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/Data/Foo", "/data/foo", "V", 2),
                row(2, "/Data/Foo", "/Data/Foo", "V", 5),
            ], caseSensitivity: .caseInsensitive)
            try expectEqual(plan.count, 1, "应识别出一组重复")
            try expectEqual(plan.first?.keeper, 2, "保留 visits 最多的行")
            try expectEqual(plan.first?.losers, [1], "另一行并入")
        }

        suite.test("same path on different volumes stays separate") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/Volumes/Backup/Data", "/volumes/backup/data", "UUID-A", 4),
                row(2, "/Volumes/Backup/Data", "/volumes/backup/data", "UUID-B", 9),
            ], caseSensitivity: .caseInsensitive)
            try expect(plan.isEmpty, "不同卷上的同名路径不是同一条记录")
        }

        suite.test("legacy row without a volume uuid joins the real row") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/Data/Foo", "/data/foo", "", 1),
                row(2, "/Data/Foo", "/Data/Foo", "UUID-A", 3),
            ], caseSensitivity: .caseInsensitive)
            try expectEqual(plan.count, 1, "空卷 UUID 是旧数据的占位，应并入真实行")
            try expectEqual(plan.first?.keeper, 2, "保留 visits 最多的行")
        }

        suite.test("case-different directories on a case-sensitive volume stay separate") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/X/A", "/X/A", "V", 2),
                row(2, "/X/a", "/X/a", "V", 5),
            ], caseSensitivity: .caseSensitive)
            try expect(plan.isEmpty, "大小写敏感卷上这是两个不同目录")
        }

        suite.test("case-different paths collapse on a case-insensitive volume") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/X/A", "/x/a", "V", 2),
                row(2, "/X/a", "/x/a", "V", 5),
            ], caseSensitivity: .caseInsensitive)
            try expectEqual(plan.count, 1, "大小写不敏感卷上是同一目录")
            try expectEqual(plan.first?.keeper, 2, "保留 visits 最多的行")
        }

        suite.test("visit ties keep the row whose key is already canonical") {
            let plan = HistoryDedup.plan(rows: [
                row(1, "/X/A", "/X/A", "V", 5),
                row(2, "/X/A", "/x/a", "V", 5),
            ], caseSensitivity: .caseInsensitive)
            try expectEqual(plan.first?.keeper, 2, "键已是规范值的行优先")
        }

        suite.test("already-merged rows produce no work, so the migration can rerun") {
            let plan = HistoryDedup.plan(rows: [
                row(2, "/Data/Foo", "/Data/Foo", "V", 7),
            ], caseSensitivity: .caseInsensitive)
            try expect(plan.isEmpty, "没有重复时不得生成任何合并动作")
        }

        suite.test("opening a store merges historical duplicates and backs up first") {
            let (url, directory) = try tempDatabase("store")
            defer { try? FileManager.default.removeItem(at: directory) }
            // 先建表，再用原始 SQL 造两行同路径、不同 path_key 的旧数据。
            _ = try SQLiteStore(url: url)
            try seed(url, """
            INSERT INTO folders (id, path, path_key, volume_uuid, display_name, created_at, updated_at)
            VALUES (1, '/Users/Shared/gtf-merge', '/users/shared/gtf-merge', '', 'gtf-merge', 1000, 1000),
                   (2, '/Users/Shared/gtf-merge', '/Users/Shared/gtf-merge', '', 'gtf-merge', 2000, 3000);
            INSERT INTO visits (folder_id, source, visited_at)
            VALUES (1, 'dialogJump', 100), (1, 'dialogJump', 200), (2, 'dialogJump', 300);
            INSERT INTO favorites (folder_id, sort_order) VALUES (1, 1);
            INSERT INTO app_memory (app_bundle_id, folder_id, last_used_at, use_count)
            VALUES ('com.example.merge', 2, 300, 4);
            """)

            let store = try SQLiteStore(url: url)
            try expectEqual(try store.folderCount(), 1, "重复目录被合并成一行")
            try expectEqual(try store.memoryCounts().visits, 3, "访问记录汇总，不丢")
            try expectEqual(try store.favoritePaths(), ["/Users/Shared/gtf-merge"], "收藏跟着保留")
            try expectEqual(try store.appMemoryRows().first?.bundleID, "com.example.merge",
                            "按 App 记忆跟着保留")
            try expect(FileManager.default.fileExists(atPath: url.path + ".backup"),
                       "合并前应留下数据库备份")

            let again = try store.dedupeHistoricalFolders()
            try expectEqual(again.removedFolders, 0, "第二次执行没有可合并的行")
            try expectEqual(try store.folderCount(), 1, "重复执行不改变数据")
        }
    }
}
