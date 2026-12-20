import Foundation
import GoToFinderKit

/// 横栏输入区的光标几何：只在真正的输入态显示，位置由真实排版宽度决定。
enum BarInputCaretModelTests {
    /// 6pt/拉丁字符、12pt/全角字符（含中文），用来证明没有写死坐标。
    static func measure(_ text: String) -> Double {
        text.unicodeScalars.reduce(0) { total, scalar in
            total + (scalar.value >= 0x2E80 ? 12 : 6)
        }
    }

    static func model(active: Bool, text: String) -> BarInputCaretModel {
        BarInputCaretModel(isActive: active, text: text,
                           placeholder: "找文件或文件夹…", measureTextWidth: measure)
    }

    static func register(_ suite: TestSuite) {
        suite.test("inactive never shows a caret, even with text") {
            let caret = model(active: false, text: "Desktop")
            try expectEqual(caret.showsCaret, false, "未激活不画光标")
            try expectEqual(caret.showsPlaceholder, false, "有文本时不显示占位")
        }

        suite.test("inactive empty shows the placeholder at the padding, no caret") {
            let caret = model(active: false, text: "")
            try expectEqual(caret.showsCaret, false)
            try expectEqual(caret.showsPlaceholder, true)
            try expectEqual(caret.placeholderX, BarInputCaretModel.horizontalPadding,
                            accuracy: 0.01, "未激活占位从内边距开始")
        }

        suite.test("active empty puts the caret at the padding and pushes placeholder right") {
            let caret = model(active: true, text: "")
            try expectEqual(caret.showsCaret, true)
            try expectEqual(caret.caretX, BarInputCaretModel.horizontalPadding,
                            accuracy: 0.01, "空文本时光标=内边距")
            try expectEqual(caret.showsPlaceholder, true)
            try expectGreaterThan(caret.placeholderX,
                                  BarInputCaretModel.horizontalPadding + 0.01,
                                  "光标在占位文字之前，占位必须右移")
        }

        suite.test("active text moves the caret with the measured width") {
            let short = model(active: true, text: "Doc")
            let long = model(active: true, text: "Desktop")
            try expectEqual(short.caretX, BarInputCaretModel.horizontalPadding + 18,
                            accuracy: 0.01)
            try expectEqual(long.caretX, BarInputCaretModel.horizontalPadding + 42,
                            accuracy: 0.01)
            try expectGreaterThan(long.caretX, short.caretX, "光标随文本宽度增长")
            try expectEqual(long.showsPlaceholder, false, "有文本时不显示占位")
        }

        suite.test("mixed CJK and latin use the measured layout") {
            let mixed = model(active: true, text: "文件A")
            // 12 + 12 + 6 = 30
            try expectEqual(mixed.caretX, BarInputCaretModel.horizontalPadding + 30,
                            accuracy: 0.01, "中英混排按实际宽度")
            let latinFirst = model(active: true, text: "A文件")
            try expectEqual(latinFirst.caretX, BarInputCaretModel.horizontalPadding + 30,
                            accuracy: 0.01)
        }

        suite.test("placeholder hides as soon as any text exists") {
            try expectEqual(model(active: false, text: "a").showsPlaceholder, false)
            try expectEqual(model(active: true, text: "a").showsPlaceholder, false)
            try expectEqual(model(active: true, text: "").showsPlaceholder, true)
        }

        suite.test("caretIndex moves caret inside text and selectAll hides caret") {
            let mid = BarInputCaretModel(isActive: true, text: "Desktop", placeholder: "",
                                         caretIndex: 3, measureTextWidth: measure)
            try expectEqual(mid.showsCaret, true, "未全选时显示光标")
            try expectEqual(mid.caretX, BarInputCaretModel.horizontalPadding + 18,
                            accuracy: 0.01, "光标位于前 3 个字符后")

            let all = BarInputCaretModel(isActive: true, text: "Desktop", placeholder: "",
                                         selectAll: true, measureTextWidth: measure)
            try expectEqual(all.showsCaret, false, "全选态不画闪烁竖线")
            try expectEqual(all.showsSelection, true, "全选态显示选区底色")
            try expectEqual(all.selectionWidth, 42, accuracy: 0.01, "选区宽度等于全文宽")
        }
    }
}
