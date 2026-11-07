import Foundation

/// 菜单栏图标的几何：与应用图标（`Scripts/make_icon.swift`）使用同一套比例，
/// 保证两处是同一个形状 —— 菜单栏版本只是单色（template）。
public struct StatusItemGlyphMetrics: Equatable, Sendable {
    /// 文件夹主体。
    public let body: CGRect
    /// 文件夹标签页（从主体顶部向上探出）。
    public let tab: CGRect
    /// 挖空的跳转箭杆。
    public let arrowShaft: CGRect
    /// 挖空的三角箭头三点：上沿、顶点、下沿。
    public let arrowHead: [CGPoint]
    public let cornerRadius: CGFloat
    public let arrowCornerRadius: CGFloat

    /// 真正有墨迹的包围盒（文件夹主体 + 标签页 + 箭头）。
    /// 画布是正方形，但字形只占其中一部分高度；菜单栏要按这份“实际视觉尺寸”缩放，
    /// 否则 18pt 画布里的图标看起来只有系统图标的一半高。
    public var inkBounds: CGRect {
        var bounds = body.union(tab).union(arrowShaft)
        for point in arrowHead {
            bounds = bounds.union(CGRect(x: point.x, y: point.y, width: 0, height: 0))
        }
        return bounds
    }

    /// - Parameters:
    ///   - size: 画布边长（菜单栏用 18pt）。
    ///   - insetRatio: 圆角方块相对画布的内缩。应用图标是 0.085（图标留白）；
    ///     菜单栏图标需要撑满一点，默认 0.03，但内部比例保持不变。
    public init(size: CGFloat, insetRatio: CGFloat = 0.03) {
        let square = CGRect(x: size * insetRatio, y: size * insetRatio,
                            width: size * (1 - insetRatio * 2),
                            height: size * (1 - insetRatio * 2))
        let corner = square.width * 0.055

        // 与应用图标逐项对齐：0.17 左边距、0.66 宽、0.40 高、0.27 底边距。
        let folderX = square.minX + square.width * 0.17
        let folderW = square.width * 0.66
        let folderH = square.height * 0.40
        let folderY = square.minY + square.height * 0.27
        self.cornerRadius = corner
        self.body = CGRect(x: folderX, y: folderY, width: folderW, height: folderH)

        let tabWidth = folderW * 0.46
        let tabTop = folderY + folderH + size * 0.13
        self.tab = CGRect(x: folderX, y: folderY + folderH - corner,
                          width: tabWidth, height: tabTop - (folderY + folderH - corner))

        // 箭头：0.44 杆宽、0.20 杆高，三角 0.44 × 0.56，整体向左偏 0.56 杆宽。
        let centerY = folderY + folderH * 0.48
        let shaftW = folderW * 0.44
        let shaftH = folderH * 0.20
        let shaftX = square.midX - shaftW * 0.56
        self.arrowShaft = CGRect(x: shaftX, y: centerY - shaftH / 2, width: shaftW, height: shaftH)
        self.arrowCornerRadius = shaftH * 0.22

        let headW = folderH * 0.44
        let headH = folderH * 0.56
        self.arrowHead = [
            CGPoint(x: shaftX + shaftW, y: centerY + headH / 2),
            CGPoint(x: shaftX + shaftW + headW, y: centerY),
            CGPoint(x: shaftX + shaftW, y: centerY - headH / 2),
        ]
    }
}
