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

        suite.test("a naming field inside the panel takes the keyboard back") {
            // 存盘对话框“新建文件夹”的命名框：系统焦点是文本框，但 id 不是面板搜索框。
            // 这时浮层必须让出键盘，否则名字会被抄进浮层查询并写回搜索框。
            try expect(PanelSearchSync.shouldYieldText(focusedRole: "AXTextField",
                                                       focusedIdentifier: "_NS:57"),
                       "命名框必须让浮层停手")
            try expect(PanelSearchSync.shouldYieldText(focusedRole: "AXComboBox",
                                                       focusedIdentifier: nil),
                       "没有 id 的文本框也不能当成搜索框")
            try expect(!PanelSearchSync.shouldYieldText(focusedRole: "AXTextField",
                                                        focusedIdentifier: PanelSearchSync.fieldIdentifier),
                       "面板自己的搜索框仍归浮层（输入即搜）")
            try expect(!PanelSearchSync.shouldYieldText(focusedRole: "AXOutline",
                                                        focusedIdentifier: nil),
                       "列表/按钮上的焦点不影响浮层")
            try expect(!PanelSearchSync.shouldYieldText(focusedRole: nil, focusedIdentifier: "_NS:57"),
                       "没有焦点元素时不拦")
        }
    }
}
