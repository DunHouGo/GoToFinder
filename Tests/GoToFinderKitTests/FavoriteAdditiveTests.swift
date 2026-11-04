import Foundation
import GoToFinderKit

/// 收藏必须是“追加”：加入/删除只动 favorites 表，不重置 visits / app_memory / finder_state，
/// 也不改已有目录行的时间戳。全部用真实 SQLite 断言。
enum FavoriteAdditiveTests {
    private static func makeStore() throws -> (SQLiteStore, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-additive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
        return (store, directory)
    }

    /// 只比较历史语义（路径/次数/时间）；收藏标记本身允许随收藏操作变化。
    private static func history(_ rows: [RecentFolderRow]) -> [String] {
        rows.map { "\($0.path)|\($0.visits)|\($0.lastVisited?.timeIntervalSince1970 ?? -1)" }
    }

    static func register(_ suite: TestSuite) {
        suite.test("adding favorites keeps visits, app memory and finder state intact") {
            let (store, directory) = try makeStore()
            defer { try? FileManager.default.removeItem(at: directory) }

            let appPath = "/Users/Shared/gtf-additive-app"
            let base = Date(timeIntervalSince1970: 1_700_000_000)
            for offset in 0..<3 {
                try store.record(JumpRecord(path: appPath, bundleID: "com.test.app",
                                            appName: "Test", source: .manual),
                                 now: base.addingTimeInterval(Double(offset)))
            }
            let finder = "/Users/Shared/gtf-additive-finder"
            try store.setFinderDirectory(path: finder, source: "finder",
                                          at: base.addingTimeInterval(10))

            let beforeCounts = try store.memoryCounts()
            let beforeRecent = try store.recentFolders(limit: 20)
            let beforeApps = try store.appMemoryRows(limit: 20)
            let beforeFinder = try expectNotNil(store.finderDirectory(), "finder state")
            let beforeTimestamps = try expectNotNil(store.folderTimestamps(forPath: appPath),
                                                    "folder timestamps")

            let favorites = ["/Users/Shared/gtf-additive-one",
                             "/Users/Shared/gtf-additive-two",
                             appPath]
            for path in favorites {
                try store.setFavorite(path: path, favorite: true)
            }

            let afterCounts = try store.memoryCounts()
            try expectEqual(afterCounts.visits, beforeCounts.visits, "visits 计数不变")
            try expectEqual(afterCounts.appMemory, beforeCounts.appMemory, "app_memory 行数不变")
            try expectEqual(history(try store.recentFolders(limit: 20)), history(beforeRecent),
                            "最近访问计数/时间不变")
            try expectEqual(try store.appMemoryRows(limit: 20), beforeApps, "app_memory 次数不变")
            let afterFinder = try expectNotNil(store.finderDirectory(), "finder state")
            try expectEqual(afterFinder.path, beforeFinder.path, "finder_state 路径不变")
            try expectEqual(afterFinder.updatedAt, beforeFinder.updatedAt, "finder_state 时间不变")
            let afterTimestamps = try expectNotNil(store.folderTimestamps(forPath: appPath),
                                                   "folder timestamps")
            try expectEqual(afterTimestamps.createdAt, beforeTimestamps.createdAt, "folders.created_at 不变")
            try expectEqual(afterTimestamps.updatedAt, beforeTimestamps.updatedAt, "folders.updated_at 不变")

            // 3 条收藏：1 个已有目录 + 2 个新目录，不会为已存在路径重复建行。
            try expectEqual(afterCounts.favorites, 3, "收藏数")
            try expectEqual(afterCounts.folders, beforeCounts.folders + 2, "只新增两条目录行")
        }

        suite.test("adding an existing favorite does not duplicate or reorder") {
            let (store, directory) = try makeStore()
            defer { try? FileManager.default.removeItem(at: directory) }

            let a = "/Users/Shared/gtf-additive-a"
            let b = "/Users/Shared/gtf-additive-b"
            try store.setFavorite(path: a, favorite: true)
            try store.setFavorite(path: b, favorite: true)
            try store.setFavorite(path: a, favorite: true)

            try expectEqual(try store.favoritePaths(), [a, b], "顺序不变、无重复")
            try expectEqual(try store.memoryCounts().favorites, 2, "收藏行数")
        }

        suite.test("removing a favorite keeps the folder history") {
            let (store, directory) = try makeStore()
            defer { try? FileManager.default.removeItem(at: directory) }

            let path = "/Users/Shared/gtf-additive-remove"
            let base = Date(timeIntervalSince1970: 1_700_000_000)
            for offset in 0..<2 {
                try store.record(JumpRecord(path: path, bundleID: "com.test.app",
                                            appName: "Test", source: .overlay),
                                 now: base.addingTimeInterval(Double(offset)))
            }
            try store.setFavorite(path: path, favorite: true)
            let before = try store.memoryCounts()
            let beforeRecent = try store.recentFolders(limit: 20)
            let beforeApps = try store.appMemoryRows(limit: 20)

            try store.setFavorite(path: path, favorite: false)

            try expectEqual(try store.favoritePaths(), [], "收藏已移除")
            try expectEqual(try store.memoryCounts().folders, before.folders, "目录行不被删除")
            try expectEqual(try store.memoryCounts().visits, before.visits, "visits 仍在")
            try expectEqual(history(try store.recentFolders(limit: 20)), history(beforeRecent),
                            "历史记录不变")
            try expectEqual(try store.appMemoryRows(limit: 20), beforeApps, "app_memory 不变")
        }
    }
}
