import Foundation
import GoToFinderKit

/// 侧边栏就绪等待、label→目录学习缓存、多候选逐行试探。
enum SidebarReadinessTests {
    static func register(_ suite: TestSuite) {
        suite.test("not ready waits until rows appear") {
            var clock = 0
            var polls = 0
            let outcome = await SidebarReadiness.waitForRows(
                read: {
                    polls += 1
                    // 第 1、2 次还没建好，第 3 次出现行。
                    if polls < 3 { return .notReady }
                    return .rows([PanelSidebarEntry(name: "demo", path: "/Users/demo")])
                },
                sleep: { ms in clock += ms },
                nowMs: { clock })
            try expectEqual(outcome.rowsAvailable, true, "行出现后必须判定就绪")
            try expectEqual(polls, 3, "第三次读到行")
            try expectEqual(outcome.attempts, 1, "只有一次读到行")
            try expectLessThanOrEqual(outcome.waitedMs, SidebarReadiness.maxWaitMs, "等待不超过 400ms")
        }

        suite.test("never ready falls back after the deadline") {
            var clock = 0
            let outcome = await SidebarReadiness.waitForRows(
                read: { .notReady },
                sleep: { ms in clock += ms },
                nowMs: { clock })
            try expectEqual(outcome.rowsAvailable, false)
            try expectGreaterThanOrEqual(outcome.waitedMs, SidebarReadiness.maxWaitMs,
                                         "超时后必须停止等待，交给表单回退")
            try expectEqual(outcome.attempts, 0, "没有行就绪，attempts 为 0")
        }

        suite.test("an existing empty outline stops waiting immediately") {
            var clock = 0
            var polls = 0
            let outcome = await SidebarReadiness.waitForRows(
                read: { polls += 1; return .noRows },
                sleep: { ms in clock += ms },
                nowMs: { clock })
            try expectEqual(outcome.rowsAvailable, false)
            try expectEqual(outcome.attempts, 1, "outline 存在但没有行：这不是未就绪，不该等满 400ms")
            try expectEqual(outcome.waitedMs, 0)
        }

        suite.test("learned label maps to a verified directory") {
            var cache = SidebarLabelCache()
            cache.learn(app: "com.apple.TextEdit", label: "demo",
                        path: "/Users/demo", nowMs: 1000)
            try expectEqual(cache.lookup(app: "com.apple.TextEdit", label: "DEMO",
                                         nowMs: 1000 + 60_000, pathExists: { _ in true }),
                            "/Users/demo", "label 大小写不敏感")
            try expectEqual(cache.lookup(app: "com.apple.TextEdit", label: "other",
                                         nowMs: 1000, pathExists: { _ in true }), nil,
                            "不同 label 不命中")
        }

        suite.test("learned cache expires after 30 minutes and validates existence") {
            var cache = SidebarLabelCache()
            cache.learn(app: "app", label: "demo", path: "/Users/demo", nowMs: 0)
            try expectEqual(cache.lookup(app: "app", label: "demo",
                                         nowMs: SidebarLabelCache.ttlMs, pathExists: { _ in true }),
                            "/Users/demo", "刚好到期仍可用")
            try expectEqual(cache.lookup(app: "app", label: "demo",
                                         nowMs: SidebarLabelCache.ttlMs + 1, pathExists: { _ in true }),
                            nil, "超过 30 分钟必须失效")
            try expectEqual(cache.lookup(app: "app", label: "demo",
                                         nowMs: 10, pathExists: { _ in false }), nil,
                            "目录不存在时不采用旧映射")
        }

        suite.test("cache is scoped per panel app") {
            var cache = SidebarLabelCache()
            cache.learn(app: "a", label: "demo", path: "/Users/demo", nowMs: 0)
            try expectEqual(cache.lookup(app: "b", label: "demo",
                                         nowMs: 10, pathExists: { _ in true }), nil,
                            "别的 App 的同名行不能复用")
        }

    }
}
