import Foundation
import GoToFinderKit

/// 浮层可见性：按“面板是否被别的窗口遮挡”判定，而不是按 App 是否失活。
enum OverlayVisibilityPolicyTests {
    private static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private static let panel = CGRect(x: 200, y: 100, width: 800, height: 448)
    private static let panelPID: pid_t = 9001
    private static let overlayPID: pid_t = 9002

    private static func window(_ pid: pid_t, _ owner: String, _ frame: CGRect,
                               layer: Int = 0, alpha: Double = 1) -> WindowSnapshot {
        WindowSnapshot(pid: pid, ownerName: owner, layer: layer, frame: frame, alpha: alpha)
    }

    private static func decide(_ windows: [WindowSnapshot],
                               panelOnScreen: Bool = true) -> OverlayVisibilityDecision {
        OverlayVisibilityPolicy.decide(panelFrame: panel, panelPID: panelPID,
                                       overlayPID: overlayPID, windows: windows,
                                       panelOnScreen: panelOnScreen)
    }

    static func register(_ suite: TestSuite) {
        suite.test("deactivated panel with no occluder keeps the overlay") {
            let decision = decide([window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        // 语义变更：遮挡不再等于“收起浮层”。浮层层级跟随面板窗口，
        // 被别的窗口盖住时应该一起被盖住，而不是被隐藏。
        suite.test("another app window covering the panel keeps the overlay (covered, not hidden)") {
            let decision = decide([window(111, "Safari", screen), window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep, "遮挡只影响可见性层级，不触发 hide")
        }

        suite.test("small non-overlapping window keeps the overlay") {
            let decision = decide([window(111, "Safari", CGRect(x: 1200, y: 50, width: 200, height: 120)),
                                  window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        suite.test("overlay window is never treated as an occluder") {
            let decision = decide([window(overlayPID, "GoToFinder", panel),
                                   window(111, "Safari", CGRect(x: 1200, y: 50, width: 200, height: 120)),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep, "浮层自己覆盖面板中心不算遮挡")
        }

        suite.test("window behind the panel does not hide the overlay") {
            let decision = decide([window(panelPID, "Preview", panel), window(111, "Safari", screen)])
            try expectEqual(decision, .keep)
        }

        suite.test("missing or minimized panel hides the overlay") {
            let decision = decide([window(111, "Safari", screen)], panelOnScreen: false)
            try expectEqual(decision, .hide(reason: .panelGone))
        }

        // 同上：全屏/高层窗口只是盖住面板与浮层，不触发 hide。
        suite.test("full screen app keeps the overlay (covered, not hidden)") {
            let decision = decide([window(111, "Keynote", screen), window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        suite.test("higher layer window over the panel keeps the overlay (covered, not hidden)") {
            let decision = decide([window(111, "Safari palette", screen, layer: 3),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        // 现场取证发现：Dock / 状态栏这类系统层窗口的 CGWindow bounds 是整屏，
        // 但内容透明（Dock 只画底部一小条），按 frame 判定会永久误判为遮挡。
        suite.test("full-screen system chrome does not hide the overlay") {
            let decision = decide([window(453, "Dock", screen, layer: 20),
                                   window(111, "Control Center", screen, layer: 25),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep, "系统层窗口的整屏 frame 不代表真的挡住面板")
        }

        // WPS Office 会留一个 layer=2147483630、alpha=1、整屏的“截图/置顶”辅助窗口，
        // 内容为空但出现在窗口列表最前面；不能把它当成遮挡。
        suite.test("max-level helper window does not hide the overlay") {
            let decision = decide([window(1340, "WPS Office", screen, layer: 2_147_483_630),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        suite.test("transparent window does not hide the overlay") {
            let decision = decide([window(111, "Safari", screen, alpha: 0),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }

        // 面板 App 自己的文档窗口会在 sheet 之后出现在窗口列表里；
        // 即使它的 frame 覆盖面板中心，也不是“别的 App 挡住面板”。
        suite.test("panel app's own window is not an occluder") {
            let decision = decide([window(panelPID, "Preview", screen),
                                   window(panelPID, "Preview", panel)])
            try expectEqual(decision, .keep)
        }
    }
}
