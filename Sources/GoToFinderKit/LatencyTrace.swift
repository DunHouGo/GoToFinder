import Foundation

/// 端到端耗时打点：从“面板出现”开始，按阶段记录绝对时间，最后算每段耗时与总耗时。
///
/// 只在主线程使用（面板生命周期与浮层都在主线程）。`@unchecked Sendable` 是为了让
/// 它随 `PanelInfo` 之外的值传递时不被 Swift 6 报错。
public final class LatencyTrace: @unchecked Sendable {
    public let label: String
    public let start: CFAbsoluteTime
    private var marks: [(name: String, at: CFAbsoluteTime)] = []

    public init(label: String, start: CFAbsoluteTime) {
        self.label = label
        self.start = start
    }

    /// 记录一个阶段结束时间；返回“距起点”的毫秒数。
    @discardableResult
    public func mark(_ name: String, at time: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) -> Double {
        marks.append((name, time))
        return max(0, (time - start) * 1000)
    }

    public func time(of name: String) -> CFAbsoluteTime? {
        marks.last(where: { $0.name == name })?.at
    }

    /// 总耗时以 `visible` 为准（面板出现 → 浮层可见）。没有该标记时取最后一个标记。
    public var totalMs: Double {
        let end = time(of: "visible") ?? marks.last?.at ?? CFAbsoluteTimeGetCurrent()
        return max(0, (end - start) * 1000)
    }

    /// 每段耗时 = 与上一个标记的差值。第一段从起点算起。
    public var stages: [LatencyStage] {
        var result: [LatencyStage] = []
        var previous = start
        for mark in marks {
            result.append(LatencyStage(name: mark.name, ms: max(0, (mark.at - previous) * 1000)))
            previous = mark.at
        }
        return result
    }

    public var summary: String {
        let body = stages.map { "\($0.name)=\(LatencyFormat.ms($0.ms))" }.joined(separator: " ")
        return "total=\(LatencyFormat.ms(totalMs)) \(body)"
    }
}

public struct LatencyStage: Equatable, Sendable {
    public let name: String
    public let ms: Double

    public init(name: String, ms: Double) {
        self.name = name
        self.ms = ms
    }
}

public enum LatencyFormat {
    public static func ms(_ value: Double) -> String {
        String(format: "%.1fms", value)
    }
}

/// 性能红线的闸门：面板出现 → 浮层可见的 p50/p95 超限即判失败。
/// 阈值来自 AGENTS.md（p50 ≤ 75ms、p95 ≤ 110ms），bench 与测试共用同一来源。
public struct BenchLatencyVerdict: Equatable, Sendable {
    public let passed: Bool
    public let message: String

    public init(passed: Bool, message: String) {
        self.passed = passed
        self.message = message
    }
}

public enum BenchLatencyGate {
    public static let p50MaxMs: Double = 75
    public static let p95MaxMs: Double = 110

    public static func evaluate(p50: Double, p95: Double) -> BenchLatencyVerdict {
        let passed = p50 <= p50MaxMs && p95 <= p95MaxMs
        let message = "p50=\(LatencyFormat.ms(p50)) p95=\(LatencyFormat.ms(p95)) "
            + "limits p50<=\(LatencyFormat.ms(p50MaxMs)) p95<=\(LatencyFormat.ms(p95MaxMs))"
        return BenchLatencyVerdict(passed: passed, message: message)
    }
}

/// 红线的计时口径：面板真正上屏 → 浮层可见。
/// AX 的“窗口已创建”通知可能远早于面板上屏（macOS 27.2 实测约 390ms），
/// 那段时间是目标 App 自己打开面板，不能算进浮层耗时。
public enum PerceivedLatency {
    public static func milliseconds(onScreenAt: CFAbsoluteTime?, visibleAt: CFAbsoluteTime?) -> Double? {
        guard let onScreenAt, let visibleAt else { return nil }
        return max(0, (visibleAt - onScreenAt) * 1000)
    }

    /// `nil` 表示面板上屏了却没测到浮层；有任何一个都不能判通过。
    public static func verdict(_ samples: [Double?]) -> BenchLatencyVerdict {
        let measured = samples.compactMap { $0 }
        let missing = samples.count - measured.count
        guard missing == 0, !measured.isEmpty else {
            return BenchLatencyVerdict(passed: false,
                                       message: "unmeasured samples \(missing)/\(samples.count)")
        }
        return BenchLatencyGate.evaluate(p50: LatencyMetrics.percentile(measured, 50),
                                         p95: LatencyMetrics.percentile(measured, 95))
    }
}

/// 收集每次“面板出现 → 浮层可见”的总耗时，给出 p50 / p95 / max。
public final class LatencyMetrics: @unchecked Sendable {
    public static let shared = LatencyMetrics()

    private let lock = NSLock()
    private var samples: [Double] = []
    private var summaries: [String] = []
    /// 在主线程回调（记录点都在主线程），基准模式用它实时打印。
    public var onRecord: ((Double, String) -> Void)?

    public init() {}

    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        return samples.count
    }

    public func reset() {
        lock.lock()
        samples.removeAll()
        summaries.removeAll()
        lock.unlock()
    }

    /// 最近一次浮层可见的绝对时间，基准用它和面板上屏时刻相减。
    private var visibleAt: CFAbsoluteTime?

    public var lastVisibleAt: CFAbsoluteTime? {
        lock.lock(); defer { lock.unlock() }
        return visibleAt
    }

    public func record(totalMs: Double, summary: String, visibleAt: CFAbsoluteTime? = nil) {
        lock.lock()
        self.visibleAt = visibleAt
        samples.append(totalMs)
        summaries.append(summary)
        lock.unlock()
        onRecord?(totalMs, summary)
    }

    public func snapshot() -> [Double] {
        lock.lock(); defer { lock.unlock() }
        return samples
    }

    public func lastSummary() -> String? {
        lock.lock(); defer { lock.unlock() }
        return summaries.last
    }

    /// 最近秩百分位（nearest-rank），输入不用排序。
    public static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let rank = Int(ceil((p / 100) * Double(sorted.count))) - 1
        return sorted[min(max(rank, 0), sorted.count - 1)]
    }

    public func report() -> String {
        let values = snapshot()
        guard !values.isEmpty else { return "latency samples=0" }
        let maxValue = values.max() ?? 0
        return "latency samples=\(values.count) "
            + "p50=\(LatencyFormat.ms(Self.percentile(values, 50))) "
            + "p95=\(LatencyFormat.ms(Self.percentile(values, 95))) "
            + "max=\(LatencyFormat.ms(maxValue)) "
            + "first=\(LatencyFormat.ms(values.first ?? 0))"
    }
}
