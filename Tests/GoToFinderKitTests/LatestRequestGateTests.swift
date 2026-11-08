import Foundation
import GoToFinderKit

/// 异步回调的“是否仍是最新请求”判定。
/// 这两种场景都必须让旧令牌失效：延迟 hide 撞上新一轮显示、旧查询的文件结果晚于新查询返回。
enum LatestRequestGateTests {
    static func register(_ suite: TestSuite) {
        suite.test("a new request invalidates the previous token") {
            var gate = LatestRequestGate()
            let first = gate.begin()
            try expectEqual(gate.isCurrent(first), true, "刚发出的请求应是最新的")
            let second = gate.begin()
            try expectEqual(gate.isCurrent(first), false, "新请求发出后旧令牌必须失效")
            try expectEqual(gate.isCurrent(second), true, "最新令牌应有效")
        }

        suite.test("a deferred hide is stale once a new overlay session is shown") {
            var gate = LatestRequestGate()
            let hideToken = gate.begin()
            _ = gate.begin()
            try expectEqual(gate.isCurrent(hideToken), false, "新会话开始后，延迟隐藏必须失效")
        }

        suite.test("an old file search result is stale after the query changes") {
            var gate = LatestRequestGate()
            let oldScan = gate.begin()
            _ = gate.begin()
            try expectEqual(gate.isCurrent(oldScan), false, "旧查询的结果不能覆盖新查询")
        }
    }
}
