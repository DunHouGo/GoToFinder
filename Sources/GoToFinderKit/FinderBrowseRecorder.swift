import Foundation

/// Finder 浏览记录的停留判定状态机（纯逻辑，时间全部可注入）。
/// 规则：目录变化后驻留满 `dwellInterval` 才记录一次；
/// 中途换目录撤掉旧目录；连续相同目录去重，离开后再回来重新记录。
public struct FinderBrowseRecorder: Sendable {
    public let dwellInterval: TimeInterval

    private var current: String?
    private var enteredAt: Date?
    private var lastRecorded: String?

    public init(dwellInterval: TimeInterval = 3) {
        self.dwellInterval = dwellInterval
    }

    /// 报告一个 Finder 目录变化。同一目录的重复事件不重置计时起点。
    public mutating func directoryChanged(to path: String, at now: Date) {
        guard path != current else { return }
        current = path
        enteredAt = now
    }

    /// 到点评判：满足停留时长且不是刚记过的目录时返回应记录的路径，否则返回 nil。
    public mutating func evaluate(now: Date) -> String? {
        guard let current, let enteredAt,
              now.timeIntervalSince(enteredAt) >= dwellInterval,
              current != lastRecorded,
              current != "/", !current.isEmpty
        else { return nil }
        lastRecorded = current
        return current
    }
}
