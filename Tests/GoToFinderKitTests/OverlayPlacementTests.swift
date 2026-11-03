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
