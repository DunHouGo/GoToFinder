import Foundation

/// `--verify-policies`：不打开面板，直接用真实的目录存在性把四种优先级
/// （finderFirst / appMemoryFirst / finderOnly / appMemoryOnly）与新鲜度、
/// 同目录不跳逐条跑一遍，输出每条预期的 PASS/FAIL。
///
/// Finder 实际写入 → `finder_state` 的链路由 `--watch-finder` / `--dump-memory` 覆盖；
/// 这里验证的是“拿到输入后到底跳不跳、跳哪个来源”的决策层。
public enum PolicyVerifier {
    public static let usage = """
    用法：
      GoToFinder --verify-policies [--dir-a /绝对/目录] [--dir-b /绝对/目录] [--freshness 30]

    默认 dir-a=/tmp（当作 Finder 最近目录），dir-b=用户主目录（当作 App 记忆）。
    退出码：0 全部符合预期；4 有不符合预期的判定。
    """

    private struct Case {
        let name: String
        let priority: AutoJumpPriority
        let finderAgeMinutes: Double
        let panelDir: String?
        let includeAppMemory: Bool
        let expect: AutoJumpDecision
    }

    public static func run(dirA: String, dirB: String, freshnessMinutes: Double) -> Int32 {
        print("dirA(finder)=\(dirA) dirB(appMemory)=\(dirB) freshness=\(freshnessMinutes)min")
        let freshness = freshnessMinutes * 60
        let now = Date()

        let cases: [Case] = [
            Case(name: "finderFirst fresh finder", priority: .finderFirst,
                 finderAgeMinutes: 0, panelDir: nil, includeAppMemory: true,
                 expect: .jump(path: dirA, source: .finder, reason: "")),
            Case(name: "appMemoryFirst both available", priority: .appMemoryFirst,
                 finderAgeMinutes: 0, panelDir: nil, includeAppMemory: true,
                 expect: .jump(path: dirB, source: .appMemory, reason: "")),
            Case(name: "finderOnly", priority: .finderOnly,
                 finderAgeMinutes: 0, panelDir: nil, includeAppMemory: true,
                 expect: .jump(path: dirA, source: .finder, reason: "")),
            Case(name: "appMemoryOnly", priority: .appMemoryOnly,
                 finderAgeMinutes: 0, panelDir: nil, includeAppMemory: true,
                 expect: .jump(path: dirB, source: .appMemory, reason: "")),
            Case(name: "finderFirst stale finder falls back to app memory", priority: .finderFirst,
                 finderAgeMinutes: freshnessMinutes + 10, panelDir: nil, includeAppMemory: true,
                 expect: .jump(path: dirB, source: .appMemory, reason: "")),
            Case(name: "finderFirst stale finder without app memory", priority: .finderFirst,
                 finderAgeMinutes: freshnessMinutes + 10, panelDir: nil, includeAppMemory: false,
                 expect: .none(reason: "")),
            Case(name: "finderOnly stale finder", priority: .finderOnly,
                 finderAgeMinutes: freshnessMinutes + 10, panelDir: nil, includeAppMemory: true,
                 expect: .none(reason: "")),
            Case(name: "freshness boundary is inclusive", priority: .finderOnly,
                 finderAgeMinutes: freshnessMinutes, panelDir: nil, includeAppMemory: false,
                 expect: .jump(path: dirA, source: .finder, reason: "")),
            Case(name: "panel already at target", priority: .finderFirst,
                 finderAgeMinutes: 0, panelDir: dirA, includeAppMemory: true,
                 expect: .none(reason: "")),
        ]

        var failures = 0
        for (index, testCase) in cases.enumerated() {
            let captured = now.addingTimeInterval(-testCase.finderAgeMinutes * 60)
            let decision = AutoJumpPolicy.decide(AutoJumpInput(
                finderPath: dirA,
                finderCapturedAt: captured,
                appMemoryPath: testCase.includeAppMemory ? dirB : nil,
                panelCurrentPath: testCase.panelDir,
                now: now,
                freshness: freshness,
                priority: testCase.priority
            ))
            let ok = matches(decision, testCase.expect)
            print(String(format: "[%02d] %@ priority=%@ age=%.0fmin panelDir=%@ -> %@ %@",
                         index + 1, testCase.name, testCase.priority.rawValue,
                         testCase.finderAgeMinutes, testCase.panelDir ?? "-",
                         decision.summary, ok ? "PASS" : "FAIL"))
            if !ok {
                print("     expected: \(testCase.expect.summary)")
                failures += 1
            }
        }

        if failures == 0 {
            print("RESULT: PASS \(cases.count)/\(cases.count) 决策符合预期（四档优先级 + 新鲜度 + 同目录不跳）")
            return 0
        }
        print("RESULT: FAIL \(failures)/\(cases.count) 不符合预期")
        return 4
    }

    /// 只比较“跳/不跳、跳到哪、来源”，原因文案不参与比较。
    private static func matches(_ actual: AutoJumpDecision, _ expected: AutoJumpDecision) -> Bool {
        switch (actual, expected) {
        case (.none, .none): return true
        case (.jump(let aPath, let aSource, _), .jump(let ePath, let eSource, _)):
            return PathKey.normalize(aPath) == PathKey.normalize(ePath) && aSource == eSource
        default: return false
        }
    }
}
