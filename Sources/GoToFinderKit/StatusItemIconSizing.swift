import CoreGraphics

/// 菜单栏图标尺寸：画布遵循 Apple 状态项规范的 18×18pt 正方形，
/// 但缩放基准不是“把边界框塞进正方形”，而是“让墨迹高度和邻居系统图标一致”。
///
/// 2026-11-08 在本机菜单栏截图（2940×80px @2x）实测：电池 / Wi‑Fi / 控制中心 / 勿扰
/// 的墨迹高度为 26–27px，即 13–13.5pt；旧实现把 18×18 画布当成目标，
/// `folder.badge.gearshape` 实际只画出 10.5pt 高的墨迹，肉眼明显偏矮。
/// 标定后按 14.25pt 绘制，@2x 截图量到 27px，才真正和邻居齐平。
public enum StatusItemIconSizing {
    /// 画布边长：系统状态项图标的 18pt 惯例（菜单栏厚度 22pt，上下各留 2pt）。
    public static let side: CGFloat = 18
    /// 正方形画布。
    public static let square = CGSize(width: side, height: side)

    /// 相邻系统图标的墨迹高度实测值（26–27px @2x = 13–13.5pt）。
    public static let neighborInkHeight: CGFloat = 13.5
    /// 绘制高度标定值。
    ///
    /// SF Symbol 的墨迹边界带约 1px 抗锯齿边：按 13.5pt 绘制，@2x 截图量到 25px（12.5pt），
    /// 仍比邻居矮一截。逐档实测：14.0pt→26px、14.25pt→27px、14.5pt→28px；
    /// 取 14.25pt 与最高的邻居齐平（勿扰 27px，电池 / 控制中心 26px）。
    /// 缩放基准用这个值，而不是墨迹实测值本身。
    public static let inkDrawHeight: CGFloat = 14.25
    /// 墨迹高度至少占画布的 79%，避免“容器达标、肉眼还是小”。
    public static let minimumInkHeightRatio: CGFloat = inkDrawHeight / side

    /// 正方形内能达到邻居视觉高度的最大宽高比：18 / 14.25 ≈ 1.263。
    /// 比它更宽的符号只能缩到 18pt 宽，墨迹高度必然低于邻居，应换更方的符号。
    public static let maximumInkAspect: CGFloat = side / inkDrawHeight

    /// 任何源图都归一化到同一个正方形画布；源图比例只影响画布内部怎么画，不参与画布尺寸计算。
    public static func size(for original: CGSize) -> CGSize {
        square
    }

    /// 墨迹在正方形画布里的目标矩形：优先把墨迹高度拉到邻居实测值，
    /// 若这样会超出画布宽度，则改为贴住画布宽（此时高度按原比例缩短）。
    /// 无效尺寸（0、负数、NaN）直接铺满画布，保证状态项永远有内容。
    public static func inkRect(forInk ink: CGSize) -> CGRect {
        guard ink.width > 0, ink.height > 0,
              ink.width.isFinite, ink.height.isFinite else {
            return CGRect(origin: .zero, size: square)
        }
        let scale = min(inkDrawHeight / ink.height, side / ink.width)
        let width = ink.width * scale
        let height = ink.height * scale
        return CGRect(x: (side - width) / 2, y: (side - height) / 2,
                      width: width, height: height)
    }

    /// 给定墨迹宽高比，能否在正方形画布内达到邻居的墨迹高度。
    public static func reachesNeighborInkHeight(inkAspect: CGFloat) -> Bool {
        inkAspect > 0 && inkAspect.isFinite && inkAspect <= maximumInkAspect + 1e-6
    }
}
