import Foundation
import GoToFinderKit

/// “面板出现 → 浮层可见”必须从面板真正上屏开始算，拿不到上屏时刻就不能判通过。
enum PerceivedLatencyTests {
    static func register(_ suite: TestSuite) {
        suite.test("latency runs from the panel reaching the screen") {
            let ms = PerceivedLatency.milliseconds(onScreenAt: 10.000, visibleAt: 10.020)
            try expectEqual(ms ?? -1, 20, accuracy: 0.001, "上屏到浮层可见")
        }
        suite.test("an overlay that beats the panel counts as zero") {
            let ms = PerceivedLatency.milliseconds(onScreenAt: 10.050, visibleAt: 10.020)
            try expectEqual(ms ?? -1, 0, accuracy: 0.001)
        }
        suite.test("a sample without an on-screen time fails the gate") {
            let verdict = PerceivedLatency.verdict([20, nil, 30])
            try expect(!verdict.passed, "测不到的样本不能当作达标")
            try expect(verdict.message.contains("1/3"), "要说明缺了几个样本，got \(verdict.message)")
        }
        suite.test("complete samples are judged by the red line") {
            try expect(PerceivedLatency.verdict([20, 30, 45]).passed, "20/30/45ms 达标")
            try expect(!PerceivedLatency.verdict([200, 210]).passed, "200ms 超线")
            try expect(!PerceivedLatency.verdict([]).passed, "没有样本不能算通过")
        }
    }
}
