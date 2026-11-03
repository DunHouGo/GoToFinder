import Foundation

/// 运行时可读取的两项权限。任何一项缺失都会让合成按键链路不可用。
public struct RuntimePermissions: Equatable, Sendable {
    public let accessibility: Bool
    public let postEvent: Bool

    public init(accessibility: Bool, postEvent: Bool) {
        self.accessibility = accessibility
        self.postEvent = postEvent
    }

    public var canJump: Bool { accessibility && postEvent }

    /// 给浮层的可读降级原因；权限完整时为 nil。
    public var unavailableMessage: String? {
        if !accessibility { return L10n.t(.errorAccessibility) }
        if !postEvent { return L10n.t(.errorPostEvent) }
        return nil
    }
}

public enum PermissionTransition: Equatable, Sendable {
    /// 首次采样，且权限完整。
    case baseline
    case unchanged
    case revoked(RuntimePermissions)
    case restored(RuntimePermissions)
}

/// 权限变化判定：只关心“能不能跳”这一位，避免在 AX / PostEvent 之间来回抖动时重复提示。
public enum PermissionWatch {
    public static func transition(previous: RuntimePermissions?,
                                  current: RuntimePermissions) -> PermissionTransition {
        guard let previous else {
            return current.canJump ? .baseline : .revoked(current)
        }
        if previous == current { return .unchanged }
        if current.canJump { return .restored(current) }
        return .revoked(current)
    }
}

/// 轮询权限状态（AppCoordinator 驱动 Timer/Task）。`pollNow()` 同步可测，
/// 确保“撤销权限不重启也能发现”这条行为有真实用例。
public final class PermissionMonitor {
    public private(set) var current: RuntimePermissions?

    private let read: () -> RuntimePermissions
    private let onChange: (PermissionTransition, RuntimePermissions) -> Void

    public init(read: @escaping () -> RuntimePermissions,
                onChange: @escaping (PermissionTransition, RuntimePermissions) -> Void) {
        self.read = read
        self.onChange = onChange
    }

    @discardableResult
    public func pollNow() -> PermissionTransition {
        let snapshot = read()
        let transition = PermissionWatch.transition(previous: current, current: snapshot)
        current = snapshot
        if transition != .unchanged {
            onChange(transition, snapshot)
        }
        return transition
    }
}
