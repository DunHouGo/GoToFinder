import Foundation
import GoToFinderKit

/// 状态分层：loading / empty / ready / failure 必须互斥且可推导；
/// Retry 必须真的回到 loading 再重新出结果（不能停在失败态）。
enum OverlayStateTests {
    static func register(_ suite: TestSuite) {
        suite.test("loading wins while candidates are still being read") {
            let state = OverlayStateMachine.state(isLoading: true, itemCount: 0, failure: nil)
            try expectEqual(state, .loading, "面板刚出现、候选未就绪")
        }

        suite.test("no recorded folders derives the empty state, not loading") {
            let state = OverlayStateMachine.state(isLoading: false, itemCount: 0, failure: nil)
            try expectEqual(state, .empty, "查完但没有记录")
        }

        suite.test("candidates derive the ready state with a count") {
            let state = OverlayStateMachine.state(isLoading: false, itemCount: 3, failure: nil)
            try expectEqual(state, .ready(count: 3), "有候选")
        }

        suite.test("a failed jump stays visible even when there are items") {
            let info = JumpFailureInfo(message: "跳转未生效（面板目录没变）",
                                       path: "/Users/dunhou/Desktop", isRetryable: true)
            let state = OverlayStateMachine.state(isLoading: false, itemCount: 4, failure: info)
            try expectEqual(state, .failure(info), "失败态不能被 ready 覆盖")
        }

        suite.test("retry moves failure to loading and clears the failure") {
            let info = JumpFailureInfo(message: "跳转未生效", path: "/x", isRetryable: true)
            let failed = OverlayStateMachine.state(isLoading: false, itemCount: 2, failure: info)
            let retrying = OverlayStateMachine.afterRetry(failed)
            try expectEqual(retrying, .loading, "Retry 必须重跑，而不是原地重画失败文案")
            let done = OverlayStateMachine.state(isLoading: false, itemCount: 2, failure: nil)
            try expectEqual(done, .ready(count: 2), "重跑成功后回到 ready")
        }

        suite.test("retry is a no-op outside the failure state") {
            try expectEqual(OverlayStateMachine.afterRetry(.empty), .empty, "空态没有可重试的跳转")
            try expectEqual(OverlayStateMachine.afterRetry(.ready(count: 2)), .ready(count: 2), "就绪态不变")
        }

        suite.test("retry target is only offered when a path was recorded") {
            let withPath = JumpFailureInfo(message: "x", path: "/Users/dunhou/Desktop", isRetryable: true)
            let without = JumpFailureInfo(message: "x", path: nil, isRetryable: true)
            try expectEqual(OverlayStateMachine.retryPath(for: withPath), "/Users/dunhou/Desktop", "有路径可重试")
            try expectNil(OverlayStateMachine.retryPath(for: without), "无路径不可重试")
        }

        suite.test("bar feedback prioritizes read-only, failure, undo, then transient status") {
            let info = JumpFailureInfo(message: "failed", path: "/tmp/a", isRetryable: true)
            try expectEqual(
                BarFeedbackPolicy.resolve(readOnlyMessage: "no ax", failure: info,
                                          status: "ok", statusProgress: false, hasUndo: true),
                .readOnly("no ax"),
                "read-only overrides everything")
            try expectEqual(
                BarFeedbackPolicy.resolve(readOnlyMessage: nil, failure: info,
                                          status: "ok", statusProgress: false, hasUndo: true),
                .failure(info),
                "failure overrides undo and status")
            try expectEqual(
                BarFeedbackPolicy.resolve(readOnlyMessage: nil, failure: nil,
                                          status: "Auto-jumped", statusProgress: false, hasUndo: true),
                .undo(message: "Auto-jumped"),
                "undo banner surfaced in bar mode")
            try expectEqual(
                BarFeedbackPolicy.resolve(readOnlyMessage: nil, failure: nil,
                                          status: "Jumping…", statusProgress: true, hasUndo: false),
                .status(message: "Jumping…", inProgress: true),
                "progress status surfaced in bar mode")
            try expectEqual(
                BarFeedbackPolicy.resolve(readOnlyMessage: nil, failure: nil,
                                          status: nil, statusProgress: false, hasUndo: false),
                .none,
                "idle bar shows chips")
        }
    }
}
