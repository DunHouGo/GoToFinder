import Foundation

/// 两代缓存：当前代写满后降为上一代，最多保留 2×capacity 条，不会一次清空。
public struct TwoGenerationCache<Key: Hashable, Value> {
    private let capacity: Int
    private var current: [Key: Value] = [:]
    private var previous: [Key: Value] = [:]

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// 从上一代读到的条目搬回当前代，常用项不会在下一次轮换时丢掉。
    public mutating func value(for key: Key) -> Value? {
        if let value = current[key] { return value }
        guard let value = previous.removeValue(forKey: key) else { return nil }
        insert(value, for: key)
        return value
    }

    public mutating func insert(_ value: Value, for key: Key) {
        if current.count >= capacity, current[key] == nil {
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

    /// 逐个节点读路径，每次读之前查预算：超时最多多花一次 AX 读取。
    public static func firstPath<Node>(in nodes: [Node], allows: () -> Bool,
                                       read: (Node) -> String?) -> String? {
        for node in nodes {
            guard allows() else { return nil }
            if let path = read(node) { return path }
        }
        return nil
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
