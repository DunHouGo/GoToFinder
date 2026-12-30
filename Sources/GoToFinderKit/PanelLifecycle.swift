import Foundation
import ApplicationServices

/// AX 通知 → 浮层行为。纯函数，便于单测；PanelMonitor 只负责把通知送进来。
public enum PanelNotificationAction: Equatable, Sendable {
    case hide
    case refreshFrame
    case reevaluate
}

public enum PanelNotificationRouter {
    public static func action(for name: String) -> PanelNotificationAction? {
        if name == (kAXUIElementDestroyedNotification as String) { return .hide }
        if name == (kAXWindowMiniaturizedNotification as String) { return .hide }
        if name == (kAXApplicationHiddenNotification as String) { return .hide }
        if name == (kAXApplicationDeactivatedNotification as String) { return .hide }
        if name == (kAXWindowMovedNotification as String) { return .refreshFrame }
        if name == (kAXWindowResizedNotification as String) { return .refreshFrame }
        if name == (kAXWindowCreatedNotification as String) { return .reevaluate }
        if name == (kAXSheetCreatedNotification as String) { return .reevaluate }
        if name == (kAXApplicationActivatedNotification as String) { return .reevaluate }
        return nil
    }
}

/// “应用失活”不等于“面板消失”：浮层跟着面板是否存在，而不是跟着 App 的激活状态。
///
/// 这条规则是回归防线：Finder / 别的 App 的 applicationDeactivated 通知如果被误判成
/// “面板关闭”，浮层会在出现的下一秒被自己隐藏掉。
public enum PanelHidePolicy {
    public static func shouldClose(notification name: String, sameElement: Bool,
                                   panelAlive: Bool, panelOnScreen: Bool) -> Bool {
        // 窗口级销毁 / 最小化：面板本身真的没了。
        if sameElement { return true }
        // App 被隐藏（⌘H）时面板也随之不可见。
        if name == (kAXApplicationHiddenNotification as String) { return true }
        // App 只是失活：只要面板元素还在屏幕上，就不能隐藏浮层。
        if name == (kAXApplicationDeactivatedNotification as String) {
            return !(panelAlive && panelOnScreen)
        }
        return true
    }
}

/// 面板元素的一次存活探测。目标 App 忙着加载目录时 AX 读取会超时（`cannotComplete`），
/// 面板其实还在屏幕上；当成关闭会让浮层先隐藏再重建（闪烁），并作废在途的跳转。
public enum PanelProbe: Equatable, Sendable {
    case present(CGRect)
    case busy
    case gone

    /// `frame` 只在角色读取成功后才调用：面板忙时每多读一次就多阻塞一个超时周期。
    public static func evaluate(role: AXError, frame: () -> (AXError, CGRect?)) -> PanelProbe {
        if role == .cannotComplete { return .busy }
        guard role == .success else { return .gone }
        let (code, rect) = frame()
        if code == .cannotComplete { return .busy }
        guard code == .success, let rect, rect.width > 1 else { return .gone }
        return .present(rect)
    }
}

/// 保证同一时间只有一个浮层对应一个面板：新面板出现即替换旧面板，关闭只认当前面板。
public struct ActivePanelTracker: Sendable {
    public enum Decision: Equatable, Sendable {
        case show
        case replace
        case ignore
    }

    public private(set) var current: PanelInfo?

    public init() {}

    public mutating func appeared(_ panel: PanelInfo) -> Decision {
        // 用不含 frame 的 identity 判断：窗口移动/缩放不是“换了面板”。
        if let current, current.identity == panel.identity {
            return .ignore
        }
        let decision: Decision = current == nil ? .show : .replace
        current = panel
        return decision
    }

    /// 返回 false 表示这条更新属于已经过期的面板，应被忽略。
    public mutating func updated(_ panel: PanelInfo) -> Bool {
        guard let current, current.pid == panel.pid, current.identity == panel.identity else {
            return false
        }
        self.current = panel
        return true
    }

    /// 只有当前面板的关闭才需要隐藏浮层。
    @discardableResult
    public mutating func closed(pid: pid_t) -> Bool {
        guard let current, current.pid == pid else { return false }
        self.current = nil
        return true
    }

    /// 无差别结束当前正在跟踪的面板（用于 z 序监控发现面板最小化/跨 Space/消失），
    /// 返回被清理面板的 pid 供调用方同步回收监听与门控状态。
    @discardableResult
    public mutating func closedCurrent() -> pid_t? {
        guard let current else { return nil }
        self.current = nil
        return current.pid
    }
}
