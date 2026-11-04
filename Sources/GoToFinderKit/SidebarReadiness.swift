import Foundation

/// 侧边栏探查结果：区分“AX 树还没建好”和“outline 已存在但没有行”。
public enum SidebarProbe: Equatable, Sendable {
    case notReady
    case noRows
    case rows([PanelSidebarEntry])

    public var entries: [PanelSidebarEntry] {
        if case .rows(let rows) = self { return rows }
        return []
    }
}

public struct SidebarReadinessOutcome: Equatable, Sendable {
    public let rowsAvailable: Bool
    public let waitedMs: Int
    public let attempts: Int

    public init(rowsAvailable: Bool, waitedMs: Int, attempts: Int) {
        self.rowsAvailable = rowsAvailable
        self.waitedMs = waitedMs
        self.attempts = attempts
    }
}

/// 侧边栏就绪等待：面板刚出现时 outline 行可能还没建好，直接判定会误回退表单。
/// 复用既有轮询思路（短间隔、注入 sleep/clock），最多等 `maxWaitMs`，不做硬编码 sleep。
public enum SidebarReadiness {
    public static let maxWaitMs = 400
    public static let pollIntervalMs = 30

    public static func waitForRows(
        maxWaitMs: Int = SidebarReadiness.maxWaitMs,
        pollIntervalMs: Int = SidebarReadiness.pollIntervalMs,
        read: () -> SidebarProbe,
        sleep: (Int) async -> Void,
        nowMs: () -> Int
    ) async -> SidebarReadinessOutcome {
        let start = nowMs()
        var waited = 0
        var attempts = 0
        while waited <= maxWaitMs {
            switch read() {
            case .rows(let rows) where !rows.isEmpty:
                return SidebarReadinessOutcome(rowsAvailable: true, waitedMs: waited,
                                               attempts: attempts + 1)
            case .noRows:
                // outline 已存在只是没有行：这是真实的 notListed，继续等没有意义。
                return SidebarReadinessOutcome(rowsAvailable: false, waitedMs: waited,
                                               attempts: attempts + 1)
            case .notReady:
                attempts += 0
            case .rows:
                return SidebarReadinessOutcome(rowsAvailable: false, waitedMs: waited,
                                               attempts: attempts)
            }
            if waited >= maxWaitMs { break }
            let step = min(pollIntervalMs, maxWaitMs - waited)
            await sleep(step)
            // 时钟可能未推进（例如注入的 now 恒定）：至少按 step 前进，避免死循环。
            waited = max(waited + step, nowMs() - start)
        }
        return SidebarReadinessOutcome(rowsAvailable: false, waitedMs: waited, attempts: 0)
    }
}

/// label → 目录的学习缓存：某 label 选中后 `panelDir` 回读成功，下一次同 label 可直接走零表单，
/// 不再受同名行歧义影响。30 分钟过期，且每次命中都要校验目录仍存在。
public struct SidebarLabelCache: Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public let app: String
        public let label: String
        public let path: String
        public let learnedAtMs: Int

        public init(app: String, label: String, path: String, learnedAtMs: Int) {
            self.app = app
            self.label = label
            self.path = path
            self.learnedAtMs = learnedAtMs
        }
    }

    public static let ttlMs = 30 * 60 * 1000

    private var entries: [String: Entry]

    public init(entries: [Entry] = []) {
        self.entries = Dictionary(uniqueKeysWithValues: entries.map { (Self.key(app: $0.app, label: $0.label), $0) })
    }

    public var allEntries: [Entry] { Array(entries.values) }

    public static func key(app: String, label: String) -> String {
        "\(app.lowercased())|\(label.lowercased())"
    }

    public func lookup(app: String, label: String, nowMs: Int,
                       pathExists: (String) -> Bool) -> String? {
        guard let entry = entries[Self.key(app: app, label: label)] else { return nil }
        guard nowMs - entry.learnedAtMs <= Self.ttlMs else { return nil }
        guard pathExists(entry.path) else { return nil }
        return entry.path
    }

    public mutating func learn(app: String, label: String, path: String, nowMs: Int) {
        guard !app.isEmpty, !label.isEmpty, !path.isEmpty else { return }
        entries[Self.key(app: app, label: label)] = Entry(app: app, label: label,
                                                          path: path, learnedAtMs: nowMs)
    }

    /// 清理已过期或目录消失的条目，避免缓存无限增长。
    public mutating func prune(nowMs: Int, pathExists: (String) -> Bool) {
        entries = entries.filter { _, entry in
            nowMs - entry.learnedAtMs <= Self.ttlMs && pathExists(entry.path)
        }
    }
}

/// 学习缓存的落盘壳：Kit 只做纯逻辑，持久化与目录存在性检查在这里注入。
public final class SidebarLabelCacheStore: @unchecked Sendable {
    public static let shared = SidebarLabelCacheStore()

    private let defaults: UserDefaults
    private let key = "sidebarLabelCache"
    private let lock = NSLock()

    public init(defaults: UserDefaults = UserDefaults(suiteName: "com.gotofinder.app") ?? .standard) {
        self.defaults = defaults
    }

    private func load() -> SidebarLabelCache {
        guard let data = defaults.data(forKey: key),
              let entries = try? JSONDecoder().decode([SidebarLabelCache.Entry].self, from: data)
        else { return SidebarLabelCache() }
        return SidebarLabelCache(entries: entries)
    }

    private func save(_ cache: SidebarLabelCache) {
        guard let data = try? JSONEncoder().encode(cache.allEntries) else { return }
        defaults.set(data, forKey: key)
    }

    public func lookup(app: String, label: String, now: Date = Date()) -> String? {
        lock.lock(); defer { lock.unlock() }
        return load().lookup(app: app, label: label,
                             nowMs: Int(now.timeIntervalSince1970 * 1000),
                             pathExists: { FileManager.default.fileExists(atPath: $0) })
    }

    public func learn(app: String, label: String, path: String, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var cache = load()
        cache.learn(app: app, label: label, path: path,
                    nowMs: Int(now.timeIntervalSince1970 * 1000))
        cache.prune(nowMs: Int(now.timeIntervalSince1970 * 1000),
                    pathExists: { FileManager.default.fileExists(atPath: $0) })
        save(cache)
    }

    public func removeAll() {
        lock.lock(); defer { lock.unlock() }
        defaults.removeObject(forKey: key)
    }
}

public struct SidebarCandidateOutcome: Equatable, Sendable {
    public let hit: Bool
    public let label: String?
    public let path: String?
    public let attempted: Int

    public init(hit: Bool, label: String?, path: String?, attempted: Int) {
        self.hit = hit
        self.label = label
        self.path = path
        self.attempted = attempted
    }
}

/// 同名多行时逐行试探：每行选中后回读 panelDir，命中即停，最多 3 行；
/// 全失败才让调用方回退 ⌘⇧G 表单。
public enum SidebarCandidateTrial {
    public static let maxRows = 3

    public static func firstHit(
        candidates: [PanelSidebarEntry],
        target: String,
        attempt: (PanelSidebarEntry) async -> String?
    ) async -> SidebarCandidateOutcome {
        for (index, candidate) in candidates.prefix(maxRows).enumerated() {
            let directory = await attempt(candidate)
            if let directory, PathCanonical.isSame(directory, target) {
                return SidebarCandidateOutcome(hit: true, label: candidate.name,
                                               path: directory, attempted: index + 1)
            }
        }
        return SidebarCandidateOutcome(hit: false, label: nil, path: nil,
                                       attempted: min(candidates.count, maxRows))
    }
}
