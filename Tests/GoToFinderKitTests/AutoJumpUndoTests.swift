import Foundation
import GoToFinderKit

/// 自动跳转后的“3 秒内可撤销”纯逻辑。
/// 只决定是否提供撤销、撤销目标是谁、何时过期；点按钮和定时器由 App 层接线。
enum AutoJumpUndoTests {
    private static let now = Date(timeIntervalSince1970: 1_000)

    static func register(_ suite: TestSuite) {
        suite.test("no undo without a readable previous directory") {
            try expectNil(AutoJumpUndo.make(previous: nil, target: "/Users/tester/B", now: now),
                          "nil previous")
            try expectNil(AutoJumpUndo.make(previous: "  ", target: "/Users/tester/B", now: now),
                          "blank previous")
        }

        suite.test("no undo when previous is the target") {
            try expectNil(AutoJumpUndo.make(previous: "/Users/tester/A/",
                                            target: "/Users/tester/A", now: now),
                          "same directory")
        }

        suite.test("undo stays available inside the three second window") {
            let undo = try expectNotNil(
                AutoJumpUndo.make(previous: "/Users/tester/A", target: "/Users/tester/B", now: now),
                "undo")
            try expectEqual(undo.previousPath, "/Users/tester/A", "previous path")
            try expect(undo.canUndo(at: now.addingTimeInterval(2.9)), "2.9s should still allow undo")
        }

        suite.test("undo expires at the three second boundary") {
            let undo = try expectNotNil(
                AutoJumpUndo.make(previous: "/Users/tester/A", target: "/Users/tester/B", now: now),
                "undo")
            try expect(!undo.canUndo(at: now.addingTimeInterval(3.0)), "3.0s should be expired")
            try expect(!undo.canUndo(at: now.addingTimeInterval(10.0)), "10s should be expired")
        }
    }
}
