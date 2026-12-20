import Foundation
import GoToFinderKit

/// 键盘完整性：Home/End/PageUp/PageDown/Tab 切分组；Return 在时间窗内只跳一次。
enum OverlayKeyboardTests {
    static func register(_ suite: TestSuite) {
        suite.test("Home and End jump to the edges") {
            try expectEqual(OverlayKeyboard.targetIndex(.home, current: 3, count: 7,
                                                       pageSize: 4, groupStarts: [0, 3]), 0, "Home")
            try expectEqual(OverlayKeyboard.targetIndex(.end, current: 3, count: 7,
                                                       pageSize: 4, groupStarts: [0, 3]), 6, "End")
        }

        suite.test("PageUp and PageDown clamp instead of wrapping") {
            try expectEqual(OverlayKeyboard.targetIndex(.pageDown, current: 0, count: 7,
                                                        pageSize: 3, groupStarts: [0]), 3, "向下翻页")
            try expectEqual(OverlayKeyboard.targetIndex(.pageDown, current: 6, count: 7,
                                                        pageSize: 3, groupStarts: [0]), 6, "到底不屈回顶部")
            try expectEqual(OverlayKeyboard.targetIndex(.pageUp, current: 6, count: 7,
                                                        pageSize: 3, groupStarts: [0]), 3, "向上翻页")
            try expectEqual(OverlayKeyboard.targetIndex(.pageUp, current: 1, count: 7,
                                                        pageSize: 3, groupStarts: [0]), 0, "到顶不绕回")
        }

        suite.test("Tab cycles through group starts and wraps") {
            let starts = [0, 3, 5]
            try expectEqual(OverlayKeyboard.targetIndex(.nextGroup, current: 0, count: 7,
                                                        pageSize: 4, groupStarts: starts), 3, "第一组 → 第二组")
            try expectEqual(OverlayKeyboard.targetIndex(.nextGroup, current: 3, count: 7,
                                                        pageSize: 4, groupStarts: starts), 5, "第二组 → 第三组")
            try expectEqual(OverlayKeyboard.targetIndex(.nextGroup, current: 5, count: 7,
                                                        pageSize: 4, groupStarts: starts), 0, "第三组 → 回到第一组")
            try expectEqual(OverlayKeyboard.targetIndex(.previousGroup, current: 0, count: 7,
                                                        pageSize: 4, groupStarts: starts), 5, "反向也要绕回")
        }

        suite.test("empty list has no keyboard target") {
            try expectNil(OverlayKeyboard.targetIndex(.home, current: nil, count: 0,
                                                      pageSize: 4, groupStarts: []), "空列表")
            try expectNil(OverlayKeyboard.targetIndex(.nextGroup, current: nil, count: 0,
                                                      pageSize: 4, groupStarts: []), "空分组")
        }

        suite.test("key codes map to the extended navigation commands") {
            try expectEqual(OverlayKeyCommand.map(keyCode: 115), .home, "Home")
            try expectEqual(OverlayKeyCommand.map(keyCode: 119), .end, "End")
            try expectEqual(OverlayKeyCommand.map(keyCode: 116), .pageUp, "PageUp")
            try expectEqual(OverlayKeyCommand.map(keyCode: 121), .pageDown, "PageDown")
            try expectEqual(OverlayKeyCommand.map(keyCode: 48), .focusNext, "Tab 走焦点链")
        }

        suite.test("Return pressed twice inside the window jumps once") {
            var gate = ReturnPressGate(window: 0.4)
            try expect(gate.accept(at: 100), "第一次必须触发")
            try expect(!gate.accept(at: 100.12), "紧接着第二次是重复")
            try expect(gate.accept(at: 100.5), "窗口结束后允许下一次跳转")
        }

        suite.test("Return gate resets when the overlay is shown again") {
            var gate = ReturnPressGate(window: 0.4)
            try expect(gate.accept(at: 100), "第一次")
            gate.reset()
            try expect(gate.accept(at: 100.1), "重新 show 后丢弃旧时间戳")
        }

        suite.test("empty query backspace is consumed while input is focused") {
            try expect(OverlayKeyPolicy.consumesBackspace(isVisible: true, isInputActive: true),
                       "must swallow backspace in focused input even when query is already empty")
            try expect(!OverlayKeyPolicy.consumesBackspace(isVisible: true, isInputActive: false),
                       "must pass backspace through when input is not focused")
            try expect(!OverlayKeyPolicy.consumesBackspace(isVisible: false, isInputActive: true),
                       "must pass backspace through when overlay is hidden")
        }
    }
}
