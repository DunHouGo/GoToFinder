import Foundation
import GoToFinderKit

enum ExclusionTests {
    static func register(_ suite: TestSuite) {
        suite.test("absolute prefix respects the path boundary") {
            let rules = ExclusionRules(folderEntries: ["/foo"], extensionEntries: [])
            try expect(rules.isExcluded(path: "/foo/bar", isDirectory: true), "/foo/bar 应排除")
            try expect(rules.isExcluded(path: "/foo", isDirectory: true), "/foo 本身应排除")
            try expect(!rules.isExcluded(path: "/foo-bar", isDirectory: true), "/foo 不能误伤 /foo-bar")
            try expect(!rules.isExcluded(path: "/foo2", isDirectory: true), "/foo 不能误伤 /foo2")
        }

        suite.test("bare folder name excludes any path component") {
            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [])
            try expect(rules.isExcluded(path: "/Users/x/proj/node_modules/pkg", isDirectory: true),
                       "任意层级 node_modules 都应排除")
            try expect(!rules.isExcluded(path: "/Users/x/proj/node_modules-old", isDirectory: true),
                       "node_modules-old 不能误伤")
        }

        suite.test("tilde entries expand to the home directory") {
            let home = NSHomeDirectory()
            let rules = ExclusionRules(folderEntries: ["~/Library"], extensionEntries: [])
            try expect(rules.isExcluded(path: "\(home)/Library/Caches", isDirectory: true),
                       "~/Library 应展开")
            try expect(!rules.isExcluded(path: "\(home)/LibraryX", isDirectory: true),
                       "~/Library 不能误伤 ~/LibraryX")
        }

        suite.test("extension exclusion is case-insensitive and files only") {
            let rules = ExclusionRules(folderEntries: [], extensionEntries: [".ZIP"])
            try expect(rules.isExcluded(path: "/tmp/archive.zip", isDirectory: false), "文件应排除")
            try expect(rules.isExcluded(path: "/tmp/ARCHIVE.ZIP", isDirectory: false), "大小写不敏感")
            try expect(!rules.isExcluded(path: "/tmp/archive.zip", isDirectory: true), "同名目录不能误伤")
            try expect(!rules.isExcluded(path: "/tmp/archive.zip.txt", isDirectory: false), "后缀必须完整匹配")
        }

        suite.test("multi-dot suffixes match from the dot boundary") {
            let rules = ExclusionRules(folderEntries: [], extensionEntries: [".tar.gz"])
            try expect(rules.isExcluded(path: "/tmp/a.tar.gz", isDirectory: false), "a.tar.gz 应排除")
            try expect(!rules.isExcluded(path: "/tmp/a.gz", isDirectory: false), "a.gz 不应排除")
            try expect(!rules.isExcluded(path: "/tmp/a.tar.gz.bak", isDirectory: false), "尾部不匹配")
        }

        suite.test("defaults are visible and non-empty") {
            try expectGreaterThanOrEqual(ExclusionRules.defaultFolderEntries.count, 3, "目录默认项")
            try expect(ExclusionRules.defaultFolderEntries.contains("node_modules"), "含 node_modules")
            try expect(ExclusionRules.defaultFolderEntries.contains(".git"), "含 .git")
            try expect(ExclusionRules.defaultFolderEntries.contains("~/Library"), "含 ~/Library")
            try expectGreaterThanOrEqual(ExclusionRules.defaultExtensionEntries.count, 3, "后缀默认项")
        }

        suite.test("store round-trips and resets to defaults") {
            let defaults = UserDefaults(suiteName: "ExclusionTests-\(UUID().uuidString)")!
            let store = ExclusionStore(defaults: defaults)
            store.folders = ["/private/tmp/x", "build"]
            store.extensions = [".BIN"]
            try expectEqual(store.rules.folderEntries, ["/private/tmp/x", "build"], "目录项持久化")
            try expectEqual(store.rules.extensionEntries, [".bin"], "后缀统一小写")
            store.resetToDefaults()
            try expectEqual(store.rules.folderEntries, ExclusionRules.defaultFolderEntries, "恢复默认目录")
            try expectEqual(store.rules.extensionEntries, ExclusionRules.defaultExtensionEntries, "恢复默认后缀")
        }

        suite.test("suggestions skip user-excluded folders") {
            let dbURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("exclusion-\(UUID().uuidString).sqlite")
            let store = try SQLiteStore(url: dbURL)
            let home = NSHomeDirectory()
            let root = home + "/gf-exclusion-\(UUID().uuidString)"
            try store.record(JumpRecord(path: root + "/node_modules/pkg", bundleID: "com.test", appName: "Test", source: .dialogJump))
            try store.record(JumpRecord(path: root + "/src", bundleID: "com.test", appName: "Test", source: .dialogJump))
            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [])
            let items = try store.suggestions(for: "com.test", exclusions: rules)
            try expectEqual(items.count, 1, "node_modules 子树不应进入建议")
            try expectEqual(items.first?.path, root + "/src", "保留未被排除的目录")
        }

        suite.test("normalizedFolderEntry honors supplied home directory") {
            try expectEqual(ExclusionRules.normalizedFolderEntry("~/Library", home: "/Users/alice"),
                            "/Users/alice/Library", "must expand ~ using injected home")
            try expectEqual(ExclusionRules.normalizedFolderEntry("~", home: "/Users/alice"),
                            "/Users/alice", "bare ~ expands to injected home")
        }

        suite.test("bare folder name matching is case-insensitive") {
            let rules = ExclusionRules(folderEntries: ["node_modules"], extensionEntries: [])
            try expect(rules.isExcluded(path: "/Users/x/proj/NODE_MODULES/pkg", isDirectory: true),
                       "bare folder match must be case-insensitive like extension match")
        }
    }
}
