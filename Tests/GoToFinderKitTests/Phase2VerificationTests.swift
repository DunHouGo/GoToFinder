import Foundation
import GoToFinderKit

enum JumpVerificationTests {
    static func register(_ suite: TestSuite) {
        let savePanel = PanelInfo(pid: 4242, bundleID: "com.example.testapp", appName: "TestApp",
                                  kind: .save,
                                  frame: CGRect(x: 0, y: 0, width: 430, height: 197),
                                  identifier: "save-panel", title: "")

        suite.test("exact panelDirAfter wins") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panel: savePanel,
                                                    panelDirAfter: "/Users/Shared/B", saveWhere: "A",
                                                    formReadbackVerified: false)
            try expectEqual(outcome, .verified, "panel dir match is authoritative")
        }

        suite.test("save label without verified readback is not success") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panel: savePanel,
                                                    panelDirAfter: nil, saveWhere: "B",
                                                    formReadbackVerified: false)
            try expectEqual(outcome, .failed, "label alone must not pass")
        }

        suite.test("save label plus verified form readback passes as label evidence") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panel: savePanel,
                                                    panelDirAfter: nil, saveWhere: "B",
                                                    formReadbackVerified: true)
            try expectEqual(outcome, .verifiedBySaveLabel, "label + readback is acceptable")
            try expect(outcome.passed, "label evidence still counts as pass")
        }

        suite.test("unreadable panel dir on open panel fails even with a label") {
            let openPanel = PanelInfo(pid: 4242, bundleID: "com.example.testapp", appName: "TestApp",
                                      kind: .open,
                                      frame: CGRect(x: 0, y: 0, width: 430, height: 197),
                                      identifier: "open-panel", title: "")
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panel: openPanel,
                                                    panelDirAfter: nil, saveWhere: "B",
                                                    formReadbackVerified: true)
            try expectEqual(outcome, .failed, "label fallback only applies to save panels")
        }

        suite.test("wrong panel dir fails") {
            let outcome = JumpVerification.evaluate(target: "/Users/Shared/B", panel: savePanel,
                                                    panelDirAfter: "/Users/Shared/A", saveWhere: "B",
                                                    formReadbackVerified: true)
            try expectEqual(outcome, .failed, "panel dir mismatch must fail")
        }
    }
}
