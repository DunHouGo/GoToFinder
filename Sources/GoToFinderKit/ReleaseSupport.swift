import Foundation

/// 两代缓存：当前代写满后降为上一代，最多保留 2×capacity 条，不会一次清空。
public struct TwoGenerationCache<Key: Hashable, Value> {
    private let capacity: Int
    private var current: [Key: Value] = [:]
    private var previous: [Key: Value] = [:]

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    public func value(for key: Key) -> Value? {
        current[key] ?? previous[key]
    }

    public mutating func insert(_ value: Value, for key: Key) {
        if current.count >= capacity {
            previous = current
            current = [:]
        }
        current[key] = value
    }
}

/// 侧边栏整树 AXURL 兜底的预算：按时间收口，行数只做保险上限。
public enum SidebarScanBudget {
    public static let maxRows = 64
    public static let maxMs: Double = 150

    public static func allows(row: Int, elapsedMs: Double) -> Bool {
        row < maxRows && elapsedMs <= maxMs
    }
}

/// 基准退出码：4 一个面板都没测到，5 超过性能红线。
public enum BenchExit {
    public static func code(completed: Int, passed: Bool) -> Int32 {
        if completed == 0 { return 4 }
        return passed ? 0 : 5
    }
}

/// 轮询看到面板时，真实上屏时刻在上一次没看到之后。取下界，延迟只会高估。
public struct PanelAppearanceClock {
    private var lastAbsent: CFAbsoluteTime?

    public init() {}

    public mutating func observe(present: Bool, sampledAt: CFAbsoluteTime) -> CFAbsoluteTime? {
        if present { return lastAbsent ?? sampledAt }
        lastAbsent = sampledAt
        return nil
    }
}
