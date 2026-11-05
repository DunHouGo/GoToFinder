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
        suite.test("panel frontmost orders overlay directly above it at panel level") {
            let decision = OverlayZOrderPolicy.decide(input(front: panelPID))
            try expectEqual(decision.order, .abovePanel)
            try expectEqual(decision.level, 0, "level 必须与面板一致，不能无条件 floating")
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
