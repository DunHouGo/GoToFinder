import Foundation
import GoToFinderKit

/// 菜单栏图标遵循 Apple 的状态项规范：画布必须是 18×18pt 正方形。
///
/// 但“画布 18pt”不等于“看起来和邻居一样大”。2026-11-08 在本机菜单栏截图
/// （2940×80px @2x）实测相邻系统图标（电池 / Wi‑Fi / 控制中心 / 勿扰）的墨迹高度
/// 为 26–27px，即 13–13.5pt；而旧实现用 SF Symbol 的边界框做 aspect-fit，
/// `folder.badge.gearshape` 的墨迹只有 21px = 10.5pt（画布的 58%），肉眼明显偏矮。
/// 因此缩放基准改为“墨迹高度对齐邻居的 27px”，并保证墨迹不越出正方形画布。
/// 注意绘制高度要标定到 14.5pt：SF Symbol 边界含抗锯齿边，按 13.5pt 绘制只能量到 25px。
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

        suite.test("ink height matches the measured system neighbors (27px @2x)") {
            // 实测基准：电池 / Wi‑Fi 26px、控制中心 / 勿扰 27px（@2x，luminance > 0.70）。
            try expectEqual(StatusItemIconSizing.neighborInkHeight, 13.5, accuracy: 1e-6,
                            "邻居墨迹实测上限为 13.5pt")

            // SF Symbol 的墨迹边界含约 1px 抗锯齿边：按 13.5pt 绘制，@2x 实测只有 25px；
            // 逐档实测 14.0pt→26px、14.25pt→27px、14.5pt→28px，取 14.25pt 与最高的邻居齐平
            // （勿扰 27px，电池/控制中心 26px）。这就是缩放基准，不是墨迹实测值本身。
            try expectEqual(StatusItemIconSizing.inkDrawHeight, 14.25, accuracy: 1e-6,
                            "绘制高度取标定后的 14.25pt，使 @2x 实测达到 27px")
            try expectGreaterThanOrEqual(StatusItemIconSizing.inkDrawHeight,
                                         StatusItemIconSizing.neighborInkHeight,
                                         "绘制高度不能低于邻居实测高度")
            try expectEqual(StatusItemIconSizing.minimumInkHeightRatio, 14.25 / 18.0,
                            accuracy: 1e-6, "墨迹高度至少是画布的 79%")

            // 实际选用的 folder / folder.fill：实测墨迹 14.5×12pt（宽高比 1.21）。
            let folder = StatusItemIconSizing.inkRect(forInk: CGSize(width: 14.5, height: 12))
            try expectEqual(folder.height, 14.25, accuracy: 0.01, "墨迹高度对齐邻居的 27px")
            try expectLessThanOrEqual(folder.width, 18, "不越出正方形画布")
            try expectEqual(folder.midX, 9, accuracy: 1e-6, "墨迹水平居中")
            try expectEqual(folder.midY, 9, accuracy: 1e-6, "墨迹垂直居中")
            try expectGreaterThanOrEqual(folder.height / StatusItemIconSizing.side, 0.79,
                                         "墨迹高度至少占画布 79%")

            // 旧符号 folder.badge.gearshape 实测墨迹 17.125×12.125pt（宽高比 1.41）。
            // 在 18pt 正方形内最多只有 12.74pt 高（画布 70.8%），达不到 14.25pt 的绘制基准。
            try expectEqual(StatusItemIconSizing.reachesNeighborInkHeight(
                                inkAspect: 17.125 / 12.125), false,
                            "1.41 的宽符号无法在正方形内达到邻居视觉高度，应换符号")
            try expectEqual(StatusItemIconSizing.reachesNeighborInkHeight(
                                inkAspect: 14.5 / 12), true,
                            "folder 的 1.21 宽高比可以")
            try expectEqual(StatusItemIconSizing.reachesNeighborInkHeight(
                                inkAspect: StatusItemPresentationPolicy.preferredSymbolInkAspect), true,
                            "菜单栏首选符号必须满足邻居高度规则")
        }

        suite.test("inkRect centers the ink and never overflows the square") {
            let wide = StatusItemIconSizing.inkRect(forInk: CGSize(width: 40, height: 10))
            try expectEqual(wide.width, 18, accuracy: 1e-6, "超宽墨迹贴住画布宽")
            try expectEqual(wide.height, 4.5, accuracy: 1e-6, "按 4:1 原比例")
            try expectEqual(wide.midX, 9, accuracy: 1e-6, "水平居中")
            try expectEqual(wide.midY, 9, accuracy: 1e-6, "垂直居中")
            try expectEqual(wide.width / wide.height, 4, accuracy: 1e-6, "不得单轴拉伸")

            let tall = StatusItemIconSizing.inkRect(forInk: CGSize(width: 10, height: 40))
            try expectEqual(tall.height, 14.25, accuracy: 1e-6, "高图仍以标定墨迹高度为准")
            try expectEqual(tall.width, 3.5625, accuracy: 1e-6, "宽图按 1:4 原比例")
            try expectEqual(tall.height / tall.width, 4, accuracy: 1e-6, "不得单轴拉伸")
        }

        suite.test("invalid images fall back to a square 18pt icon") {
            for invalid in [CGSize(width: 0, height: 0),
                            CGSize(width: -10, height: 10),
                            CGSize(width: 10, height: 0),
                            CGSize(width: CGFloat.nan, height: 10)] {
                try expectEqual(StatusItemIconSizing.size(for: invalid),
                                CGSize(width: 18, height: 18),
                                "无效尺寸回退成 18×18，不能让状态项塌成 0 宽")
                try expectEqual(StatusItemIconSizing.inkRect(forInk: invalid),
                                CGRect(x: 0, y: 0, width: 18, height: 18),
                                "无效尺寸的墨迹铺满画布")
            }
        }

        suite.test("the custom glyph's ink also reaches the neighbor height") {
            let metrics = StatusItemGlyphMetrics(size: StatusItemIconSizing.side)
            let ink = metrics.inkBounds
            let fitted = StatusItemIconSizing.inkRect(forInk: ink.size)

            try expectGreaterThanOrEqual(ink.width, ink.height, "文件夹字形横向比纵向宽")
            try expectEqual(fitted.height, 14.25, accuracy: 0.01, "备用字形同样对齐邻居")
            try expectLessThanOrEqual(fitted.width, 18, "不越出画布")
            try expectGreaterThanOrEqual(fitted.minY, 0, "不越出画布下边")
            try expectEqual(fitted.midX, 9, accuracy: 1e-6, "墨迹水平居中")
            try expectEqual(fitted.midY, 9, accuracy: 1e-6, "墨迹垂直居中")
            try expectEqual(fitted.width / fitted.height, ink.width / ink.height,
                            accuracy: 1e-6, "字形比例保持不变")
        }
    }
}
