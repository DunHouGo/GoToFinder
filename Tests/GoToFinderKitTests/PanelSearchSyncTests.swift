import Foundation
import GoToFinderKit

enum PanelSearchSyncTests {
    static func register(_ suite: TestSuite) {
        suite.test("typing writes the trimmed keyword") {
            try expectEqual(PanelSearchSync.write(for: "  doc ", previous: ""), "doc", "写面板搜索框")
            try expectNil(PanelSearchSync.write(for: "doc", previous: "doc"), "相同关键字不重复写")
        }

        suite.test("clearing the query clears the panel search box") {
            try expectEqual(PanelSearchSync.write(for: "", previous: "doc"), "", "清空必须写空串")
            try expectEqual(PanelSearchSync.write(for: "   ", previous: "doc"), "", "空白等同清空")
            try expectNil(PanelSearchSync.write(for: "   ", previous: ""), "本来就空则不动")
        }

        suite.test("hiding the overlay always clears the panel") {
            try expectEqual(PanelSearchSync.onHideWrite, "", "浮层关闭必须清空面板搜索框")
        }

        suite.test("debounce stays within 80-120ms") {
            try expectGreaterThanOrEqual(PanelSearchSync.debounceMilliseconds, 80, "去抖下限")
            try expectLessThanOrEqual(PanelSearchSync.debounceMilliseconds, 120, "去抖上限")
        }
    }
}
