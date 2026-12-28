import AppKit
import GoToFinderKit

/// 可复现的端到端基准：连续打开 N 次真实的 Open 面板，采集
/// “面板出现 → 浮层可见”的耗时，输出每次样本与 p50/p95/max。
///
/// 必须在已签名的 `GoToFinder.app` 内运行（TCC 归因到 app bundle）：
/// `open -n dist/GoToFinder.app --args --bench-panels --iterations 10 --trigger-app com.apple.TextEdit`
@MainActor
enum PanelBenchmark {
    static func run(bundleID: String, iterations: Int) async -> Int32 {
        guard Permissions.accessibilityTrusted else {
            print("BLOCKED: ax=false，需在已授权的 GoToFinder.app 内运行（open -n dist/GoToFinder.app --args ...）")
            return 3
        }
        guard Permissions.postEventTrusted else {
            print("BLOCKED: postEvent=false，无法合成 ⌘O")
            return 3
        }
        guard let target = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            print("FAIL: \(bundleID) 没有运行")
            return 2
        }

        let store: SQLiteStore
        do {
            store = try SQLiteStore()
        } catch {
            print("FAIL: 打开数据库失败 \(error.localizedDescription)")
            return 2
        }

        LatencyMetrics.shared.reset()
        var sampleCount = 0
        LatencyMetrics.shared.onRecord = { total, summary in
            sampleCount += 1
            print("bench sample #\(sampleCount) total=\(LatencyFormat.ms(total)) \(summary)")
        }

        let coordinator = AppCoordinator(store: store)
        coordinator.start()
        // 先关掉任何遗留面板，再把启动阶段（预创建浮层 / 初始评估）的样本清掉，
        // 保证统计只包含“连续触发”的面板。
        // Esc 可能先被浮层消费（只关浮层不关面板），所以发两次；遗留面板不关掉会让第一轮 ⌘O 落空。
        try? await Task.sleep(nanoseconds: 600_000_000)
        postKey(53, flags: [])
        try? await Task.sleep(nanoseconds: 500_000_000)
        postKey(53, flags: [])
        try? await Task.sleep(nanoseconds: 900_000_000)
        LatencyMetrics.shared.reset()

        print("bench start app=\(bundleID) iterations=\(iterations) ax=true postEvent=true")
        var completed = 0
        var perceived: [Double?] = []

        for index in 1...max(1, iterations) {
            target.activate(options: [.activateAllWindows])
            try? await Task.sleep(nanoseconds: 450_000_000)

            let before = LatencyMetrics.shared.count
            let issuedAt = CFAbsoluteTimeGetCurrent()
            let screen = PanelScreenWatcher(pid: target.processIdentifier)
            postKey(31, flags: .maskCommand) // ⌘O

            if !(await waitForSample(after: before, timeout: 4.0)) {
                // 合成 ⌘O 偶发被系统吞掉：重试一次，而不是把它算成“面板没出现”。
                postKey(31, flags: .maskCommand)
                _ = await waitForSample(after: before, timeout: 4.0)
            }

            let onScreenAt = screen.stop()
            if LatencyMetrics.shared.count <= before {
                // 面板上屏了却没识别到是漏检；根本没上屏是 ⌘O 没生效，不算样本。
                print("bench iteration \(index)/\(iterations): TIMEOUT 未检测到面板（8s）"
                    + " panelOnScreen=\(onScreenAt != nil)")
                if onScreenAt != nil { perceived.append(nil) }
            } else {
                completed += 1
                let value = PerceivedLatency.milliseconds(onScreenAt: onScreenAt,
                                                          visibleAt: LatencyMetrics.shared.lastVisibleAt)
                perceived.append(value)
                print("bench iteration \(index)/\(iterations) panelOnScreen→overlay="
                    + (value.map { LatencyFormat.ms($0) } ?? "-"))
            }

            // 关掉面板，等浮层随面板关闭而隐藏，再进入下一轮。
            // Esc 可能先被浮层消费（只关浮层不关面板），所以发两次。
            postKey(53, flags: [])
            try? await Task.sleep(nanoseconds: 500_000_000)
            postKey(53, flags: [])
            try? await Task.sleep(nanoseconds: 900_000_000)

            let elapsed = (CFAbsoluteTimeGetCurrent() - issuedAt) * 1000
            print("bench iteration \(index)/\(iterations) wall=\(LatencyFormat.ms(elapsed))")
        }

        let report = LatencyMetrics.shared.report()
        print("bench \(report)")
        Diagnostics.shared.log("bench \(report) completed=\(completed)/\(iterations)")
        print("bench completed=\(completed)/\(iterations)")
        // 红线闸门（p50 ≤ 75ms、p95 ≤ 110ms）：面板上屏 → 浮层可见。
        // 上面的 bench latency 从 AX 通知起算，含目标 App 打开面板的时间，只作参考。
        let measured = perceived.compactMap { $0 }
        print("bench panelOnScreen→overlay samples=\(measured.count)/\(perceived.count) "
            + "p50=\(LatencyFormat.ms(LatencyMetrics.percentile(measured, 50))) "
            + "p95=\(LatencyFormat.ms(LatencyMetrics.percentile(measured, 95))) "
            + "max=\(LatencyFormat.ms(measured.max() ?? 0))")
        let verdict = PerceivedLatency.verdict(perceived)
        if verdict.passed {
            print("BENCH PASSED: \(verdict.message)")
        } else {
            print("BENCH FAILED: \(verdict.message)")
            Diagnostics.shared.error("bench failed: \(verdict.message)")
        }
        coordinator.stop()
        return BenchExit.code(completed: completed, passed: verdict.passed)
    }

    private static func waitForSample(after before: Int, timeout: TimeInterval) async -> Bool {
        var waited = 0.0
        while LatencyMetrics.shared.count <= before, waited < timeout {
            try? await Task.sleep(nanoseconds: 20_000_000)
            waited += 0.02
        }
        return LatencyMetrics.shared.count > before
    }

    private static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags) {
        let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(20_000)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }
}

/// 在后台盯着目标 App 新出现的面板级窗口，记录它上屏的时刻。
/// 只读窗口编号、归属与尺寸，不需要屏幕录制权限。
private final class PanelScreenWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private var appearedAt: CFAbsoluteTime?
    private var finished = false

    init(pid: pid_t) {
        let existing = Self.windows(of: pid)
        Thread.detachNewThread { [self] in
            var clock = PanelAppearanceClock()
            while !isDone {
                let sampledAt = CFAbsoluteTimeGetCurrent()
                let present = !Self.windows(of: pid).subtracting(existing).isEmpty
                if let onScreen = clock.observe(present: present, sampledAt: sampledAt) {
                    lock.lock(); appearedAt = onScreen; finished = true; lock.unlock()
                    return
                }
                usleep(4_000)
            }
        }
    }

    private var isDone: Bool {
        lock.lock(); defer { lock.unlock() }
        return finished
    }

    func stop() -> CFAbsoluteTime? {
        lock.lock(); defer { lock.unlock() }
        finished = true
        return appearedAt
    }

    private static func windows(of pid: pid_t) -> Set<Int> {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        return Set((list ?? []).compactMap { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  bounds["Width"] as? Double ?? 0 > 240, bounds["Height"] as? Double ?? 0 > 120
            else { return nil }
            return window[kCGWindowNumber as String] as? Int
        })
    }
}
