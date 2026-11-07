import AppKit
import GoToFinderKit

/// 菜单栏图标：与应用图标（Dock 里那颗蓝色图标）同款字形 —— 白色文件夹 + 跳转箭头，
/// 只是菜单栏按惯例保持单色 template（深色菜单栏显示白色、浅色菜单栏自动反色）。
enum StatusItemGlyph {
    /// 排版基准尺寸；真正输出会按墨迹包围盒缩放到 18pt 高。
    static let referenceSize: CGFloat = 18

    static func image() -> NSImage? {
        let metrics = StatusItemGlyphMetrics(size: referenceSize)
        let ink = metrics.inkBounds
        guard ink.width > 0, ink.height > 0 else { return nil }

        // 文件夹字形在 18×18 画布里只占约一半高度，直接输出会和相邻系统图标差一圈。
        // 等比放大到「墨迹高 18pt」，画布宽度按字形原比例（约 22pt），不做拉伸。
        let target = StatusItemIconSizing.size(for: ink.size)
        let scale = target.height / ink.height
        let canvas = NSSize(width: ink.width * scale, height: target.height)
        let image = NSImage(size: canvas)
        image.lockFocus()
        defer { image.unlockFocus() }

        guard let context = NSGraphicsContext.current?.cgContext else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -ink.minX, y: -ink.minY)
        draw(metrics)

        image.isTemplate = true
        return image
    }

    private static func draw(_ metrics: StatusItemGlyphMetrics) {
        NSColor.black.setFill()

        // 标签页先画，主体后画，两者在顶部自然拼成文件夹轮廓。
        NSBezierPath(roundedRect: metrics.tab,
                     xRadius: metrics.cornerRadius, yRadius: metrics.cornerRadius).fill()
        NSBezierPath(roundedRect: metrics.body,
                     xRadius: metrics.cornerRadius, yRadius: metrics.cornerRadius).fill()

        // 箭头从文件夹里“挖空”，对应应用图标里那颗蓝色箭头占据的位置。
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setBlendMode(.clear)
        NSBezierPath(roundedRect: metrics.arrowShaft,
                     xRadius: metrics.arrowCornerRadius,
                     yRadius: metrics.arrowCornerRadius).fill()
        let head = NSBezierPath()
        head.move(to: metrics.arrowHead[0])
        head.line(to: metrics.arrowHead[1])
        head.line(to: metrics.arrowHead[2])
        head.close()
        head.fill()
        context.restoreGState()
    }
}
