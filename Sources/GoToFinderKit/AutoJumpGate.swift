import Foundation

/// 自动跳转的“只尝试一次”记录。
///
/// 一个面板可能收到多次 appear / update 事件；同一面板、同一目录不能反复自动跳。
/// 但下面这些情况必须重算：
/// - 面板关闭后在同一位置重开（用户明确要求“同位置重开仍会自动跳”）；
/// - 面板自己换了目录；
/// - 换了一个面板（fingerprint / pid 变化）。
public struct AutoJumpGate: Sendable {
    private struct Attempt: Equatable, Sendable {
        let pid: pid_t
        let fingerprint: String
        let directory: String?
    }

    private var last: Attempt?

    public init() {}

    /// 是否需要为这个面板再尝试一次自动跳转。
    /// `panelDirectory` 优先传真实路径；读不到时传 Save 面板的 where 显示名。
    public func shouldAttempt(panel: PanelInfo, panelDirectory: String?) -> Bool {
        guard let last else { return true }
        guard last.pid == panel.pid, last.fingerprint == panel.fingerprint else { return true }
        return !Self.sameDirectory(last.directory, panelDirectory)
    }

    /// 在真正发起跳转前记录，避免同一目录的后续事件重复触发。
    public mutating func markAttempt(panel: PanelInfo, panelDirectory: String?) {
        last = Attempt(pid: panel.pid, fingerprint: panel.fingerprint, directory: panelDirectory)
    }

    /// 当前面板关闭后清空记录：同一位置重开时重新计算一次自动跳转。
    public mutating func panelClosed(pid: pid_t) {
        if last?.pid == pid { last = nil }
    }

    public mutating func reset() {
        last = nil
    }

    private static func sameDirectory(_ lhs: String?, _ rhs: String?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (left?, right?):
            return PathKey.normalize(left) == PathKey.normalize(right)
        default:
            return false
        }
    }
}
