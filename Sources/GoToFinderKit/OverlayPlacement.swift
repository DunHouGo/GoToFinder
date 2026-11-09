import Foundation
import CoreGraphics

/// 浮层相对文件对话框的位置。`auto` 优先贴底，空间不足自动翻到上方，再不够退回旧侧栏。
/// 持久化 rawValue；`defaultValue` 是未设置时的默认。
public enum OverlayPlacementMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case bottom
    case top
    case side

    public var id: String { rawValue }

    /// 只有横栏形态（auto/bottom/top）会用到“与面板的间距”；侧栏形态忽略该值。
    public var usesDialogGap: Bool { self != .side }

    public static let defaultValue: OverlayPlacementMode = .auto
}

/// 解析后的横栏几何：`frame` 已 clamp 到面板所在屏；`resolvedMode == .side` 时
/// `frame` 是旧侧栏浮层的位置和尺寸，调用方按旧布局渲染。
public struct OverlayBarPlacement: Equatable, Sendable {
    public let frame: CGRect
    public let resolvedMode: OverlayPlacementMode

    public init(frame: CGRect, resolvedMode: OverlayPlacementMode) {
        self.frame = frame
        self.resolvedMode = resolvedMode
    }
}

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
    /// 横栏与文件对话框之间的固定间距。用户不可调，旧版 `overlayBarGap` 键被忽略。
    public static let dialogGap: Int = 6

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

    // MARK: - 贴对话框横栏

    /// 横栏固定高度（与截图里的 jump bar 一致）。
    public static let barHeight: CGFloat = 44
    /// 侧栏模式的旧浮层尺寸；横栏放不下时原样沿用。
    public static let sideSize = CGSize(width: 320, height: 348)

    /// 横栏几何规则：
    /// - `.bottom` 顶边贴 panel 底边、`.top` 底边贴 panel 顶边，间距 0、宽 = panel 宽；
    /// - `.auto` 下方够用就贴下，否则贴上；上下都不够退回 `.side`；
    /// - 一律 clamp 到 panel 所在屏的 `visibleFrame`，过宽时收到屏宽内并以 panel 中线居中；
    /// - 横栏与 panel 绝不重叠（显式 mode 放不下时翻到另一侧，再不行退回 side）。
    public static func barFrame(mode: OverlayPlacementMode,
                                axPanelFrame: CGRect,
                                mainScreenHeight: CGFloat,
                                screens: [ScreenGeometry],
                                gap: CGFloat = 0) -> OverlayBarPlacement {
        let gap = max(gap, 0)
        let cocoa = cocoaFrame(fromAX: axPanelFrame, mainScreenHeight: mainScreenHeight)
        let screen = screens.first { $0.frame.contains(CGPoint(x: cocoa.midX, y: cocoa.midY)) }
            ?? screens.first { $0.visibleFrame.intersects(cocoa) }
            ?? screens.first
        guard let screen else {
            return OverlayBarPlacement(frame: CGRect(origin: .zero, size: sideSize),
                                       resolvedMode: .side)
        }
        let visible = screen.visibleFrame
        let fitsBottom = cocoa.minY - barHeight - gap >= visible.minY + margin
        let fitsTop = cocoa.maxY + gap + barHeight <= visible.maxY - margin

        let resolved: OverlayPlacementMode
        switch mode {
        case .side:
            resolved = .side
        case .auto, .bottom:
            if fitsBottom { resolved = .bottom }
            else if fitsTop { resolved = .top }
            else { resolved = .side }
        case .top:
            if fitsTop { resolved = .top }
            else if fitsBottom { resolved = .bottom }
            else { resolved = .side }
        }

        guard resolved != .side else {
            let origin = origin(axPanelFrame: axPanelFrame, mainScreenHeight: mainScreenHeight,
                                screens: screens, size: sideSize)
            return OverlayBarPlacement(frame: CGRect(origin: origin, size: sideSize),
                                       resolvedMode: .side)
        }

        // 过宽时限制到屏幕可见宽，再以 panel 中线居中并夹进可见区。
        let width = min(cocoa.width, visible.width - margin * 2)
        let x = max(visible.minX + margin,
                    min(cocoa.midX - width / 2, visible.maxX - width - margin))
        let y = resolved == .bottom ? cocoa.minY - barHeight - gap : cocoa.maxY + gap
        return OverlayBarPlacement(frame: CGRect(x: x, y: y, width: width, height: barHeight),
                                   resolvedMode: resolved)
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
