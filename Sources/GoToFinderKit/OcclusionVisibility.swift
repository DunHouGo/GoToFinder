import Foundation

/// `CGWindowListCopyWindowInfo` 的一行（前 → 后）。纯值类型，便于按遮挡关系做单测。
public struct WindowSnapshot: Equatable, Sendable {
    public let pid: pid_t
    public let ownerName: String
    public let layer: Int
    public let frame: CGRect
    /// 窗口整体 alpha；0 表示不可见（有些 App 会留透明占位窗口）。
    public let alpha: Double
    /// 窗口编号（CGWindowID）。用于把浮层排在面板正上方，也用于窗口列表里的顺序比较。
    public let windowNumber: Int

    public init(pid: pid_t, ownerName: String, layer: Int, frame: CGRect,
                alpha: Double = 1, windowNumber: Int = 0) {
        self.pid = pid
        self.ownerName = ownerName
        self.layer = layer
        self.frame = frame
        self.alpha = alpha
        self.windowNumber = windowNumber
    }
}

public enum OverlayVisibilityDecision: Equatable, Sendable {
    public enum HideReason: Equatable, Sendable {
        case panelGone
        case panelMinimized
        case panelOffScreen

        /// 只有面板真正关闭才允许清空自动跳转门控；切 Space / 最小化恢复不能重新自动跳转。
        public var shouldResetAutoJumpGate: Bool {
            self == .panelGone
        }
    }

    case keep
    case hide(reason: HideReason)

    public var keepsOverlay: Bool {
        if case .keep = self { return true }
        return false
    }

    public var reasonText: String {
        switch self {
        case .keep: return "keep"
        case .hide(let reason):
            switch reason {
            case .panelGone: return "hide/panelGone"
            case .panelMinimized: return "hide/panelMinimized"
            case .panelOffScreen: return "hide/panelOffScreen"
            }
        }
    }
}

/// 浮层是否还应该存在：只看面板本身，不看它被谁盖住。
///
/// 遮挡不再是 hide 条件。浮层层级跟随面板窗口，别的 App 的窗口盖住面板时，
/// 浮层应该和面板一起被盖住；用户切回面板时，两者一起回来。
/// 只有面板消失 / 最小化 / 离开屏幕才 hide。
public enum OverlayVisibilityPolicy {
    /// 判定口径变化后需要持续这么久才执行，避免切换瞬间闪烁。
    public static let debounce: TimeInterval = 0.3

    public static func decide(panelFrame: CGRect, panelPID: pid_t, overlayPID: pid_t,
                              windows: [WindowSnapshot],
                              panelOnScreen: Bool = true) -> OverlayVisibilityDecision {
        guard panelOnScreen,
              windows.contains(where: { $0.pid == panelPID && panelsMatch($0.frame, panelFrame) })
        else { return .hide(reason: .panelGone) }
        return .keep
    }

    public static func panelsMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 2 && abs(lhs.minY - rhs.minY) <= 2
            && abs(lhs.width - rhs.width) <= 2 && abs(lhs.height - rhs.height) <= 2
    }
}
