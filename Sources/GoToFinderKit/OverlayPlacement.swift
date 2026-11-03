import Foundation
import CoreGraphics

/// 一块屏幕的 AppKit 几何（全局左下原点）。
public struct ScreenGeometry: Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(frame: CGRect, visibleFrame: CGRect) {
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// 纯几何计算：把浮层贴到 AX 面板外侧，且**永远不覆盖对话框**（尤其是底部按钮区）。
/// 候选顺序：右侧 → 左侧 → 下方 → 上方 → 屏幕内侧下缘（实在放不下时的兜底）。
/// AX 的全局坐标是“主屏左上角原点、y 向下”，这里先翻转到 AppKit 坐标再计算。
public enum OverlayPlacement {
    public static let gap: CGFloat = 8
    public static let margin: CGFloat = 4

    public static func cocoaFrame(fromAX axFrame: CGRect, mainScreenHeight: CGFloat) -> CGRect {
        CGRect(x: axFrame.minX,
               y: mainScreenHeight - axFrame.maxY,
               width: axFrame.width,
               height: axFrame.height)
    }

    public static func origin(axPanelFrame: CGRect,
                              mainScreenHeight: CGFloat,
                              screens: [ScreenGeometry],
                              size: CGSize) -> CGPoint {
        let cocoa = cocoaFrame(fromAX: axPanelFrame, mainScreenHeight: mainScreenHeight)
        let screen = screens.first { $0.frame.contains(CGPoint(x: cocoa.midX, y: cocoa.midY) )}
            ?? screens.first { $0.visibleFrame.intersects(cocoa) }
            ?? screens.first
        guard let screen else { return .zero }
        let visible = screen.visibleFrame

        for candidate in candidates(around: cocoa, visible: visible, size: size) {
            let rect = clamp(candidate, into: visible)
            // 与面板相交就尝试下一个候选；margin 保证至少留出一点视觉间距。
            if !rect.insetBy(dx: -margin, dy: -margin).intersects(cocoa) {
                return rect.origin
            }
        }

        // 屏幕放不下更大的浮层时，退到屏幕内侧下缘，至少保证不跑出可视区。
        let fallback = clamp(CGRect(x: visible.maxX - size.width - margin,
                                    y: visible.minY + margin,
                                    width: size.width, height: size.height),
                             into: visible)
        // 面板几乎占满屏幕时右下角必然相交，那里正是“打开/取消”按钮区；
        // 换到左下角，宁可压住文件列表也不能盖住按钮。
        if fallback.intersects(cocoa) {
            return clamp(CGRect(x: visible.minX + margin, y: visible.minY + margin,
                                width: size.width, height: size.height),
                         into: visible).origin
        }
        return fallback.origin
    }

    /// 按优先级生成候选矩形（AppKit 坐标，尚未夹取）。
    static func candidates(around panel: CGRect, visible: CGRect, size: CGSize) -> [CGRect] {
        let right = CGRect(x: panel.maxX + gap,
                           y: panel.maxY - size.height,
                           width: size.width, height: size.height)
        let left = CGRect(x: panel.minX - size.width - gap,
                          y: panel.maxY - size.height,
                          width: size.width, height: size.height)
        let below = CGRect(x: panel.maxX - size.width,
                           y: panel.minY - size.height - gap,
                           width: size.width, height: size.height)
        let above = CGRect(x: panel.maxX - size.width,
                           y: panel.maxY + gap,
                           width: size.width, height: size.height)
        let innerLowerEdge = CGRect(x: visible.maxX - size.width - margin,
                                    y: visible.minY + margin,
                                    width: size.width, height: size.height)
        return [right, left, below, above, innerLowerEdge]
    }

    private static func clamp(_ rect: CGRect, into visible: CGRect) -> CGRect {
        var x = rect.origin.x
        var y = rect.origin.y
        // 浮层比屏幕还宽/高时，max(min, min(x, max-size)) 会把原点推到可见区之外，
        // 因此直接贴住可见区的左下角。
        if rect.width + margin * 2 <= visible.width {
            x = max(visible.minX + margin, min(x, visible.maxX - rect.width - margin))
        } else {
            x = visible.minX + margin
        }
        if rect.height + margin * 2 <= visible.height {
            y = max(visible.minY + margin, min(y, visible.maxY - rect.height - margin))
        } else {
            y = visible.minY + margin
        }
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }
}
