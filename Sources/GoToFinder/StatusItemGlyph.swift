import AppKit
import GoToFinderKit

/// 菜单栏图标：与应用图标（Dock 里那颗蓝色图标）同款字形 —— 白色文件夹 + 跳转箭头，
/// 只是菜单栏按惯例保持单色 template（深色菜单栏显示白色、浅色菜单栏自动反色）。
enum StatusItemGlyph {
    static func image() -> NSImage? {
        let metrics = StatusItemGlyphMetrics(size: StatusItemIconSizing.side)
        let ink = metrics.inkBounds
        guard ink.width > 0, ink.height > 0 else { return nil }

        // 画布固定 18×18；字形墨迹按“标定绘制高度 14.25pt”缩放并居中，不拉伸。
        let fitted = StatusItemIconSizing.inkRect(forInk: ink.size)
        let scale = fitted.width / ink.width

        let image = NSImage(size: StatusItemIconSizing.square)
        image.lockFocus()
        defer { image.unlockFocus() }

        guard let context = NSGraphicsContext.current?.cgContext else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: fitted.minX / scale - ink.minX,
                            y: fitted.minY / scale - ink.minY)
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

// MARK: - SF Symbol 版本

/// SF Symbol 作为菜单栏图标：符号自带上下留白，直接 aspect-fit 边界框会把
/// 留白也缩进去（`folder.badge.gearshape` 的墨迹只剩 10.5pt）。
/// 这里先把符号渲染到离屏位图、量出真实墨迹包围盒，再把这段墨迹按
/// `StatusItemIconSizing.inkRect` 的目标尺寸画进 18×18 画布。
enum StatusItemSymbolIcon {
    static func image(named name: String) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: "GoToFinder")
                ?? NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "GoToFinder")
        else { return nil }
        guard let ink = inkRect(in: symbol) else { return nil }
        let target = StatusItemIconSizing.inkRect(forInk: ink.size)

        let image = NSImage(size: StatusItemIconSizing.square)
        image.lockFocus()
        defer { image.unlockFocus() }
        NSColor.black.set()
        symbol.draw(in: target, from: ink, operation: .sourceOver, fraction: 1)
        image.isTemplate = true
        return image
    }

    /// 以 `symbol.size` 为坐标把符号渲染到 8× 位图，返回墨迹包围盒
    /// （单位 pt，`NSImage.draw(from:)` 使用的左下原点）。
    private static func inkRect(in symbol: NSImage) -> CGRect? {
        let scale: CGFloat = 8
        let width = Int((symbol.size.width * scale).rounded())
        let height = Int((symbol.size.height * scale).rounded())
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // 必须先设逻辑尺寸再建上下文：否则上下文按像素尺寸建立，符号只画 1/8 大。
        rep.size = symbol.size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.clear(CGRect(origin: .zero, size: symbol.size))
        NSColor.black.set()
        symbol.draw(in: CGRect(origin: .zero, size: symbol.size))
        NSGraphicsContext.restoreGraphicsState()

        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                guard let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.1 else { continue }
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0, maxY >= 0 else { return nil }

        let inkWidth = CGFloat(maxX - minX + 1) / scale
        let inkHeight = CGFloat(maxY - minY + 1) / scale
        // 位图行从上往下，`NSImage.draw(from:)` 用左下原点，这里换算一次。
        let top = CGFloat(minY) / scale
        return CGRect(x: CGFloat(minX) / scale,
                      y: symbol.size.height - top - inkHeight,
                      width: inkWidth, height: inkHeight)
    }
}
