import Foundation
import GoToFinderKit

/// 横栏输入反馈：焦点态、占位、关键字高亮区间、空态、动画 token。
enum BarSearchFeedbackTests {
    static func register(_ suite: TestSuite) {
        suite.test("prefix query highlights the leading run") {
            let highlight = BarSearchFeedback.highlight(name: "Downloads", query: "down")
            try expectEqual(highlight.kind, .prefix)
            try expectEqual(highlight.ranges, [NSRange(location: 0, length: 4)])
        }

        suite.test("substring query highlights only the matched run") {
            let highlight = BarSearchFeedback.highlight(name: "MyDocuments", query: "docu")
            try expectEqual(highlight.kind, .substring)
            try expectEqual(highlight.ranges, [NSRange(location: 2, length: 4)],
                            "只高亮匹配片段，不是整行")
        }

        suite.test("full-pinyin query marks the whole name") {
            let highlight = BarSearchFeedback.highlight(name: "桌面", query: "zhuomian")
            try expectEqual(highlight.kind, .pinyin)
            try expectEqual(highlight.ranges, [NSRange(location: 0, length: 2)],
                            "拼音命中无法逐字定位，整名强调")
        }

        suite.test("unmatched query has no ranges") {
            let highlight = BarSearchFeedback.highlight(name: "Desktop", query: "zzz")
            try expectEqual(highlight.kind, .none)
            try expectEqual(highlight.ranges, [])
        }

        suite.test("empty state differentiates no input, no match and loading") {
            try expectEqual(BarSearchFeedback.emptyKind(query: "", hasItems: false, isLoading: false),
                            .noInput)
            try expectEqual(BarSearchFeedback.emptyKind(query: "abc", hasItems: false, isLoading: false),
                            .noMatch)
            try expectEqual(BarSearchFeedback.emptyKind(query: "abc", hasItems: false, isLoading: true),
                            .loading)
            try expectEqual(BarSearchFeedback.emptyKind(query: "abc", hasItems: true, isLoading: false),
                            .none)
        }

        suite.test("row emphasis prefers selection over hover") {
            try expectEqual(BarSearchFeedback.rowEmphasis(selected: false, hovered: false), .none)
            try expectEqual(BarSearchFeedback.rowEmphasis(selected: false, hovered: true), .hover)
            try expectEqual(BarSearchFeedback.rowEmphasis(selected: true, hovered: false), .selected)
            try expectEqual(BarSearchFeedback.rowEmphasis(selected: true, hovered: true), .selected,
                            "选中态优先，避免 hover 盖掉键盘选中")
        }

        suite.test("focus and animation tokens are stable") {
            try expectEqual(BarSearchFeedback.focusFadeDuration, 0.12)
            try expectEqual(BarSearchFeedback.resultsFadeDuration, 0.15)
            try expectEqual(BarSearchFeedback.panelTransitionDuration, 0.16)
            try expectEqual(BarSearchFeedback.caretPeriod, 0.5)
            try expect(BarSearchFeedback.caretVisible(at: 0.0), "起始可见")
            try expect(!BarSearchFeedback.caretVisible(at: 0.5), "半周期隐藏")
            try expect(BarSearchFeedback.caretVisible(at: 1.0), "整周期再次可见")
        }
    }
}
