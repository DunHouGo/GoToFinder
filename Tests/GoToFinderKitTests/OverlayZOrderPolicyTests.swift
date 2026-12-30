import Foundation
import GoToFinderKit

/// 浮层层级策略：浮层跟着面板窗口走，而不是永远置顶、也不是被遮挡就隐藏。
enum OverlayZOrderPolicyTests {
    private static let panelPID: pid_t = 9001
    private static let otherPID: pid_t = 9002

    private static func input(front: pid_t?,
                              panelAlive: Bool = true,
                              panelMinimized: Bool = false,
                              panelOnScreen: Bool = true,
                              panelWindowNumber: Int? = 501,
                              panelLevel: Int = 0,
                              overlayLevel: Int = 3) -> OverlayZOrderInput {
        OverlayZOrderInput(panelWindowNumber: panelWindowNumber, panelLevel: panelLevel,
                           panelPID: panelPID, overlayWindowNumber: 901,
                           overlayLevel: overlayLevel, panelAlive: panelAlive,
                           panelMinimized: panelMinimized, panelOnScreen: panelOnScreen,
                           frontWindowOwner: front)
    }

    static func register(_ suite: TestSuite) {
        // 同层时点一下面板，它就压到浮层前面，要等下一轮轮询才排回来（看起来闪一下）。
        suite.test("panel app frontmost keeps the bar one level above the panel") {
            let decision = OverlayZOrderPolicy.decide(input(front: panelPID))
            try expectEqual(decision.order, .abovePanel)
            try expectEqual(decision.level, 1, "one above the panel")
        }

        suite.test("the raised level follows the panel level") {
            let decision = OverlayZOrderPolicy.decide(input(front: panelPID, panelLevel: 8))
            try expectEqual(decision.level, 9, "one above a modal panel")
        }

        suite.test("covering window from another app keeps overlay visible at panel level") {
            let decision = OverlayZOrderPolicy.decide(input(front: otherPID))
            try expectEqual(decision.isHidden, false, "别的窗口盖住面板时不能 hide")
            try expectEqual(decision.order, .sameLevelRestack,
                            "别的 App 在前台时不抬到最前，才能和面板一起被盖住")
            try expectEqual(decision.level, 0)
        }

        suite.test("deactivated panel app with panel on screen keeps overlay") {
            let decision = OverlayZOrderPolicy.decide(input(front: otherPID))
            try expectEqual(decision.isHidden, false)
            try expectEqual(decision.level, 0)
        }

        // 降层后窗口会排在该层最前，不重排就压住了刚切过去的别的 App。
        suite.test("lowering the bar for another app restacks it just above the panel") {
            let decision = OverlayZOrderPolicy.decide(input(front: otherPID, overlayLevel: 1))
            try expectEqual(decision.level, 0)
            try expectEqual(decision.restackAfterLowering, true)
        }

        suite.test("a bar already at panel level is left where it is") {
            let decision = OverlayZOrderPolicy.decide(input(front: otherPID, overlayLevel: 0))
            try expectEqual(decision.restackAfterLowering, false)
        }

        suite.test("minimized panel hides overlay") {
            let decision = OverlayZOrderPolicy.decide(input(front: panelPID, panelMinimized: true))
            try expectEqual(decision.order, .hide(.panelMinimized))
        }

        suite.test("destroyed panel hides overlay") {
            let decision = OverlayZOrderPolicy.decide(input(front: nil, panelAlive: false))
            try expectEqual(decision.order, .hide(.panelGone))
        }

        suite.test("panel leaving the screen hides overlay") {
            let decision = OverlayZOrderPolicy.decide(input(front: nil, panelOnScreen: false))
            try expectEqual(decision.order, .hide(.panelOffScreen))
        }

        suite.test("unknown panel window number falls back to same-level restack") {
            let decision = OverlayZOrderPolicy.decide(input(front: panelPID, panelWindowNumber: nil))
            try expectEqual(decision.order, .sameLevelRestack)
            try expectEqual(decision.level, 0)
        }

        // App 层靠窗口编号 + frame 找面板；名字不可靠（本地化/同名 App）。
        suite.test("panel locator matches pid and frame") {
            let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
            let frame = CGRect(x: 200, y: 100, width: 800, height: 448)
            let windows = [
                WindowSnapshot(pid: otherPID, ownerName: "Preview", layer: 0, frame: frame,
                               windowNumber: 777),
                WindowSnapshot(pid: panelPID, ownerName: "Preview", layer: 0,
                               frame: frame.offsetBy(dx: 10, dy: 0), windowNumber: 778),
                WindowSnapshot(pid: panelPID, ownerName: "Preview", layer: 0, frame: frame,
                               windowNumber: 501)
            ]
            let found = OverlayZOrderPolicy.locatePanel(panelFrame: frame, panelPID: panelPID,
                                                        windows: windows)
            try expectEqual(found?.windowNumber, 501)
            try expectEqual(OverlayZOrderPolicy.locatePanel(panelFrame: screen, panelPID: panelPID,
                                                            windows: windows), nil)
        }
    }
}
