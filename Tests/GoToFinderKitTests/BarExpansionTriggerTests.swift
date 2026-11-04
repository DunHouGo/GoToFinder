import Foundation
import GoToFinderKit

/// 二次面板展开条件：`focused || query 非空`，且没有内容时不展开空面板。
enum BarExpansionTriggerTests {
    static func register(_ suite: TestSuite) {
        suite.test("unfocused and no query collapses") {
            try expectEqual(BarExpansionTrigger.shouldExpand(focused: false, query: "",
                                                             hasContent: true), false)
        }

        suite.test("focused with no query expands") {
            try expectEqual(BarExpansionTrigger.shouldExpand(focused: true, query: "",
                                                             hasContent: true), true)
        }

        suite.test("unfocused with a query still expands") {
            try expectEqual(BarExpansionTrigger.shouldExpand(focused: false, query: "doc",
                                                             hasContent: true), true)
        }

        suite.test("unfocused and empty query stays collapsed") {
            try expectEqual(BarExpansionTrigger.shouldExpand(focused: false, query: "   ",
                                                             hasContent: true), false)
        }

        suite.test("no content means no blank panel") {
            try expectEqual(BarExpansionTrigger.shouldExpand(focused: true, query: "",
                                                             hasContent: false), false)
        }
    }
}

/// 点击命中顺序：撤销 > 齿轮 > 次级按钮 > 输入区 > chip/行。
enum BarInputHitPriorityTests {
    static let input = CGRect(x: 10, y: 6, width: 150, height: 28)
    static let gear = CGRect(x: 200, y: 8, width: 18, height: 18)
    static let menu = CGRect(x: 220, y: 8, width: 16, height: 18)
    static let undo = CGRect(x: 10, y: 6, width: 60, height: 24)

    static func register(_ suite: TestSuite) {
        suite.test("input beats a chip row underneath it") {
            let rows = [OverlayRowRect(id: 7, rect: input.insetBy(dx: -4, dy: -4))]
            let hit = OverlayChromeHitTesting.hit(point: CGPoint(x: 20, y: 20), rows: rows,
                                                  gear: gear, menu: menu, undo: nil,
                                                  input: input)
            try expectEqual(hit, .input, "点输入区绝不能触发 chip/行跳转")
        }

        suite.test("gear and secondary button beat the input area") {
            let rows = [OverlayRowRect(id: 7, rect: gear)]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 205, y: 15),
                                                        rows: rows, gear: gear,
                                                        menu: menu, input: input), .gear)
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 225, y: 15),
                                                        rows: rows, gear: gear,
                                                        menu: menu, input: input), .menu)
        }

        suite.test("cadence undo beats everything") {
            let rows = [OverlayRowRect(id: 7, rect: undo)]
            let hit = OverlayChromeHitTesting.hit(point: CGPoint(x: 20, y: 15), rows: rows,
                                                  gear: undo, menu: undo, undo: undo,
                                                  input: undo)
            try expectEqual(hit, .undo)
        }
    }
}
