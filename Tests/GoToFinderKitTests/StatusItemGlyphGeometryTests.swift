import Foundation
import GoToFinderKit

/// 菜单栏图标必须和应用图标是同一个形状，只是单色。
/// 几何比例全部来自 `Scripts/make_icon.swift`（应用图标的绘制脚本），
/// 这里锁住这些比例，避免菜单栏又画成“另一个符号”。
enum StatusItemGlyphGeometryTests {
    static func register(_ suite: TestSuite) {
        suite.test("the menu bar glyph reuses the app icon's folder proportions") {
            let size: CGFloat = 18
            let metrics = StatusItemGlyphMetrics(size: size, insetRatio: 0.03)
            let square = size * (1 - 0.03 * 2)

            try expectEqual(metrics.body.width, square * 0.66, accuracy: 1e-6, "文件夹宽度取圆角方块的 66%")
            try expectEqual(metrics.body.height, square * 0.40, accuracy: 1e-6, "文件夹高度取圆角方块的 40%")
            try expectEqual(metrics.body.minX, size * 0.03 + square * 0.17, accuracy: 1e-6, "文件夹左边距")
            try expectEqual(metrics.cornerRadius, square * 0.055, accuracy: 1e-6, "圆角与应用图标一致")

            // 标签页：宽度是主体的 46%，从主体顶部向上探出 0.13 × size。
            try expectEqual(metrics.tab.width, metrics.body.width * 0.46, accuracy: 1e-6, "标签页宽度")
            try expectEqual(metrics.tab.minX, metrics.body.minX, accuracy: 1e-6, "标签页与主体左边对齐")
            try expectEqual(metrics.tab.maxY, metrics.body.maxY + size * 0.13, accuracy: 1e-6, "标签页探出高度")
        }

        suite.test("the arrow keeps the app icon's shaft and head ratios") {
            let metrics = StatusItemGlyphMetrics(size: 18, insetRatio: 0.03)

            try expectEqual(metrics.arrowShaft.height, metrics.body.height * 0.20, accuracy: 1e-6, "箭杆高度")
            try expectEqual(metrics.arrowShaft.midY, metrics.body.minY + metrics.body.height * 0.48,
                            accuracy: 1e-6, "箭杆垂直位置")
            try expectEqual(metrics.arrowShaft.minX, metrics.body.midX - metrics.arrowShaft.width * 0.56,
                            accuracy: 1e-6, "箭杆水平位置")

            // 三角箭头：顶点在箭杆右侧，上下各 = body.height × 0.28。
            try expectEqual(metrics.arrowHead[1].x, metrics.arrowShaft.maxX + metrics.body.height * 0.44,
                            accuracy: 1e-6, "箭头顶点")
            try expectEqual(metrics.arrowHead[0].y, metrics.arrowShaft.midY + metrics.body.height * 0.28,
                            accuracy: 1e-6, "箭头上沿")
            try expectEqual(metrics.arrowHead[2].y, metrics.arrowShaft.midY - metrics.body.height * 0.28,
                            accuracy: 1e-6, "箭头下沿")
        }

        suite.test("the whole glyph stays inside the canvas") {
            let size: CGFloat = 18
            let metrics = StatusItemGlyphMetrics(size: size, insetRatio: 0.03)
            let rects = [metrics.body, metrics.tab, metrics.arrowShaft]

            for rect in rects {
                try expectGreaterThanOrEqual(rect.minX, 0, "左边不越界")
                try expectGreaterThanOrEqual(rect.minY, 0, "下边不越界")
                try expectLessThanOrEqual(rect.maxX, size, "右边不越界")
                try expectLessThanOrEqual(rect.maxY, size, "上边不越界")
            }
            for point in metrics.arrowHead {
                try expectGreaterThanOrEqual(point.x, 0, "箭头左边不越界")
                try expectLessThanOrEqual(point.x, size, "箭头右边不越界")
                try expectGreaterThanOrEqual(point.y, 0, "箭头下边不越界")
                try expectLessThanOrEqual(point.y, size, "箭头上边不越界")
            }
        }
    }
}
