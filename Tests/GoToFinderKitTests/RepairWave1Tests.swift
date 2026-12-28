import Foundation
import GoToFinderKit
/// 本轮审查修复的第一批红灯用例：性能闸门、剪贴板询问开关、侧边栏扫描预算、诊断产物清理。
/// 这些 API 在写用例时尚不存在，编译失败即红灯；实现后再回到绿灯。
enum BenchLatencyGateTests {
    static func register(_ suite: TestSuite) {
        suite.test("panel latency thresholds stay at the documented red line") {
            try expectEqual(BenchLatencyGate.p50MaxMs, 75, "p50 红线是 75ms")
            try expectEqual(BenchLatencyGate.p95MaxMs, 110, "p95 红线是 110ms")
        }
        suite.test("within budget passes and carries the numbers") {
            let verdict = BenchLatencyGate.evaluate(p50: 40, p95: 90)
            try expect(verdict.passed, "40/90ms 必须通过")
            try expect(verdict.message.contains("p50=40"), "message 要带 p50=40，got \(verdict.message)")
            try expect(verdict.message.contains("p95=90"), "message 要带 p95=90，got \(verdict.message)")
        }
        suite.test("breaching p50 fails with the offending number") {
            let verdict = BenchLatencyGate.evaluate(p50: 90, p95: 95)
            try expect(!verdict.passed, "p50=90ms 超红线必须判失败")
            try expect(verdict.message.contains("p50=90"), "失败信息要指出 p50=90，got \(verdict.message)")
        }
        suite.test("breaching p95 fails with the offending number") {
            let verdict = BenchLatencyGate.evaluate(p50: 50, p95: 130)
            try expect(!verdict.passed, "p95=130ms 超红线必须判失败")
            try expect(verdict.message.contains("p95=130"), "失败信息要指出 p95=130，got \(verdict.message)")
        }
    }
}
enum ClipboardPromptSettingTests {
    static func register(_ suite: TestSuite) {
        suite.test("clipboard path prompt defaults off and persists when enabled") {
            let defaults = UserDefaults(suiteName: "gtf-clipboard-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.clipboardPathPromptEnabled, false,
                            "读剪贴板并弹窗属于隐私敏感行为，必须默认关闭")
            settings.clipboardPathPromptEnabled = true
            try expectEqual(settings.clipboardPathPromptEnabled, true, "开关要能持久化")
        }
    }
}
enum SidebarScanBudgetTests {
    static func register(_ suite: TestSuite) {
        suite.test("whole-tree AXURL fallback has a bounded row budget") {
            try expectGreaterThanOrEqual(SidebarSelector.pathResolveRowBudget, 1,
                                         "预算必须存在且为正")
            try expectLessThanOrEqual(SidebarSelector.pathResolveRowBudget, 16,
                                      "整树兜底的行数预算不得失控（侧边栏行多时拖慢跳转）")
        }
    }
}
enum DiagnosticsArtifactPruneTests {
    static func register(_ suite: TestSuite) {
        suite.test("diagnostic artifacts are pruned per prefix keeping the newest") {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gtf-artifacts-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            for index in 0..<9 {
                let name = String(format: "s2-20260101-%03dt.txt", index)
                try "x".write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            try "x".write(to: directory.appendingPathComponent("verify-20260101-01.txt"),
                         atomically: true, encoding: .utf8)
            try "x".write(to: directory.appendingPathComponent("notes.txt"),
                         atomically: true, encoding: .utf8)
            Diagnostics.pruneDiagnosticArtifacts(in: directory, keepingPerPrefix: 3,
                                                 prefixes: ["s2-", "verify-"])
            let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            try expectEqual(names, ["notes.txt",
                                    "s2-20260101-006t.txt",
                                    "s2-20260101-007t.txt",
                                    "s2-20260101-008t.txt",
                                    "verify-20260101-01.txt"],
                            "每个前缀只保留最新的 3 份，别的文件一律不动")
        }
    }
}
