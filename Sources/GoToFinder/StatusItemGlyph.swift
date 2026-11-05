import AppKit

/// 菜单栏图标：把应用图标里的“文件夹 + 跳转箭头”画成 18pt template 图。
/// 菜单栏仍保持单色（跟随深浅色自动反色），但轮廓与应用图标一致，不再出现两种完全不同的符号。
enum StatusItemGlyph {
    static let size: CGFloat = 18

    static func image() -> NSImage? {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor.black.setFill()

        // 文件夹主体 + 标签页，几何比例对齐 make_icon.swift 里的应用图标。
        let body = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 1.8, width: 14.8, height: 10.6),
                                xRadius: 2.2, yRadius: 2.2)
        body.fill()
        let tab = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 10.8, width: 7.0, height: 4.2),
                               xRadius: 1.8, yRadius: 1.8)
        tab.fill()

        // 箭头从文件夹里“挖空”，对应应用图标里的跳转箭头。
        if let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.setBlendMode(.clear)
            NSBezierPath(roundedRect: NSRect(x: 4.9, y: 7.3, width: 6.1, height: 2.2),
                         xRadius: 0.5, yRadius: 0.5).fill()
            let head = NSBezierPath()
            head.move(to: NSPoint(x: 10.9, y: 9.6))
            head.line(to: NSPoint(x: 13.9, y: 8.4))
            head.line(to: NSPoint(x: 10.9, y: 7.2))
            head.close()
            head.fill()
            context.restoreGState()
        }

        image.isTemplate = true
        return image
    }
}
