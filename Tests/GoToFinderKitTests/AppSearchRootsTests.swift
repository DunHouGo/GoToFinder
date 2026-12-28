import Foundation
import GoToFinderKit
/// App 启动目录（快速搜索 App 模式的扫描来源）：
/// 系统 roots 内置不可删，用户 roots 可增删、去重、按卷别名归一，目录失效要可见。
enum AppSearchRootsStoreTests {
    static func register(_ suite: TestSuite) {
        suite.test("standardize expands tilde and bare volume names") {
            try expectEqual(AppSearchRootsStore.standardize("~", home: "/Users/t"), "/Users/t",
                            "~ 即家目录")
            try expectEqual(AppSearchRootsStore.standardize("~/Apps", home: "/Users/t"), "/Users/t/Apps",
                            "~/Apps 展开为家目录下路径")
            try expectEqual(AppSearchRootsStore.standardize("MacApps/Apps"), "/Volumes/MacApps/Apps",
                            "裸卷名按 /Volumes/<卷> 理解")
            try expectEqual(AppSearchRootsStore.standardize("/Applications/"), "/Applications",
                            "去掉尾斜杠")
            try expectNil(AppSearchRootsStore.standardize("  "), "空白输入必须被拒绝")
        }
        suite.test("user roots default empty; system roots stay built-in") {
            let defaults = UserDefaults(suiteName: "gtf-approots-\(UUID().uuidString)")!
            let store = AppSearchRootsStore(defaults: defaults)
            try expectEqual(store.userRoots, [], "默认没有用户目录，扫描只用系统位置")
            let systemPaths = QuickApplicationCatalog.systemRoots().map(\.path)
            try expect(systemPaths.contains("/Applications"), "系统 roots 必须包含 /Applications")
            try expect(systemPaths.contains("/System/Applications"), "系统 roots 必须包含系统应用目录")
        }
        suite.test("add normalizes, folds volume aliases, and dedups") {
            let defaults = UserDefaults(suiteName: "gtf-approots-add-\(UUID().uuidString)")!
            let store = AppSearchRootsStore(defaults: defaults)
            store.add("/Volumes/MacApps/Apps/")
            store.add("MacApps/Apps")
            store.add("/Volumes/Other/Tools")
            try expectEqual(store.userRoots, ["/Volumes/MacApps/Apps", "/Volumes/Other/Tools"],
                            "同一路径只保留一条（卷别名/尾斜杠归一后去重）")
        }
        suite.test("remove and reset only touch user roots") {
            let defaults = UserDefaults(suiteName: "gtf-approots-rm-\(UUID().uuidString)")!
            let store = AppSearchRootsStore(defaults: defaults)
            store.add("/Volumes/A/Apps")
            store.add("/Volumes/B/Apps")
            store.remove("Volumes/A/Apps")
            try expectEqual(store.userRoots, ["/Volumes/B/Apps"], "按归一化路径删除指定目录")
            store.resetUserRoots()
            try expectEqual(store.userRoots, [], "恢复默认只清用户目录，不动系统 roots")
        }
        suite.test("entries expose missing state for the settings list") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-approots-live-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let defaults = UserDefaults(suiteName: "gtf-approots-entries-\(UUID().uuidString)")!
            let store = AppSearchRootsStore(defaults: defaults)
            store.add(directory.path)
            store.add("/Volumes/Definitely/Missing")
            let entries = store.entries(pathExists: { path in path == directory.path })
            let userEntries = entries.filter(\.isUserRoot)
            try expectEqual(userEntries.map(\.path),
                            [directory.path, "/Volumes/Definitely/Missing"],
                            "用户目录按添加顺序列出")
            try expectEqual(userEntries.map(\.isMissing), [false, true],
                            "存在的目录不标失效，拔掉的外置盘目录必须标失效")
            try expect(entries.contains { !$0.isUserRoot }, "列表要同时呈现内置系统目录")
        }
    }
}
/// Catalog 的 roots 合并与缓存失效：加目录立即生效，同名系统目录不重复扫描。
enum QuickApplicationCatalogRootsTests {
    static func register(_ suite: TestSuite) {
        suite.test("merged scan roots fold duplicates across system and user roots") {
            let roots = QuickApplicationCatalog.roots(userRoots: [
                "/Applications", "MacApps/Apps", "/Volumes/Other/Tools",
            ])
            let paths = roots.map(\.path)
            try expectEqual(paths.filter { $0 == "/Applications" }.count, 1,
                            "用户重复添加系统目录时不得产生第二条扫描路径")
            try expect(paths.contains("/Volumes/MacApps/Apps"), "卷别名要归一成挂载路径")
            try expect(paths.contains("/Volumes/Other/Tools"), "外置盘目录必须进入扫描 roots")
            try expect(paths.contains("/System/Applications"), "系统目录保持内置")
        }
        suite.test("catalog cache picks up new user roots and invalidates on demand") {
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-approots-catalog-\(UUID().uuidString)", isDirectory: true)
            let firstRoot = base.appendingPathComponent("One", isDirectory: true)
            let secondRoot = base.appendingPathComponent("Two", isDirectory: true)
            for root in [firstRoot, secondRoot] {
                try FileManager.default.createDirectory(
                    at: root.appendingPathComponent("Tool.app"), withIntermediateDirectories: true)
            }
            defer { try? FileManager.default.removeItem(at: base) }

            let defaults = UserDefaults(suiteName: "gtf-approots-catalog-\(UUID().uuidString)")!
            let store = AppSearchRootsStore(defaults: defaults)
            store.add(firstRoot.path)
            QuickApplicationCatalog.invalidate()
            let first = QuickApplicationCatalog.scan(limit: 1000, defaults: defaults)
            try expect(first.map(\.path).contains(firstRoot.appendingPathComponent("Tool.app").path),
                       "用户目录里的 .app 必须进入 App 模式结果")
            let cached = QuickApplicationCatalog.scan(limit: 1000, defaults: defaults)
            try expectEqual(cached.map(\.path), first.map(\.path),
                            "roots 未变化时命中缓存，两次结果一致")

            store.add(secondRoot.path)
            let rescanned = QuickApplicationCatalog.scan(limit: 1000, defaults: defaults)
            try expect(rescanned.map(\.path).contains(secondRoot.appendingPathComponent("Tool.app").path),
                       "新增用户目录后必须重扫并出现其中的 .app")
            QuickApplicationCatalog.invalidate()
            try expectEqual(QuickApplicationCatalog.scan(limit: 1000, defaults: defaults).map(\.path),
                            rescanned.map(\.path),
                            "显式 invalidate 后重扫结果保持一致")
        }
    }
}
