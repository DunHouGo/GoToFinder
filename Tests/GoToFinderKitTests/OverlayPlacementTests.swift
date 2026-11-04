import Foundation
import GoToFinderKit

enum OverlayPlacementTests {
    private static let size = CGSize(width: 320, height: 348)
    private static let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                               visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900))

    static func register(_ suite: TestSuite) {
        suite.test("prefers right side when space allows") {
            // AX 面板 (100,100,500,400)，主屏高 900 → Cocoa y = 900-500 = 400
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectEqual(origin.x, 600 + 8, "x")
            try expectEqual(origin.y, 800 - 348, "y")
        }

        suite.test("falls back to left side when right overflows") {
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 800, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectEqual(origin.x, 800 - 320 - 8, "x")
        }

        suite.test("clamps into visible frame") {
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 10, y: 10, width: 1420, height: 880),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectGreaterThanOrEqual(origin.x, screen.visibleFrame.minX + OverlayPlacement.margin, "minX")
            try expectLessThanOrEqual(origin.x + size.width,
                                      screen.visibleFrame.maxX - OverlayPlacement.margin, "maxX")
        }

        suite.test("secondary screen on the left") {
            let secondary = ScreenGeometry(frame: CGRect(x: -1920, y: 0, width: 1920, height: 900),
                                           visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 900))
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: -1800, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen, secondary], size: size)
            try expectEqual(origin.x, -1300 + 8, "x")
            try expectEqual(origin.y, 800 - 348, "y")
            try expect(secondary.frame.contains(CGPoint(x: origin.x, y: origin.y)), "inside secondary screen")
        }

        suite.test("secondary screen on the right") {
            let secondary = ScreenGeometry(frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                           visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080))
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 1500, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen, secondary], size: size)
            try expectEqual(origin.x, 2000 + 8, "x")
            try expect(secondary.frame.contains(CGPoint(x: origin.x, y: origin.y)), "inside right screen")
        }

        suite.test("vertical clamp above Dock") {
            let visible = CGRect(x: 0, y: 40, width: 1440, height: 820)
            let docked = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                        visibleFrame: visible)
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 100, y: 450, width: 500, height: 440),
                mainScreenHeight: 900, screens: [docked], size: size)
            try expectGreaterThanOrEqual(origin.y, visible.minY, "y")
        }

        suite.test("moved panel gets a new position") {
            let first = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen], size: size)
            let moved = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 400, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectEqual(first.x, 608, "before")
            try expectEqual(moved.x, 908, "after")
        }

        suite.test("uses below when both sides are blocked") {
            // 面板很宽（左右都放不下），但下方有空间。
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 100, y: 50, width: 1300, height: 300),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectEqual(origin.x, 1400 - 320, "x")
            try expectEqual(origin.y, 550 - 348 - 8, "y")
        }

        suite.test("uses above when below is blocked") {
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 100, y: 450, width: 1300, height: 300),
                mainScreenHeight: 900, screens: [screen], size: size)
            try expectEqual(origin.x, 1400 - 320, "x")
            try expectEqual(origin.y, 450 + 8, "y")
        }

        suite.test("overlay never intersects the panel when space allows") {
            let panels = [
                CGRect(x: 100, y: 100, width: 500, height: 400),
                CGRect(x: 50, y: 200, width: 700, height: 300),
                CGRect(x: 900, y: 50, width: 400, height: 500)
            ]
            for axFrame in panels {
                let origin = OverlayPlacement.origin(
                    axPanelFrame: axFrame, mainScreenHeight: 900, screens: [screen], size: size)
                let overlay = CGRect(origin: origin, size: size)
                let cocoa = OverlayPlacement.cocoaFrame(fromAX: axFrame, mainScreenHeight: 900)
                try expect(!overlay.insetBy(dx: -OverlayPlacement.margin,
                                            dy: -OverlayPlacement.margin).intersects(cocoa),
                           "overlay \(overlay) overlaps panel \(cocoa)")
            }
        }

        suite.test("panel on a screen with negative origin keeps the overlay on that screen") {
            let secondary = ScreenGeometry(frame: CGRect(x: -1920, y: -200, width: 1920, height: 900),
                                           visibleFrame: CGRect(x: -1920, y: -200, width: 1920, height: 880))
            // AX 坐标同样带负号：面板在副屏中部。
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: -1500, y: -60, width: 600, height: 400),
                mainScreenHeight: 900, screens: [screen, secondary], size: size)
            let overlay = CGRect(origin: origin, size: size)
            try expectGreaterThanOrEqual(overlay.minX, secondary.visibleFrame.minX + OverlayPlacement.margin, "minX")
            try expectLessThanOrEqual(overlay.maxX, secondary.visibleFrame.maxX - OverlayPlacement.margin, "maxX")
            let cocoa = OverlayPlacement.cocoaFrame(fromAX: CGRect(x: -1500, y: -60, width: 600, height: 400),
                                                    mainScreenHeight: 900)
            try expect(!overlay.intersects(cocoa), "负坐标屏上也不能压住面板")
        }

        suite.test("screen smaller than the overlay keeps the origin at the visible corner") {
            let tiny = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 200, height: 150),
                                      visibleFrame: CGRect(x: 0, y: 0, width: 200, height: 150))
            let origin = OverlayPlacement.origin(
                axPanelFrame: CGRect(x: 20, y: 20, width: 160, height: 100),
                mainScreenHeight: 900, screens: [tiny], size: size)
            try expectEqual(origin.x, OverlayPlacement.margin, "放不下时应贴住可见区左下，不能跑到负坐标")
            try expectEqual(origin.y, OverlayPlacement.margin, "y")
        }

        // MARK: - 贴对话框横栏（bottom / top / auto / side）

        suite.test("bottom bar attaches to the panel bottom edge with no gap") {
            let bar = OverlayPlacement.barFrame(
                mode: .bottom,
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .bottom, "resolved")
            try expectEqual(bar.frame.minX, 100, "x = panel.minX")
            try expectEqual(bar.frame.width, 500, "宽 = panel.width")
            try expectEqual(bar.frame.height, 44, "高 44pt")
            try expectEqual(bar.frame.maxY, 400, "顶边贴 panel 底边（Cocoa y=400）")
        }

        suite.test("top bar attaches to the panel top edge with no gap") {
            let bar = OverlayPlacement.barFrame(
                mode: .top,
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .top, "resolved")
            try expectEqual(bar.frame.minX, 100, "x = panel.minX")
            try expectEqual(bar.frame.width, 500, "宽 = panel.width")
            try expectEqual(bar.frame.height, 44, "高 44pt")
            try expectEqual(bar.frame.minY, 800, "底边贴 panel 顶边（Cocoa y=800）")
        }

        suite.test("auto uses bottom when there is room") {
            let bar = OverlayPlacement.barFrame(
                mode: .auto,
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .bottom, "空间够 → 下")
        }

        suite.test("auto flips to top when the bottom is blocked") {
            // 面板贴住屏幕下缘，下方没有 44pt。
            let bar = OverlayPlacement.barFrame(
                mode: .auto,
                axPanelFrame: CGRect(x: 100, y: 650, width: 500, height: 250),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .top, "下方不足 → 上")
            try expectEqual(bar.frame.minY, 250, "底边贴 panel 顶边")
        }

        suite.test("auto falls back to the side when neither side fits") {
            let bar = OverlayPlacement.barFrame(
                mode: .auto,
                axPanelFrame: CGRect(x: 100, y: 20, width: 500, height: 860),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .side, "上下都不够 → side")
            try expectEqual(bar.frame.size, CGSize(width: 320, height: 348), "保持旧侧栏尺寸")
            let panel = OverlayPlacement.cocoaFrame(fromAX: CGRect(x: 100, y: 20, width: 500, height: 860),
                                                    mainScreenHeight: 900)
            try expect(!bar.frame.intersects(panel), "side 不得压住面板")
        }

        suite.test("explicit side keeps the legacy sidebar placement") {
            let bar = OverlayPlacement.barFrame(
                mode: .side,
                axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .side, "side")
            try expectEqual(bar.frame.origin.x, 608, "右侧 8pt 间距")
            try expectEqual(bar.frame.origin.y, 800 - 348, "顶对齐")
        }

        suite.test("explicit side never flips even when no bar space is left") {
            // 全屏高的面板：auto 会退回 side，但显式 side 也必须原样保留，不能变成横栏。
            let bar = OverlayPlacement.barFrame(
                mode: .side,
                axPanelFrame: CGRect(x: 100, y: 20, width: 500, height: 860),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.resolvedMode, .side, "显式 side 不许翻面")
            try expectEqual(bar.frame.size, CGSize(width: 320, height: 348), "旧侧栏尺寸")
        }

        suite.test("bar clamps into the visible frame of a secondary screen") {
            let secondary = ScreenGeometry(frame: CGRect(x: 1440, y: 0, width: 1920, height: 900),
                                           visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 900))
            let bar = OverlayPlacement.barFrame(
                mode: .bottom,
                axPanelFrame: CGRect(x: 1500, y: 100, width: 500, height: 400),
                mainScreenHeight: 900, screens: [screen, secondary])
            try expectEqual(bar.frame.minX, 1500, "在面板所在屏")
            try expectGreaterThanOrEqual(bar.frame.minX, secondary.visibleFrame.minX, "minX")
            try expectLessThanOrEqual(bar.frame.maxX, secondary.visibleFrame.maxX, "maxX")
            try expectGreaterThanOrEqual(bar.frame.minY, secondary.visibleFrame.minY, "minY")
        }

        suite.test("over-wide bar is limited to the screen width and centered on the panel") {
            // 面板比屏幕还宽：横栏宽度必须收到屏宽内，并尽量以面板中线居中。
            let bar = OverlayPlacement.barFrame(
                mode: .bottom,
                axPanelFrame: CGRect(x: -100, y: 100, width: 1600, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(bar.frame.width, 1440 - OverlayPlacement.margin * 2, "限制到屏幕宽 - 边距")
            try expectEqual(bar.frame.minX, OverlayPlacement.margin, "居中后夹到可见区左边")
            try expectEqual(bar.frame.maxX, screen.visibleFrame.maxX - OverlayPlacement.margin, "右边不越界")
        }

        suite.test("bar never overlaps the panel") {
            let panels = [
                CGRect(x: 100, y: 100, width: 500, height: 400),
                CGRect(x: 50, y: 650, width: 700, height: 250),
                CGRect(x: 900, y: 300, width: 400, height: 300)
            ]
            for axFrame in panels {
                for mode in [OverlayPlacementMode.auto, .bottom, .top] {
                    let bar = OverlayPlacement.barFrame(mode: mode, axPanelFrame: axFrame,
                                                        mainScreenHeight: 900, screens: [screen])
                    guard bar.resolvedMode != .side else { continue }
                    let panel = OverlayPlacement.cocoaFrame(fromAX: axFrame, mainScreenHeight: 900)
                    try expect(!bar.frame.intersects(panel),
                               "\(mode) bar \(bar.frame) overlaps \(panel)")
                }
            }
        }

        suite.test("overlayBarGap offsets the bar from the panel edge") {
            for gap in [CGFloat(0), 6, 16] {
                let bottom = OverlayPlacement.barFrame(
                    mode: .bottom,
                    axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                    mainScreenHeight: 900, screens: [screen], gap: gap)
                try expectEqual(bottom.resolvedMode, .bottom, "gap=\(gap) bottom")
                try expectEqual(bottom.frame.maxY, 400 - gap, "gap=\(gap) 顶边离面板 \(gap)pt")

                let top = OverlayPlacement.barFrame(
                    mode: .top,
                    axPanelFrame: CGRect(x: 100, y: 100, width: 500, height: 400),
                    mainScreenHeight: 900, screens: [screen], gap: gap)
                try expectEqual(top.resolvedMode, .top, "gap=\(gap) top")
                try expectEqual(top.frame.minY, 800 + gap, "gap=\(gap) 底边离面板 \(gap)pt")
            }
        }

        suite.test("auto flips to top when the requested gap makes the bottom not fit") {
            // 面板下缘只剩 60pt：44pt 横栏 + 8pt 间距放得下，+16pt 放不下 → 翻到上方。
            let ax = CGRect(x: 100, y: 600, width: 500, height: 240) // Cocoa 底边 y=60
            let gap8 = OverlayPlacement.barFrame(mode: .auto, axPanelFrame: ax,
                                                 mainScreenHeight: 900, screens: [screen], gap: 8)
            try expectEqual(gap8.resolvedMode, .bottom, "gap=8 仍然贴下")
            let gap16 = OverlayPlacement.barFrame(mode: .auto, axPanelFrame: ax,
                                                  mainScreenHeight: 900, screens: [screen], gap: 16)
            try expectEqual(gap16.resolvedMode, .top, "gap=16 下方放不下 → 上")
        }

        suite.test("gap keeps the bar inside the visible frame and off the panel") {
            let docked = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                        visibleFrame: CGRect(x: 0, y: 40, width: 1440, height: 860))
            // 面板底边 = Cocoa y=40（正好在 Dock 上沿），gap 16 的 bottom 放不下。
            let bar = OverlayPlacement.barFrame(
                mode: .bottom, axPanelFrame: CGRect(x: 100, y: 700, width: 500, height: 160),
                mainScreenHeight: 900, screens: [docked], gap: 16)
            try expect(bar.resolvedMode != .side, "仍然给出横栏结果")
            if bar.resolvedMode == .bottom {
                try expectGreaterThanOrEqual(bar.frame.minY, docked.visibleFrame.minY, "clamp 在可见区")
            } else {
                try expectGreaterThanOrEqual(bar.frame.minY, docked.visibleFrame.minY, "top 也在可见区")
            }
            let panel = OverlayPlacement.cocoaFrame(fromAX: CGRect(x: 100, y: 700, width: 500, height: 160),
                                                    mainScreenHeight: 900)
            try expect(!bar.frame.intersects(panel), "gap 变化后仍不得压住面板")
        }

        suite.test("bar follows panel resize in real time") {
            let wide = OverlayPlacement.barFrame(
                mode: .bottom,
                axPanelFrame: CGRect(x: 100, y: 100, width: 800, height: 400),
                mainScreenHeight: 900, screens: [screen])
            let narrow = OverlayPlacement.barFrame(
                mode: .bottom,
                axPanelFrame: CGRect(x: 100, y: 100, width: 400, height: 400),
                mainScreenHeight: 900, screens: [screen])
            try expectEqual(wide.frame.width, 800, "宽面板")
            try expectEqual(narrow.frame.width, 400, "窄面板")
            try expectEqual(wide.frame.maxY, 400, "始终贴底边")
            try expectEqual(narrow.frame.maxY, 400, "始终贴底边")
        }

        suite.test("maximized panel keeps the overlay clear of the Open/Cancel corner") {
            // 面板几乎占满屏幕；浮层不得盖住右下角按钮区（面板本身的子矩形）。
            let axFrame = CGRect(x: 6, y: 30, width: 1428, height: 860)
            let origin = OverlayPlacement.origin(
                axPanelFrame: axFrame, mainScreenHeight: 900, screens: [screen], size: size)
            let overlay = CGRect(origin: origin, size: size)
            let cocoa = OverlayPlacement.cocoaFrame(fromAX: axFrame, mainScreenHeight: 900)
            let buttonCorner = CGRect(x: cocoa.maxX - 140, y: cocoa.minY, width: 140, height: 44)
            try expect(!overlay.intersects(buttonCorner), "浮层 \(overlay) 盖住了按钮区 \(buttonCorner)")
            try expectGreaterThanOrEqual(overlay.minX, screen.visibleFrame.minX, "inside screen")
        }
    }
}
