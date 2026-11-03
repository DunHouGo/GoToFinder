import Foundation
import GoToFinderKit

/// Phase 1 正确性修复：跳转代际、自动跳转生命周期、权限运行时降级。
enum JumpRequestGateTests {
    static func register(_ suite: TestSuite) {
        suite.test("rapid requests keep only the last generation current") {
            let gate = JumpRequestGate()
            let first = gate.begin()
            let second = gate.begin()
            let third = gate.begin()
            try expect(!gate.isLatest(first), "first must be stale")
            try expect(!gate.isLatest(second), "second must be stale")
            try expect(gate.isLatest(third), "third must be current")
        }

        suite.test("a superseded failure cannot reach the overlay") {
            let gate = JumpRequestGate()
            var shown: [String] = []
            let first = gate.begin()
            let second = gate.begin()
            let outcomes: [(UInt64, Result<Void, JumpFailure>)] = [
                (first, .failure(.jumpNotConfirmed(detail: "old request"))),
                (second, .success(())),
            ]
            for (token, result) in outcomes {
                guard gate.isLatest(token) else { continue }
                if case .failure = result { shown.append("failure") } else { shown.append("success") }
            }
            try expectEqual(shown, ["success"], "only the latest result may update the UI")
        }

        suite.test("invalidating all makes in-flight results stale") {
            let gate = JumpRequestGate()
            let token = gate.begin()
            gate.invalidateAll()
            try expect(!gate.isLatest(token), "panel close must void in-flight jumps")
        }
    }
}

enum AutoJumpGateTests {
    private static func panel(pid: pid_t = 77, x: CGFloat = 100,
                              identifier: String? = "open-panel",
                              title: String = "Open") -> PanelInfo {
        PanelInfo(pid: pid, bundleID: "com.example.testapp", appName: "TestApp",
                  kind: .open,
                  frame: CGRect(x: x, y: 100, width: 600, height: 400),
                  identifier: identifier, title: title)
    }

    static func register(_ suite: TestSuite) {
        suite.test("same panel and same directory jumps only once") {
            var gate = AutoJumpGate()
            let panel = panel()
            try expect(gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"), "first attempt")
            gate.markAttempt(panel: panel, panelDirectory: "/Users/a")
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"),
                       "same panel and directory must not jump again")
        }

        suite.test("reopening the same panel at the same location auto-jumps again") {
            var gate = AutoJumpGate()
            let panel = panel()
            try expect(gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"), "first attempt")
            gate.markAttempt(panel: panel, panelDirectory: "/Users/a")
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"), "still the same panel")
            gate.panelClosed(pid: panel.pid)
            try expect(gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"),
                       "reopened panel must be re-evaluated")
        }

        suite.test("changing the panel directory re-evaluates once") {
            var gate = AutoJumpGate()
            let panel = panel()
            gate.markAttempt(panel: panel, panelDirectory: "/Users/a")
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"), "same directory")
            try expect(gate.shouldAttempt(panel: panel, panelDirectory: "/Users/b"), "directory changed")
            gate.markAttempt(panel: panel, panelDirectory: "/Users/b")
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/b"),
                       "new directory must not loop")
        }

        suite.test("a fingerprint change re-evaluates") {
            var gate = AutoJumpGate()
            let first = panel(x: 100)
            gate.markAttempt(panel: first, panelDirectory: "/Users/a")
            let moved = panel(x: 240)
            try expect(gate.shouldAttempt(panel: moved, panelDirectory: "/Users/a"),
                       "a different fingerprint must be treated as a new panel")
        }

        suite.test("a different process is a new panel") {
            var gate = AutoJumpGate()
            gate.markAttempt(panel: panel(pid: 77), panelDirectory: "/Users/a")
            try expect(gate.shouldAttempt(panel: panel(pid: 88), panelDirectory: "/Users/a"),
                       "pid change must be re-evaluated")
        }

        suite.test("closing another process does not clear the current panel") {
            var gate = AutoJumpGate()
            let panel = panel(pid: 77)
            gate.markAttempt(panel: panel, panelDirectory: "/Users/a")
            gate.panelClosed(pid: 88)
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a"),
                       "unrelated close must not reset the gate")
        }

        suite.test("case and trailing slash compare as the same directory") {
            var gate = AutoJumpGate()
            let panel = panel()
            gate.markAttempt(panel: panel, panelDirectory: "/users/a")
            try expect(!gate.shouldAttempt(panel: panel, panelDirectory: "/Users/a/"),
                       "normalized paths must match")
        }
    }
}

enum PermissionWatchTests {
    private static func perms(_ ax: Bool, _ post: Bool) -> RuntimePermissions {
        RuntimePermissions(accessibility: ax, postEvent: post)
    }

    static func register(_ suite: TestSuite) {
        suite.test("initial incomplete permissions are already degraded") {
            let monitor = PermissionMonitor(read: { perms(false, true) },
                                            onChange: { _, _ in })
            try expectEqual(monitor.pollNow(), .revoked(perms(false, true)))
        }

        suite.test("revocation and restoration are detected without a restart") {
            var state = perms(true, true)
            var seen: [PermissionTransition] = []
            let monitor = PermissionMonitor(read: { state },
                                            onChange: { transition, _ in seen.append(transition) })
            try expectEqual(monitor.pollNow(), .baseline)
            state = perms(false, true)
            try expectEqual(monitor.pollNow(), .revoked(perms(false, true)))
            try expectEqual(monitor.pollNow(), .unchanged)
            state = perms(false, false)
            try expectEqual(monitor.pollNow(), .revoked(perms(false, false)))
            state = perms(true, true)
            try expectEqual(monitor.pollNow(), .restored(perms(true, true)))
            try expectEqual(seen, [.baseline, .revoked(perms(false, true)),
                                   .revoked(perms(false, false)),
                                   .restored(perms(true, true))],
                            "callbacks fire only on permission changes")
        }

        suite.test("degraded permissions carry a readable reason") {
            try expectNil(perms(true, true).unavailableMessage, "full permissions have no reason")
            try expectEqual(perms(false, true).unavailableMessage,
                            L10n.t(.errorAccessibility), "missing accessibility")
            try expectEqual(perms(true, false).unavailableMessage,
                            L10n.t(.errorPostEvent), "missing post event")
        }

        suite.test("one remaining permission still blocks jumps") {
            try expect(!perms(true, false).canJump, "postEvent missing")
            try expect(!perms(false, true).canJump, "accessibility missing")
            try expect(perms(true, true).canJump, "both granted")
        }
    }
}
