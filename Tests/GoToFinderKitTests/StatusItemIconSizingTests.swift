import Foundation
import GoToFinderKit

/// 菜单栏图标遵循 Apple 的状态项规范：画布必须是 18×18pt 正方形。
/// 不同比例的源图只能在正方形内等比 aspect-fit（居中、不拉伸、不裁切），
/// 不允许反过来把画布改成源图比例。
enum StatusItemIconSizingTests {
    static func register(_ suite: TestSuite) {
        suite.test("every source image normalizes to an 18pt square canvas") {
            let sources = [CGSize(width: 20, height: 15),
                           CGSize(width: 40, height: 10),
                           CGSize(width: 10, height: 40),
                           CGSize(width: 18, height: 18)]
            for source in sources {
                let size = StatusItemIconSizing.size(for: source)
                try expectEqual(size.width, 18, accuracy: 1e-6, "画布宽度固定 18pt")
                try expectEqual(size.height, 18, accuracy: 1e-6, "画布高度固定 18pt")
                try expectEqual(size.width, size.height, accuracy: 1e-6,
                                "画布必须是正方形，不能跟随源图比例")
            }
        }

        suite.test("aspect-fit keeps the source ratio inside the square") {
            let wide = StatusItemIconSizing.fittedRect(for: CGSize(width: 40, height: 10))
            try expectEqual(wide.width, 18, accuracy: 1e-6, "宽图贴住画布宽")
            try expectEqual(wide.height, 4.5, accuracy: 1e-6, "高图按 4:1 原比例")
            try expectEqual(wide.midX, 9, accuracy: 1e-6, "水平居中")
            try expectEqual(wide.midY, 9, accuracy: 1e-6, "垂直居中")
            try expectEqual(wide.width / wide.height, 4, accuracy: 1e-6, "不得单轴拉伸")

            let tall = StatusItemIconSizing.fittedRect(for: CGSize(width: 10, height: 40))
            try expectEqual(tall.height, 18, accuracy: 1e-6, "高图贴住画布高")
            try expectEqual(tall.width, 4.5, accuracy: 1e-6, "宽图按 1:4 原比例")
            try expectEqual(tall.height / tall.width, 4, accuracy: 1e-6, "不得单轴拉伸")

            let square = StatusItemIconSizing.fittedRect(for: CGSize(width: 18, height: 18))
            try expectEqual(square, CGRect(x: 0, y: 0, width: 18, height: 18), "方形源图铺满画布")
        }

        suite.test("invalid images fall back to a square 18pt icon") {
            for invalid in [CGSize(width: 0, height: 0),
                            CGSize(width: -10, height: 10),
                            CGSize(width: 10, height: 0),
                            CGSize(width: CGFloat.nan, height: 10)] {
                try expectEqual(StatusItemIconSizing.size(for: invalid),
                                CGSize(width: 18, height: 18),
                                "无效尺寸回退成 18×18，不能让状态项塌成 0 宽")
                try expectEqual(StatusItemIconSizing.fittedRect(for: invalid),
                                CGRect(x: 0, y: 0, width: 18, height: 18),
                                "无效尺寸的墨迹铺满画布")
            }
        }

        suite.test("the glyph's ink is centered and fills the square without overflow") {
            let metrics = StatusItemGlyphMetrics(size: StatusItemIconSizing.side)
            let ink = metrics.inkBounds
            let fitted = StatusItemIconSizing.fittedRect(for: ink.size)

            try expectGreaterThanOrEqual(ink.width, ink.height, "文件夹字形横向比纵向宽")
            try expectEqual(fitted.width, 18, accuracy: 1e-6, "宽边铺满 18pt")
            try expectLessThanOrEqual(fitted.height, 18, "不越出画布上边")
            try expectGreaterThanOrEqual(fitted.minY, 0, "不越出画布下边")
            try expectEqual(fitted.midX, 9, accuracy: 1e-6, "墨迹水平居中")
            try expectEqual(fitted.midY, 9, accuracy: 1e-6, "墨迹垂直居中")
            try expectEqual(fitted.width / fitted.height, ink.width / ink.height,
                            accuracy: 1e-6, "字形比例保持不变")
        }
    }
}
