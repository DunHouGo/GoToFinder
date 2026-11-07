import Foundation
import GoToFinderKit

/// 菜单栏图标尺寸：系统状态项惯例是 18pt 高，宽度必须等比，不能拉伸。
/// 这里先锁住“按高度算宽度 / 上限 / 无效输入回退”三条纯逻辑。
enum StatusItemIconSizingTests {
    static func register(_ suite: TestSuite) {
        suite.test("target height drives a proportional width") {
            let wide = StatusItemIconSizing.size(for: CGSize(width: 20, height: 15))
            try expectEqual(wide.height, 18, accuracy: 1e-6, "图标高度统一到 18pt")
            try expectEqual(wide.width, 24, accuracy: 1e-6, "20×15 等比换算成 24×18")

            let square = StatusItemIconSizing.size(for: CGSize(width: 10, height: 10))
            try expectEqual(square, CGSize(width: 18, height: 18), "方形图标保持方形")
            try expectEqual(StatusItemIconSizing.size(for: CGSize(width: 18, height: 18)),
                            CGSize(width: 18, height: 18), "已经是 18pt 的不再变化")
        }

        suite.test("pathological aspect ratios are capped without stretching") {
            let wide = StatusItemIconSizing.size(for: CGSize(width: 60, height: 10))
            try expectLessThanOrEqual(wide.width, StatusItemIconSizing.maxWidth,
                                      "超宽图标宽度不得超过上限")
            try expectEqual(wide.width / wide.height, 6, accuracy: 1e-6,
                            "上限只缩小整体，不改变宽高比")
        }

        suite.test("invalid images fall back to a square 18pt icon") {
            for invalid in [CGSize(width: 0, height: 0),
                            CGSize(width: -10, height: 10),
                            CGSize(width: 10, height: 0),
                            CGSize(width: CGFloat.nan, height: 10)] {
                try expectEqual(StatusItemIconSizing.size(for: invalid),
                                CGSize(width: 18, height: 18),
                                "无效尺寸回退成 18×18，不能让状态项塌成 0 宽")
            }
        }

        suite.test("the glyph's ink box is the real visual size, not the canvas") {
            let metrics = StatusItemGlyphMetrics(size: 18)
            let ink = metrics.inkBounds

            try expectLessThanOrEqual(ink.maxX, 18, "墨迹不越出画布右边")
            try expectGreaterThanOrEqual(ink.minY, 0, "墨迹不越出画布下边")
            // 18×18 画布里的文件夹+标签页只占约一半高度，这正是它看起来比系统图标小的原因。
            try expectGreaterThanOrEqual(ink.height, 8.5, "墨迹高度不应塌成一条线")
            try expectLessThanOrEqual(ink.height, 18, "墨迹高度不超过画布")

            let target = StatusItemIconSizing.size(for: ink.size)
            try expectEqual(target.height, 18, accuracy: 1e-6, "墨迹整体缩放到 18pt 高")
            try expectGreaterThanOrEqual(target.width, target.height,
                                         "文件夹字形横向比纵向宽，不能压成细条")
        }
    }
}
