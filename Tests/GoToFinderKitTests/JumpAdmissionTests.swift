import Foundation
import GoToFinderKit

/// 跳转前的准入判定：目录已失效必须在合成按键之前被拦住。
enum JumpAdmissionTests {
    static func register(_ suite: TestSuite) {
        suite.test("a missing folder is refused before any synthetic keystroke") {
            try expectEqual(JumpAdmissionPolicy.decide(isMissing: true, hasPanel: true, canJump: true),
                            .missing)
        }

        suite.test("a closed panel is reported as no panel") {
            try expectEqual(JumpAdmissionPolicy.decide(isMissing: false, hasPanel: false, canJump: true),
                            .noPanel)
        }

        suite.test("revoked permissions degrade to read-only") {
            try expectEqual(JumpAdmissionPolicy.decide(isMissing: false, hasPanel: true, canJump: false),
                            .readOnly)
        }

        suite.test("a healthy request is allowed") {
            try expectEqual(JumpAdmissionPolicy.decide(isMissing: false, hasPanel: true, canJump: true),
                            .allowed)
        }
    }
}
