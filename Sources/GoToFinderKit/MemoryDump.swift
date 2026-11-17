import Foundation

/// `--dump-memory`：直接打印数据库里四条记忆链路的真实内容与写入条件。
/// 不依赖辅助功能权限。
public enum MemoryDump {
    public static func run(limit: Int = 10) -> Int32 {
        let url = SQLiteStore.defaultURL()
        let exists = FileManager.default.fileExists(atPath: url.path)
        print("db=\(url.path) exists=\(exists)")

        let store: SQLiteStore
        do {
            store = try SQLiteStore()
        } catch {
            print("FAIL: 无法打开数据库：\(error.localizedDescription)")
            return 4
        }

        do {
            let counts = try store.memoryCounts()
            print("COUNTS folders=\(counts.folders) visits=\(counts.visits) "
                + "favorites=\(counts.favorites) app_memory=\(counts.appMemory)")

            if let finder = try store.finderDirectory() {
                let age = Date().timeIntervalSince(finder.updatedAt)
                print(String(format: "FINDER_STATE path=%@ updatedAt=%@ age=%.1fmin source=%@",
                             finder.path, "\(finder.updatedAt)", age / 60, finder.source))
            } else {
                print("FINDER_STATE <empty>")
            }

            print("RECENTS top \(limit)")
            let recents = try store.recentFolders(limit: limit)
            if recents.isEmpty { print("  <empty>") }
            for row in recents {
                let last = row.lastVisited.map { "\($0)" } ?? "-"
                print("  path=\(row.path) visits=\(row.visits) last=\(last) favorite=\(row.isFavorite)")
            }

            print("FAVORITES")
            let favorites = try store.favoritePaths()
            if favorites.isEmpty { print("  <empty>") }
            for path in favorites { print("  \(path)") }

            print("APP_MEMORY")
            let memories = try store.appMemoryRows(limit: 20)
            if memories.isEmpty { print("  <empty>") }
            for row in memories {
                print("  app=\(row.bundleID) path=\(row.path) last=\(row.lastUsed) "
                    + "uses=\(row.useCount) autoJump=\(row.autoJump)")
            }
        } catch {
            print("FAIL: 读取数据库失败：\(error.localizedDescription)")
            return 4
        }

        let settings = AppSettings()
        print("SETTINGS autoJump=\(settings.autoJumpEnabled) "
            + "priority=\(settings.autoJumpPriority.rawValue) "
            + "freshness=\(settings.autoJumpFreshnessMinutes)m")

        print("""
        WRITE CONDITIONS
          recents/visits : 一次“成功跳转”后写入（浮层双击或自动跳转）；仅打开面板不会写。
                           Finder 里换目录并停留满 3 秒也会并入（source=finder_browse，连续去重）。
          favorites      : 只在浮层里点收藏时写入；收藏会 upsert 目录，不要求目录此前被访问过。
          app_memory     : 与 recents 同一次成功跳转写入，按面板所属 App 记录最后目录。
          finder_state   : Finder 前台窗口目录变化/Finder 激活时写入；记录“当前”目录，
                           与 visits 分表；设置里“清空记忆”时会一并删除。
        """)
        return 0
    }
}

/// `--dump-favorites`：只看收藏现状（顺序 = 浮层 FAVORITES 分组的顺序）。
public enum FavoritesDump {
    public static func run() -> Int32 {
        do {
            let store = try SQLiteStore()
            let favorites = try store.favoritePaths()
            let counts = try store.memoryCounts()
            print("db=\(SQLiteStore.defaultURL().path)")
            print("FAVORITES count=\(counts.favorites)")
            if favorites.isEmpty { print("  <empty>") }
            for (index, path) in favorites.enumerated() {
                print("  [\(index + 1)] \(path)")
            }
            return 0
        } catch {
            print("FAIL: 读取收藏失败：\(error.localizedDescription)")
            return 4
        }
    }
}
