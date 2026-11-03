import Foundation

/// 跳转请求代际：每次新的用户请求都递增一代，只有最新一代的结果允许回写浮层。
/// 旧请求即使失败也不会再弹失败横幅；面板关闭时整代作废。
///
/// 用加锁的引用类型而不是 struct：`shouldAbort` 闭包会被跳转引擎跨线程调用，
/// 需要保证“读当前代”是线程安全的。
public final class JumpRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    public init() {}

    /// 新请求开始时调用，返回本次请求的令牌。
    @discardableResult
    public func begin() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        generation &+= 1
        return generation
    }

    /// 该令牌是否仍是最新一次请求。
    public func isLatest(_ token: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return token == generation
    }

    /// 面板关闭 / 会话结束时作废所有在途请求，避免它们回来后覆盖已隐藏的浮层。
    public func invalidateAll() {
        lock.lock()
        defer { lock.unlock() }
        generation &+= 1
    }
}
