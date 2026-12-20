import Foundation
import GoToFinderKit

enum AutoJumpPolicyTests {
    private static let now = Date(timeIntervalSince1970: 1_000)
    private static let freshness: TimeInterval = 30 * 60
    private static let finderPath = "/Users/tester/Documents"
    private static let appPath = "/Users/tester/Projects"
    private static let existing: Set<String> = [finderPath, appPath]

    private static func isDirectory(_ path: String) -> Bool {
        existing.contains(PathKey.standardized(path))
    }

    private static func input(finderAge: TimeInterval? = 5 * 60,
                              finderPath: String? = finderPath,
                              appPath: String? = appPath,
                              panelPath: String? = nil,
                              priority: AutoJumpPriority = .finderFirst,
                              freshness: TimeInterval = freshness,
                              secureInput: Bool = false) -> AutoJumpInput {
        AutoJumpInput(
            finderPath: finderPath,
            finderCapturedAt: finderAge.map { now.addingTimeInterval(-$0) },
            appMemoryPath: appPath,
            panelCurrentPath: panelPath,
            now: now,
            freshness: freshness,
            priority: priority,
            secureInputActive: secureInput
        )
    }

    private static func decide(_ input: AutoJumpInput) -> AutoJumpDecision {
        AutoJumpPolicy.decide(input, isDirectory: isDirectory)
    }

    static func register(_ suite: TestSuite) {
        suite.test("finderFirst prefers a fresh Finder folder") {
            let decision = decide(input())
            try expectEqual(decision.path, finderPath, "path")
            guard case .jump(_, let source, _) = decision else {
                throw failure("expected jump")
            }
            try expectEqual(source, .finder, "source")
        }

        suite.test("stale Finder folder falls back to app memory") {
            let decision = decide(input(finderAge: 60 * 60))
            try expectEqual(decision.path, appPath, "path")
            guard case .jump(_, let source, _) = decision else {
                throw failure("expected jump")
            }
            try expectEqual(source, .appMemory, "source")
        }

        suite.test("appMemoryFirst prefers app memory") {
            let decision = decide(input(priority: .appMemoryFirst))
            try expectEqual(decision.path, appPath, "path")
        }

        suite.test("finderOnly ignores app memory when Finder is stale") {
            guard case .none(let reason) = decide(input(finderAge: 60 * 60, priority: .finderOnly)) else {
                throw failure("expected none")
            }
            try expect(reason.contains("stale"), "reason=\(reason)")
        }

        suite.test("appMemoryOnly ignores a fresh Finder folder") {
            let decision = decide(input(priority: .appMemoryOnly))
            try expectEqual(decision.path, appPath, "path")
        }

        suite.test("panel already at the Finder folder falls back to app memory") {
            let decision = decide(input(panelPath: finderPath + "/"))
            guard case .jump(let path, let source, _) = decision else {
                throw failure("expected the next candidate to be tried, got \(decision.summary)")
            }
            try expectEqual(path, appPath, "path")
            try expectEqual(source, .appMemory, "source")
        }

        suite.test("panel already at the app memory folder falls back to a fresh Finder folder") {
            let decision = decide(input(panelPath: appPath, priority: .appMemoryFirst))
            guard case .jump(let path, let source, _) = decision else {
                throw failure("expected finder fallback, got \(decision.summary)")
            }
            try expectEqual(path, finderPath, "path")
            try expectEqual(source, .finder, "source")
        }

        suite.test("skips only when every candidate is the panel directory") {
            guard case .none(let reason) = decide(input(appPath: finderPath, panelPath: finderPath)) else {
                throw failure("expected none")
            }
            try expect(reason.contains("no auto-jump target"), "reason=\(reason)")
        }

        suite.test("stale Finder folder with the panel at app memory reports why nothing was tried") {
            guard case .none(let reason) = decide(input(finderAge: 60 * 60, panelPath: appPath)) else {
                throw failure("expected none")
            }
            try expect(reason.contains("stale"), "reason=\(reason)")
        }

        suite.test("freshness boundary is inclusive") {
            let decision = decide(input(finderAge: freshness))
            try expectEqual(decision.path, finderPath, "path")
        }

        suite.test("missing Finder folder falls back to app memory") {
            let decision = decide(input(finderPath: "/missing/folder"))
            try expectEqual(decision.path, appPath, "path")
        }

        suite.test("no targets returns a diagnostic reason") {
            guard case .none(let reason) = decide(input(finderPath: nil, appPath: nil)) else {
                throw failure("expected none")
            }
            try expect(reason.contains("no Finder directory"), "reason=\(reason)")
            try expect(reason.contains("no app memory"), "reason=\(reason)")
        }

        suite.test("case and trailing slash do not defeat same-directory check") {
            let decision = decide(input(panelPath: "/users/tester/documents/"))
            try expectEqual(decision.path, appPath,
                            "same directory is skipped case-insensitively, next candidate still tried")
        }

        suite.test("secure input skips auto jump even when a target is fresh") {
            guard case .none(let reason) = decide(input(secureInput: true)) else {
                throw failure("expected none")
            }
            try expect(reason.contains("secure input"), "reason=\(reason)")
        }

        suite.test("auto jump requires readable panel directory even for save panels") {
            try expect(!AutoJumpPolicy.canAutoJump(panelDirectoryPath: nil),
                       "unreadable panel dir cannot satisfy panelDirAfter == target verification")
            try expect(!AutoJumpPolicy.canAutoJump(panelDirectoryPath: ""),
                       "empty panel dir must also skip auto jump")
            try expect(AutoJumpPolicy.canAutoJump(panelDirectoryPath: "/Users/tester/Documents"),
                       "readable panel dir permits auto jump")
        }

        suite.test("only panelGone resets the auto-jump gate on z-order hide") {
            try expect(OverlayVisibilityDecision.HideReason.panelGone.shouldResetAutoJumpGate,
                       "panel actually closed -> allow auto-jump on reopen")
            try expect(!OverlayVisibilityDecision.HideReason.panelOffScreen.shouldResetAutoJumpGate,
                       "switching Spaces must not re-fire auto-jump on return")
            try expect(!OverlayVisibilityDecision.HideReason.panelMinimized.shouldResetAutoJumpGate,
                       "unminimizing must not re-fire auto-jump on return")
        }
    }
}
