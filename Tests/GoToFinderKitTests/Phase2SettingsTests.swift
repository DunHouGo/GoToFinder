import Foundation
import GoToFinderKit

enum MemoryExportTests {
    static func register(_ suite: TestSuite) {
        suite.test("export carries favorites, recent folders and app memory") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-export-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let favorite = "/Users/Shared/gtf-export-favorite"
            try store.setFavorite(path: favorite, favorite: true)
            let recent = directory.path
            _ = try store.record(JumpRecord(path: recent, bundleID: "com.example.export",
                                            appName: "ExportApp", source: .dialogJump))
            let snapshot = try store.exportSnapshot()
            try expectEqual(snapshot.favorites.map(\.path), [favorite], "favorites exported")
            try expectEqual(snapshot.recent.map(\.path), [recent], "recent exported")
            try expectEqual(snapshot.appMemory.first?.bundleID, "com.example.export", "app memory exported")
            let data = try JSONEncoder().encode(snapshot)
            try expectGreaterThanOrEqual(data.count, 20, "JSON must be non-trivial")
        }

        suite.test("export round-trips through JSON without losing fields") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-export-json-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            try store.setFavorite(path: "/Users/Shared/gtf-export-json", favorite: true)
            let snapshot = try store.exportSnapshot()
            let data = try JSONEncoder().encode(snapshot)
            let decoded = try JSONDecoder().decode(MemoryExport.self, from: data)
            try expectEqual(decoded.favorites.first?.path, "/Users/Shared/gtf-export-json", "favorite survives")
        }
    }
}

enum HistoryRetentionTests {
    static func register(_ suite: TestSuite) {
        suite.test("pruning removes old visits but keeps favorites") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-prune-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = try SQLiteStore(url: directory.appendingPathComponent("test.sqlite"))
            let now = Date()
            let old = now.addingTimeInterval(-90 * 86_400)
            let oldPath = "/Users/Shared/gtf-prune-old"
            let freshPath = "/Users/Shared/gtf-prune-new"
            _ = try store.record(JumpRecord(path: oldPath, bundleID: "com.example.old",
                                            appName: "OldApp", source: .dialogJump), now: old)
            _ = try store.record(JumpRecord(path: freshPath, bundleID: "com.example.new",
                                            appName: "NewApp", source: .dialogJump), now: now)
            try store.setFavorite(path: oldPath, favorite: true)
            try store.pruneHistory(keepingDays: 30, now: now)
            let recents = try store.recentFolders(limit: 20).map(\.path)
            try expectEqual(recents, [freshPath], "old non-favorite visit pruned")
            try expectEqual(try store.favoritePaths(), [oldPath], "favorites survive pruning")
        }
    }
}

enum DiagnosticsGateTests {
    static func register(_ suite: TestSuite) {
        suite.test("disabled diagnostics writes nothing, enabled writes one line") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-log-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("test.log")

            let off = Diagnostics(fileURL: url, isEnabled: { false })
            off.log("hidden-line")
            off.flush()
            try expect(!FileManager.default.fileExists(atPath: url.path), "disabled must not create a log file")

            let on = Diagnostics(fileURL: url, isEnabled: { true })
            on.log("visible-line")
            on.flush()
            let text = try String(contentsOf: url, encoding: .utf8)
            try expect(text.contains("visible-line"), "enabled must write the line")
            try expect(!text.contains("hidden-line"), "disabled lines must stay out")
        }
    }
}

enum SettingsDefaultsTests {
    static func register(_ suite: TestSuite) {
        suite.test("diagnostics logging defaults on and round-trips") {
            let defaults = UserDefaults(suiteName: "gtf-settings-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.diagnosticsEnabled, true, "logging on by default")
            settings.diagnosticsEnabled = false
            try expectEqual(settings.diagnosticsEnabled, false, "logging toggle persists")
        }

        // 菜单栏图标可能被 Hidden Bar/Bartender 折叠到屏幕外，Dock 是用户可选的可靠入口。
        suite.test("show in dock defaults off, persists, and maps to the right activation policy") {
            let defaults = UserDefaults(suiteName: "gtf-dock-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.showInDock, false, "default off")
            settings.showInDock = true
            try expectEqual(settings.showInDock, true, "toggle persists")
            try expectEqual(DockVisibilityPolicy.activation(for: settings.showInDock),
                            .regular, "dock on → regular")
            try expectEqual(DockVisibilityPolicy.activation(for: false),
                            .accessory, "dock off → accessory")
        }

        suite.test("history retention defaults to 30 days and clamps") {
            let defaults = UserDefaults(suiteName: "gtf-retention-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.historyRetentionDays, 30, "default retention")
            settings.historyRetentionDays = 7
            try expectEqual(settings.historyRetentionDays, 7, "retention persists")
            settings.historyRetentionDays = 0
            try expectEqual(settings.historyRetentionDays, 0, "0 means keep forever")
        }

        suite.test("overlay surface opacity defaults to 100 percent and clamps") {
            let defaults = UserDefaults(suiteName: "gtf-opacity-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.overlaySurfaceOpacityPercent, 100, "默认维持当前观感")
            settings.overlaySurfaceOpacityPercent = 80
            try expectEqual(settings.overlaySurfaceOpacityPercent, 80, "取值持久化")
            settings.overlaySurfaceOpacityPercent = 5
            try expectEqual(settings.overlaySurfaceOpacityPercent, 50, "低于滑块范围夹到 50")
            settings.overlaySurfaceOpacityPercent = 200
            try expectEqual(settings.overlaySurfaceOpacityPercent, 100, "高于上限夹到 100")
        }
    }
}
