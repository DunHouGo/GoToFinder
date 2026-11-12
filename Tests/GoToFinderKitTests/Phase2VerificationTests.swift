import Foundation
import GoToFinderKit

enum JumpVerificationTests {
    static func register(_ suite: TestSuite) {
        suite.test("exact panelDirAfter wins") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B",
                                                    panelDirAfter: "/Users/Shared/B")
            try expectEqual(outcome, .verified, "panel dir match is authoritative")
            try expect(outcome.passed, "verified must pass")
        }

        suite.test("unreadable panel dir is unverified, never a pass") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panelDirAfter: nil)
            try expectEqual(outcome, .unverified, "no directory readback means unverified")
            try expect(!outcome.passed, "unverified must not pass")
            try expectEqual(outcome.evidence, "panelDirAfterUnreadable", "evidence must name the gap")
        }

        suite.test("wrong panel dir fails") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B",
                                                    panelDirAfter: "/Users/Shared/A")
            try expectEqual(outcome, .failed, "panel dir mismatch must fail")
            try expect(!outcome.passed, "mismatch must not pass")
        }

        suite.test("same folder name in another directory is a mismatch") {
            // 红线：/A/Projects 与 /B/Projects 同名不同目录，必须判失败。
            let outcome = JumpVerification.evaluate(target: "/A/Projects",
                                                    panelDirAfter: "/B/Projects")
            try expectEqual(outcome, .failed, "same basename must not stand in for the same directory")
            try expect(!outcome.passed, "same basename must not pass")
        }
    }
}
