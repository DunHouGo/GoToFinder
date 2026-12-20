import Foundation
import GoToFinderKit

/// 二次弹出面板的几何：方向、frame、与横栏/面板/屏幕边的关系、可见行数。
enum BarExpansionLayoutTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    static func register(_ suite: TestSuite) {
        suite.test("expands away from the panel (above when the panel is below)") {
            let bar = CGRect(x: 200, y: 300, width: 600, height: 40)
            let panel = CGRect(x: 200, y: 348, width: 600, height: 400)
            let result = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                   panelFrame: panel, gap: 8, rowCount: 8)
            try expectEqual(result.direction, .above)
            try expectEqual(result.frame.maxY, bar.minY - 8, accuracy: 0.01, "gap 参与位移")
            try expectEqual(result.frame.origin.x, bar.minX)
            try expectEqual(result.frame.width, bar.width, "宽度与横栏一致")
            try expectEqual(result.frame.minY >= screen.minY, true, "夹在屏幕内")
        }

        suite.test("flips above when there is no room below") {
            let bar = CGRect(x: 200, y: 820, width: 600, height: 40)
            let panel = CGRect(x: 200, y: 868, width: 600, height: 200)
            let result = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                   panelFrame: panel, gap: 8, rowCount: 8)
            try expectEqual(result.direction, .above)
            try expectEqual(result.frame.maxY, bar.minY - 8, accuracy: 0.01)
            try expectGreaterThanOrEqual(result.frame.minY, screen.minY)
        }

        suite.test("gap changes the offset without overlapping the panel") {
            let bar = CGRect(x: 200, y: 300, width: 600, height: 40)
            let panel = CGRect(x: 200, y: 348, width: 600, height: 400)
            let zero = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                 panelFrame: panel, gap: 0, rowCount: 6)
            let eight = BarExpansionLayout.layout(barFrame: bar, screenFrame: screen,
                                                  panelFrame: panel, gap: 8, rowCount: 6)
            try expectEqual(eight.frame.origin.y - zero.frame.origin.y, -8, accuracy: 0.01)
            try expectEqual(zero.frame.maxY <= panel.minY + 0.01, true)
        }

        suite.test("tiny screens shrink the result area instead of overlapping") {
            let tiny = CGRect(x: 0, y: 0, width: 800, height: 240)
            let bar = CGRect(x: 100, y: 40, width: 400, height: 36)
            let panel = CGRect(x: 100, y: 84, width: 400, height: 120)
            let result = BarExpansionLayout.layout(barFrame: bar, screenFrame: tiny,
                                                   panelFrame: panel, gap: 4, rowCount: 20)
            try expectLessThanOrEqual(result.frame.maxY, panel.minY - 4 + 0.01)
            try expectGreaterThanOrEqual(result.frame.minY, tiny.minY)
            try expectGreaterThanOrEqual(result.visibleRows, 1, "至少给一行可见")
        }

        suite.test("visible rows derive from the final height") {
            let result = BarExpansionLayout.layout(
                barFrame: CGRect(x: 0, y: 300, width: 600, height: 40),
                screenFrame: screen, panelFrame: CGRect(x: 0, y: 420, width: 600, height: 400),
                gap: 8, rowCount: 12)
            try expectEqual(result.visibleRows,
                            Int(floor((result.frame.height - BarExpansionLayout.headerHeight)
                                      / BarExpansionLayout.rowHeight)))
        }

        suite.test("multiple section headers are counted when sizing the panel") {
            let result = BarExpansionLayout.layout(
                barFrame: CGRect(x: 0, y: 300, width: 600, height: 40),
                screenFrame: screen, panelFrame: nil, gap: 8,
                rowCount: 4, sectionCount: 2)
            let needed = 2 * BarExpansionLayout.headerHeight
                + 4 * BarExpansionLayout.rowHeight
            try expectEqual(result.frame.height, needed, accuracy: 0.01,
                            "两段标题与四行都要放得下，不裁最后一行")
        }

        suite.test("too few rows shrink the panel within 200 to 280 points") {
            let one = BarExpansionLayout.layout(barFrame: CGRect(x: 0, y: 300, width: 600, height: 40),
                                                screenFrame: screen,
                                                panelFrame: CGRect(x: 0, y: 500, width: 600, height: 300),
                                                gap: 8, rowCount: 1)
            try expectGreaterThanOrEqual(one.frame.height, 200)
            try expectLessThanOrEqual(one.frame.height, 280)
            let many = BarExpansionLayout.layout(barFrame: CGRect(x: 0, y: 300, width: 600, height: 40),
                                                 screenFrame: screen,
                                                 panelFrame: CGRect(x: 0, y: 500, width: 600, height: 300),
                                                 gap: 8, rowCount: 30)
            try expectLessThanOrEqual(many.frame.height, 280)
        }

        suite.test("hit rects aggregate all reported rows and resolve clicked index") {
            let reported = [
                BarExpansionRowRect(index: 0, rect: CGRect(x: 0, y: 30, width: 400, height: 36)),
                BarExpansionRowRect(index: 1, rect: CGRect(x: 0, y: 66, width: 400, height: 36)),
                BarExpansionRowRect(index: 2, rect: CGRect(x: 0, y: 120, width: 400, height: 36)),
            ]
            let frames = BarExpansionHitRects.frames(from: reported, rowCount: 3)
            try expectEqual(frames.count, 3, "preserves every row frame without zeroing siblings")
            try expectEqual(frames[0], reported[0].rect, "row 0 preserved")
            try expectEqual(frames[1], reported[1].rect, "row 1 preserved")
            try expectEqual(BarExpansionHitRects.hitIndex(at: CGPoint(x: 20, y: 80), frames: frames), 1, "hits row 1")
            try expectNil(BarExpansionHitRects.hitIndex(at: CGPoint(x: 20, y: 10), frames: frames), "header misses")
        }

        suite.test("panelLocalFrame converts AX frame on vertically offset secondary screen") {
            // Main screen: 0..1440 x 0..900 (maxY = 900).
            // Secondary screen positioned to the right and shifted UP by 200pt in Cocoa coords:
            // Cocoa frame = (1440, 200, 1920, 1080) -> maxY = 1280.
            // AX coords have origin at main screen top-left (y downward):
            // Secondary screen top in AX = 900 - 1280 = -380.
            // A panel 100pt below the secondary screen's top has AX minY = -280.
            let secondary = CGRect(x: 1440, y: 200, width: 1920, height: 1080)
            let axPanel = CGRect(x: 1640, y: -280, width: 600, height: 400)
            let local = BarExpansionLayout.panelLocalFrame(axFrame: axPanel,
                                                           screenFrame: secondary,
                                                           mainScreenHeight: 900)
            try expectEqual(local.minX, 200, accuracy: 0.01, "x relative to secondary screen")
            try expectEqual(local.minY, 100, accuracy: 0.01, "y relative to secondary screen top, not main screen")
            try expectEqual(local.width, 600, accuracy: 0.01)
            try expectEqual(local.height, 400, accuracy: 0.01)
        }
    }
}
