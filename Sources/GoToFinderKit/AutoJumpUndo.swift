import Foundation

/// 自动跳转后的“3 秒内可撤销”状态。
///
/// 只有能读到跳转前目录、且与目标不同时才提供撤销；
/// 撤销动作本身由 App 层执行，这里只负责窗口与目标。
public struct AutoJumpUndo: Equatable, Sendable {
    /// 规划约定：提示出现后 3 秒内可撤销。
    public static let window: TimeInterval = 3

    public let previousPath: String
    public let targetPath: String
    public let expiresAt: Date

    public init(previousPath: String, targetPath: String, expiresAt: Date) {
        self.previousPath = previousPath
        self.targetPath = targetPath
        self.expiresAt = expiresAt
    }

    /// 读不到原目录、原目录与目标相同、或原目录为空时不提供撤销（F1-6 的“读原目录才显示”）。
    public static func make(previous: String?,
                            target: String,
                            now: Date,
                            window: TimeInterval = AutoJumpUndo.window) -> AutoJumpUndo? {
        guard let previous else { return nil }
        let trimmed = previous.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard PathKey.normalize(trimmed) != PathKey.normalize(target) else { return nil }
        return AutoJumpUndo(previousPath: trimmed,
                            targetPath: target,
                            expiresAt: now.addingTimeInterval(window))
    }

    public func canUndo(at now: Date) -> Bool {
        now < expiresAt
    }
}
