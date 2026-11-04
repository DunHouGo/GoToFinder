import Foundation

/// `CGWindowListCopyWindowInfo` 的一行（前 → 后）。纯值类型，便于按遮挡关系做单测。
public struct WindowSnapshot: Equatable, Sendable {
    public let pid: pid_t
    public let ownerName: String
    public let layer: Int
    public let frame: CGRect
    /// 窗口整体 alpha；0 表示不可见（有些 App 会留透明占位窗口）。
    public let alpha: Double

    public init(pid: pid_t, ownerName: String, layer: Int, frame: CGRect, alpha: Double = 1) {
        self.pid = pid
        self.ownerName = ownerName
        self.layer = layer
        self.frame = frame
        self.alpha = alpha
    }
}

public enum OverlayVisibilityDecision: Equatable, Sendable {
    public enum HideReason: Equatable, Sendable {
        case panelGone
        case occluded(owner: String, layer: Int)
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
            case .occluded(let owner, let layer):
                return "occluded by \(owner) layer=\(layer)"
            }
        }
    }
}

/// 浮层可见性：按“面板是否被前方窗口挡住”判定，而不是按 App 是否失活。
///
/// - 面板失活但仍可见、前方没有其它窗口 → keep（点回 Finder 挑目录时浮层不消失）。
/// - 前方窗口的矩形覆盖面板中心 → hide（用户已经切到别的窗口/全屏 App）。
/// - 浮层自己的窗口永远不算遮挡；面板之后的窗口（在面板后面）也不算。
public enum OverlayVisibilityPolicy {
    /// 判定口径变化后需要 `OcclusionMonitor` 持续这么久才能执行，避免切换瞬间闪烁。
    public static let debounce: TimeInterval = 0.3
    /// 只把普通 App 窗口层级（normal/floating/modal）当作遮挡。
    /// Dock(20)、菜单栏(24)、状态项(25) 以及 WPS 这类 max-level 辅助窗口的
    /// CGWindow bounds 往往是整屏但内容透明，按 frame 判定会永久误判。
    public static let maxOccluderLayer = 8
    /// 低于该 alpha 视为不可见窗口。
    public static let minOccluderAlpha = 0.05

    public static func decide(panelFrame: CGRect, panelPID: pid_t, overlayPID: pid_t,
                              windows: [WindowSnapshot],
                              panelOnScreen: Bool = true) -> OverlayVisibilityDecision {
        guard panelOnScreen,
              let panelIndex = windows.firstIndex(where: {
                  $0.pid == panelPID && panelsMatch($0.frame, panelFrame)
              })
        else { return .hide(reason: .panelGone) }

        let center = CGPoint(x: panelFrame.midX, y: panelFrame.midY)
        for window in windows[..<panelIndex] {
            // 浮层自己的窗口、面板所属 App 的窗口都不算遮挡。
            guard window.pid != overlayPID, window.pid != panelPID else { continue }
            guard window.alpha >= minOccluderAlpha else { continue }
            guard window.layer <= maxOccluderLayer else { continue }
            if window.frame.contains(center) {
                return .hide(reason: .occluded(owner: window.ownerName, layer: window.layer))
            }
        }
        return .keep
    }

    private static func panelsMatch(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 2 && abs(lhs.minY - rhs.minY) <= 2
            && abs(lhs.width - rhs.width) <= 2 && abs(lhs.height - rhs.height) <= 2
    }
}
