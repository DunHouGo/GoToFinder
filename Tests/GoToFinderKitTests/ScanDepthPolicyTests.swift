import Foundation
import GoToFinderKit

/// 自动扫描深度：小目录深扫、大目录浅扫，旧的手工深度只作为上限。
enum ScanDepthPolicyTests {
    private static func tempDirectory(_ tag: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gtf-scan-depth-\(tag)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    static func register(_ suite: TestSuite) {
        suite.test("automatic scan depth steps down as the root grows") {
            try expectEqual(ScanDepthPolicy.automaticDepth(rootEntryCount: 0), 3,
                            "空目录没有深扫成本")
            try expectEqual(ScanDepthPolicy.automaticDepth(rootEntryCount: 40), 3,
                            "小目录（≤40）给最深档")
            try expectEqual(ScanDepthPolicy.automaticDepth(rootEntryCount: 41), 2,
                            "超过 40 降到 2 层")
            try expectEqual(ScanDepthPolicy.automaticDepth(rootEntryCount: 150), 2,
                            "中目录上限仍是 2 层")
            try expectEqual(ScanDepthPolicy.automaticDepth(rootEntryCount: 151), 1,
                            "大目录只扫一层")
        }

        suite.test("legacy manual depth only lowers the automatic depth") {
            try expectEqual(ScanDepthPolicy.effectiveDepth(automatic: 3, legacyCap: nil), 3,
                            "没有旧设置时完全自动")
            try expectEqual(ScanDepthPolicy.effectiveDepth(automatic: 3, legacyCap: 1), 1,
                            "旧值 1 必须保持原来的浅扫，避免行为突变")
            try expectEqual(ScanDepthPolicy.effectiveDepth(automatic: 3, legacyCap: 2), 2,
                            "旧值 2 限制在 2 层")
            try expectEqual(ScanDepthPolicy.effectiveDepth(automatic: 1, legacyCap: 3), 1,
                            "旧上限不会把自动档抬高")
            try expectEqual(ScanDepthPolicy.effectiveDepth(automatic: 9, legacyCap: nil), 3,
                            "自动档越界时收口到最大 3 层")
        }

        suite.test("legacy scan depth is read as a cap and tolerates dirty values") {
            let defaults = UserDefaults(suiteName: "ScanDepthPolicy-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectNil(settings.legacyScanDepthCap, "没有旧键时不限制自动档")

            defaults.set(9, forKey: "quickSearchScanDepth")
            try expectEqual(settings.legacyScanDepthCap, 3, "旧值超上限时钳到 3")
            defaults.set(0, forKey: "quickSearchScanDepth")
            try expectEqual(settings.legacyScanDepthCap, 1, "旧值低于下限时钳到 1")
            defaults.set("deep", forKey: "quickSearchScanDepth")
            try expectNil(settings.legacyScanDepthCap, "脏类型按未设置处理，不能报错")
        }

        suite.test("automatic scan goes deep in a small root and stays shallow in a large one") {
            let small = try tempDirectory("small")
            defer { try? FileManager.default.removeItem(at: small) }
            let level1 = small.appendingPathComponent("level1")
            let level2 = level1.appendingPathComponent("level2")
            let level3 = level2.appendingPathComponent("level3")
            try makeDirectory(level3)
            let exclusions = ExclusionRules(folderEntries: [], extensionEntries: [])

            let deep = DirectoryScan.scanAutomatic(root: small.path, exclusions: exclusions)
            try expectEqual(deep.depth, 3, "小目录应自动深扫到 3 层")
            try expect(deep.results.contains { $0.path == level3.path },
                       "3 层子目录必须出现在结果里")

            let large = try tempDirectory("large")
            defer { try? FileManager.default.removeItem(at: large) }
            for index in 0..<160 {
                try makeDirectory(large.appendingPathComponent("dir\(index)")
                    .appendingPathComponent("nested"))
            }
            let shallow = DirectoryScan.scanAutomatic(root: large.path, exclusions: exclusions)
            try expectEqual(shallow.depth, 1, "大目录应自动降到 1 层")
            try expect(shallow.results.allSatisfy { $0.path.hasPrefix(large.path + "/") },
                       "结果必须仍在根目录下")
            try expect(!shallow.results.contains { $0.path.hasSuffix("/nested") },
                       "降到 1 层后不能再枚举孙目录")
        }

        suite.test("automatic scan honors the legacy depth cap") {
            let root = try tempDirectory("capped")
            defer { try? FileManager.default.removeItem(at: root) }
            let level1 = root.appendingPathComponent("level1")
            let level2 = level1.appendingPathComponent("level2")
            try makeDirectory(level2)

            let outcome = DirectoryScan.scanAutomatic(root: root.path,
                                                      exclusions: ExclusionRules(folderEntries: [],
                                                                                 extensionEntries: []),
                                                      legacyDepthCap: 1)
            try expectEqual(outcome.depth, 1, "旧值 1 的用户不应被自动加深")
            try expect(!outcome.results.contains { $0.path == level2.path },
                       "被旧上限压到 1 层后不能出现 2 层目录")
        }
        suite.test("automatic scan respects its time budget") {
            let root = try tempDirectory("budget")
            defer { try? FileManager.default.removeItem(at: root) }
            for index in 0..<20 {
                try makeDirectory(root.appendingPathComponent("dir\(index)")
                    .appendingPathComponent("nested"))
            }
            let outcome = DirectoryScan.scanAutomatic(
                root: root.path,
                exclusions: ExclusionRules(folderEntries: [], extensionEntries: []),
                timeBudget: 0
            )
            try expect(outcome.truncated, "预算为 0 时必须立刻标记为截断")
            try expectEqual(outcome.results.count, 0, "预算耗尽后不能再收目录")
        }
    }
}
