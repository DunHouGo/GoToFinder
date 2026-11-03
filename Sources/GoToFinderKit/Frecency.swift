import Foundation

public enum Frecency {
    /// §6.4 的 frecency 公式。maxCount 为全局最大访问次数，用于归一化 frequency 项。
    public static func score(visitCount: Int,
                             lastVisited: Date?,
                             now: Date = Date(),
                             maxCount: Int,
                             isFavorite: Bool,
                             isSameApp: Bool) -> Double {
        guard visitCount > 0, let lastVisited else { return 0 }
        let ageDays = max(0, now.timeIntervalSince(lastVisited) / 86_400)
        let recency = pow(0.5, ageDays / 7)
        let frequency = log1p(Double(visitCount))
        let denominator = log1p(Double(max(1, maxCount)))
        let base = 0.55 * recency + 0.45 * (frequency / denominator)
        let appBoost = isSameApp ? 1.35 : 1.0
        let favBoost = isFavorite ? 2.0 : 1.0
        return base * appBoost * favBoost
    }
}
