import Foundation
import GoToFinderKit

enum StoreTests {
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    private static func makeStore() throws -> (store: SQLiteStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gotofinder-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
        return (store, directory)
    }

    static func register(_ suite: TestSuite) {
        suite.test("same path deduplicated") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-dedup/", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Users/Shared/GTF-dedup", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try expectEqual(try store.folderCount(), 1, "folder count")
            let suggestions = try store.suggestions(for: nil, now: now)
            try expectEqual(suggestions.count, 1, "suggestion count")
            try expectEqual(suggestions.first?.visitCount, 2, "visit count")
        }

        suite.test("volume roots are not suggested, folders inside a volume are") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Volumes/gtf-test-volume", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Volumes/gtf-test-volume/App", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            let suggestions = try store.suggestions(for: nil, now: now)
            try expectEqual(suggestions.map(\.path), ["/Volumes/gtf-test-volume/App"],
                            "only the folder inside the volume survives")
        }

        suite.test("excluded system paths are hidden unless explicitly favorited") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let home = NSHomeDirectory()
            try store.record(JumpRecord(path: "/tmp/gtf-hidden", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.record(JumpRecord(path: home + "/Library/gtf-hidden", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-visible", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            let suggestions = try store.suggestions(for: nil, now: now)
            try expectEqual(suggestions.map(\.path), ["/Users/Shared/gtf-visible"],
                            "system / temp dirs are hidden")
            try store.setFavorite(path: "/tmp/gtf-hidden", favorite: true)
            let withFavorite = try store.suggestions(for: nil, now: now)
            try expect(withFavorite.contains { $0.path == "/tmp/gtf-hidden" },
                       "explicit favorites are kept")
        }

        suite.test("recency ordering") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let old = now.addingTimeInterval(-30 * 86_400)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-old", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: old)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-new", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            let suggestions = try store.suggestions(for: nil, now: now)
            try expectEqual(suggestions.map(\.path), ["/Users/Shared/gtf-new", "/Users/Shared/gtf-old"])
        }

        suite.test("favorite outranks newer non favorite") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let weekAgo = now.addingTimeInterval(-7 * 86_400)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-fav", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: weekAgo)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-plain", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-fav", favorite: true)

            let suggestions = try store.suggestions(for: nil, now: now)
            try expectEqual(suggestions.first?.path, "/Users/Shared/gtf-fav", "pinned first")
            try expect(suggestions.first?.isFavorite == true, "isFavorite flag")

            try store.setFavorite(path: "/Users/Shared/gtf-fav", favorite: false)
            let afterUnpin = try store.suggestions(for: nil, now: now)
            try expectEqual(afterUnpin.first?.path, "/Users/Shared/gtf-plain", "plain first after unpin")
        }

        suite.test("app memory tracks latest jump") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let bundle = "com.example.testapp"
            try store.record(JumpRecord(path: "/Users/Shared/gtf-app-a", bundleID: bundle,
                                        appName: "TestApp", source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-app-b", bundleID: bundle,
                                        appName: "TestApp", source: .dialogJump),
                             now: now.addingTimeInterval(60))
            try expectEqual(try store.appMemory(for: bundle)?.path, "/Users/Shared/gtf-app-b", "latest memory")

            try store.setAppAutoJump(bundleID: bundle, enabled: false)
            try expectNil(try store.appMemory(for: bundle), "auto_jump disabled -> nil")
        }

        suite.test("same app suggestion flag") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let bundle = "com.example.testapp"
            try store.record(JumpRecord(path: "/Users/Shared/gtf-mine", bundleID: bundle,
                                        appName: "TestApp", source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-other", bundleID: "com.example.other",
                                        appName: "Other", source: .dialogJump), now: now)
            let mine = try store.suggestions(for: bundle, now: now)
            try expectEqual(mine.first(where: { $0.path == "/Users/Shared/gtf-mine" })?.isAppMemory, true, "mine")
            try expectEqual(mine.first(where: { $0.path == "/Users/Shared/gtf-other" })?.isAppMemory, false, "other")
        }

        suite.test("clear all removes everything") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-clear", bundleID: "com.example.testapp",
                                        appName: "TestApp", source: .dialogJump), now: now)
            try expectEqual(try store.folderCount(), 1, "before clear")
            try store.clearAll()
            try expectEqual(try store.folderCount(), 0, "after clear")
            try expectNil(try store.appMemory(for: "com.example.testapp"), "memory cleared")
        }

        suite.test("settings table is removed instead of left dead") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try expectEqual(try store.hasTable("settings"), false,
                            "settings live in UserDefaults; no dead table")
            try expectEqual(try store.hasTable("finder_state"), true, "real tables stay")
        }

        suite.test("favorite upserts a never-visited folder") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.setFavorite(path: "/Users/Shared/gtf-never-visited", favorite: true)
            try expectEqual(try store.favoritePaths(), ["/Users/Shared/gtf-never-visited"], "favorite path")
            try expectEqual(try store.folderCount(), 1, "folder created by favorite")
        }

        suite.test("finder state is stored separately from visits") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.setFinderDirectory(path: "/Users/Shared/gtf-finder-a", source: "AXDocument", at: now)
            let state = try expectNotNil(try store.finderDirectory(), "finder state")
            try expectEqual(state.path, "/Users/Shared/gtf-finder-a", "path")
            try expectEqual(state.source, "AXDocument", "source")
            let counts = try store.memoryCounts()
            try expectEqual(counts.folders, 0, "finder state must not create folders")
            try expectEqual(counts.visits, 0, "finder state must not create visits")

            try store.setFinderDirectory(path: "/Users/Shared/gtf-finder-b", source: "AXTitle",
                                         at: now.addingTimeInterval(60))
            try expectEqual(try store.finderDirectory()?.path, "/Users/Shared/gtf-finder-b", "replaced")

            try store.clearAll()
            try expectNil(try store.finderDirectory(), "finder state cleared")
        }

        suite.test("favorites are global and dedupe against app memory") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let bundleA = "com.example.alpha"
            let bundleB = "com.example.beta"
            try store.record(JumpRecord(path: "/Users/Shared/gtf-shared", bundleID: bundleA,
                                        appName: "Alpha", source: .dialogJump), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-shared", favorite: true)

            // 收藏是全局的：B 从未跳转过这个目录，也必须看到它。
            let forA = try store.suggestions(for: bundleA, now: now)
            let forB = try store.suggestions(for: bundleB, now: now)
            try expectEqual(forA.filter { $0.path == "/Users/Shared/gtf-shared" }.count, 1, "one row for A")
            try expectEqual(forB.filter { $0.path == "/Users/Shared/gtf-shared" }.count, 1, "one row for B")
            try expect(forA.first(where: { $0.path == "/Users/Shared/gtf-shared" })?.isFavorite == true, "A pinned")
            try expect(forB.first(where: { $0.path == "/Users/Shared/gtf-shared" })?.isFavorite == true, "B pinned")
            try expectEqual(SuggestionRanking.source(for: forB[0]), .favorite,
                            "favorite beats app/recent as the strongest source")
        }

        suite.test("remove from recent keeps favorite but drops app memory") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let bundle = "com.example.testapp"
            try store.record(JumpRecord(path: "/Users/Shared/gtf-remove", bundleID: bundle,
                                        appName: "TestApp", source: .dialogJump), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-remove", favorite: true)
            try store.removeFromRecent(path: "/Users/Shared/gtf-remove")
            try expectNil(try store.appMemory(for: bundle), "app memory dropped")
            let suggestions = try store.suggestions(for: bundle, now: now)
            try expectEqual(suggestions.count, 1, "favorite still visible")
            try expect(suggestions[0].isFavorite, "favorite kept")
            try expectEqual(suggestions[0].visitCount, 0, "recent visits cleared")

            try store.removeFromRecent(path: "/Users/Shared/gtf-remove")
            try expectEqual(try store.folderCount(), 1, "favorite-only folder survives")
        }

        suite.test("remove from recent without a favorite removes the row") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-remove-only", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.removeFromRecent(path: "/Users/Shared/gtf-remove-only")
            try expectEqual(try store.folderCount(), 0, "row removed")
            try expectEqual(try store.suggestions(for: nil, now: now).count, 0, "not suggested")
        }

        suite.test("memory summary separates recents, app memory, favorites and finder state") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-recent-1", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.record(JumpRecord(path: "/Users/Shared/gtf-recent-1", bundleID: "com.example.testapp",
                                        appName: "TestApp", source: .dialogJump),
                             now: now.addingTimeInterval(10))
            try store.record(JumpRecord(path: "/Users/Shared/gtf-recent-2", bundleID: nil,
                                        appName: nil, source: .dialogJump), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-recent-2", favorite: true)
            try store.setFinderDirectory(path: "/Users/Shared/gtf-finder", source: "AXDocument", at: now)

            let summary = try store.memorySummary()
            try expectEqual(summary.recentFolders, 2, "distinct recent folders")
            try expectEqual(summary.recentVisits, 3, "visit rows")
            try expectEqual(summary.appMemory, 1, "one app memory")
            try expectEqual(summary.favorites, 1, "one favorite")
            try expectEqual(summary.finderPath, "/Users/Shared/gtf-finder", "finder path")

            try store.clearRecent()
            let afterRecent = try store.memorySummary()
            try expectEqual(afterRecent.recentFolders, 0, "recents cleared")
            try expectEqual(afterRecent.appMemory, 1, "app memory untouched")
            try expectEqual(afterRecent.favorites, 1, "favorites untouched")

            try store.clearAppMemory()
            try expectEqual(try store.appMemoryRows().count, 0, "app memory cleared")
            try store.clearFinderState()
            try expectNil(try store.finderDirectory(), "finder state cleared")
        }

        suite.test("clearFavorites removes pins but keeps recents and app memory") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-fav-recent", bundleID: "com.example.app",
                                        appName: "App", source: .dialogJump), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-fav-recent", favorite: true)
            try expectEqual(try store.favoritePaths().count, 1, "one pin")

            try store.clearFavorites()
            try expectEqual(try store.favoritePaths().count, 0, "pins cleared")
            let summary = try store.memorySummary()
            try expectEqual(summary.recentFolders, 1, "recents kept")
            try expectEqual(summary.appMemory, 1, "app memory kept")

            let items = try store.suggestions(for: "com.example.app")
            let row = items.first { PathKey.normalize($0.path) == PathKey.normalize("/Users/Shared/gtf-fav-recent") }
            try expectEqual(row?.isFavorite, false, "row no longer marked favorite")
        }

        suite.test("favorites and finder state survive reopening the database") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gotofinder-persist-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("test.sqlite")

            do {
                let store = try SQLiteStore(url: url)
                try store.setFavorite(path: "/Users/Shared/gtf-persist-fav", favorite: true)
                try store.setFinderDirectory(path: "/Users/Shared/gtf-persist-finder",
                                             source: "AXDocument", at: now)
            }
            do {
                let store = try SQLiteStore(url: url)
                try expectEqual(try store.favoritePaths(), ["/Users/Shared/gtf-persist-fav"], "favorite persisted")
                try expectEqual(try store.finderDirectory()?.path, "/Users/Shared/gtf-persist-finder",
                                "finder state persisted")
            }
        }

        suite.test("recent folders and app memory rows are queryable") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            try store.record(JumpRecord(path: "/Users/Shared/gtf-old-row", bundleID: nil,
                                        appName: nil, source: .dialogJump),
                             now: now.addingTimeInterval(-3600))
            try store.record(JumpRecord(path: "/Users/Shared/gtf-new-row", bundleID: "com.example.testapp",
                                        appName: "TestApp", source: .dialogOpen), now: now)
            try store.setFavorite(path: "/Users/Shared/gtf-old-row", favorite: true)

            let recents = try store.recentFolders(limit: 2)
            try expectEqual(recents.first?.path, "/Users/Shared/gtf-new-row", "newest first")
            try expectEqual(recents.first(where: { $0.path == "/Users/Shared/gtf-old-row" })?.isFavorite, true, "favorite flag")

            let memories = try store.appMemoryRows()
            try expectEqual(memories.first?.bundleID, "com.example.testapp", "app memory row")
            try expectEqual(memories.first?.path, "/Users/Shared/gtf-new-row", "app memory path")
        }

        suite.test("setAppDefault marks suggestion as app memory and default without visits") {
            let (store, dir) = try makeStore()
            defer { try? FileManager.default.removeItem(at: dir) }
            let bundle = "com.example.defaultapp"
            let visited = dir.appendingPathComponent("visited", isDirectory: true)
            let chosen = dir.appendingPathComponent("chosen", isDirectory: true)
            try FileManager.default.createDirectory(at: visited, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)

            try store.record(JumpRecord(path: visited.path, bundleID: bundle,
                                        appName: "DefaultApp", source: .dialogJump), now: now)
            try store.setAppDefault(bundleID: bundle, path: chosen.path)

            let items = try store.suggestions(for: bundle, now: now)
            let chosenKey = PathKey.normalize(chosen.path)
            let visitedKey = PathKey.normalize(visited.path)
            let chosenRow = items.first { PathKey.normalize($0.path) == chosenKey }
            let visitedRow = items.first { PathKey.normalize($0.path) == visitedKey }

            try expectNotNil(chosenRow, "app default folder must appear in suggestions")
            try expectEqual(chosenRow?.isAppMemory, true, "default folder joins THIS APP section")
            try expectEqual(chosenRow?.isAppDefault, true, "default folder is flagged as app default")
            try expectEqual(visitedRow?.isAppDefault, false, "historically visited folder is not the default")

            // Clearing recent visits must still keep the app default visible in THIS APP.
            try store.clearRecent()
            let afterClear = try store.suggestions(for: bundle, now: now)
            let surviving = afterClear.first { PathKey.normalize($0.path) == chosenKey }
            try expectEqual(surviving?.isAppMemory, true, "app default stays in THIS APP after clearRecent")
            try expectEqual(surviving?.isAppDefault, true, "app default flag survives clearRecent")
        }
    }
}
