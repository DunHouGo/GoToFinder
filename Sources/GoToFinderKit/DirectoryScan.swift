import Foundation

/// Finder 当前目录的有限深度扫描：只收目录，不索引文件内容。
///
/// 深度由根目录的规模自动决定：小目录多扫几层，大目录只扫一层。
/// 旧版用户手工设置的深度只会作为上限，不会把自动档抬高。
public enum ScanDepthPolicy {
    public static let minimumDepth = 1
    public static let maximumDepth = 3

    /// 根目录直属项数量分档。40 / 150 来自常见 Finder 目录的实际枚举分布：
    /// 项目目录、下载目录多数在 40 项以内；摄影/素材/代码仓库的根目录通常超过 150 项。
    public static let smallDirectoryEntryLimit = 40
    public static let mediumDirectoryEntryLimit = 150

    public static func automaticDepth(rootEntryCount: Int) -> Int {
        if rootEntryCount <= smallDirectoryEntryLimit { return maximumDepth }
        if rootEntryCount <= mediumDirectoryEntryLimit { return 2 }
        return minimumDepth
    }

    /// 旧版手工深度只做“上限”：用户原来选 1 就仍然只扫一层。
    public static func effectiveDepth(automatic: Int, legacyCap: Int?) -> Int {
        let auto = min(max(automatic, minimumDepth), maximumDepth)
        guard let legacyCap else { return auto }
        return min(auto, min(max(legacyCap, minimumDepth), maximumDepth))
    }
}

/// 自动扫描的结果与决策依据，便于日志确认“为什么是这个档位”。
public struct DirectoryScanOutcome: Sendable {
    public let results: [QuickResult]
    public let depth: Int
    public let rootEntryCount: Int
    /// 是否因为时间预算提前停止：说明结果可能不完整，但界面不会被拖住。
    public let truncated: Bool

    public init(results: [QuickResult], depth: Int, rootEntryCount: Int, truncated: Bool) {
        self.results = results
        self.depth = depth
        self.rootEntryCount = rootEntryCount
        self.truncated = truncated
    }
}

public enum DirectoryScan {
    /// 自动档的墙钟上限：一帧 16ms，留 1ms 给渲染，避免异常目录把界面拖住。
    public static let automaticTimeBudget: TimeInterval = 0.015

    public static func scan(root rawRoot: String, depth: Int, exclusions: ExclusionRules,
                            limit: Int = 500) -> [QuickResult] {
        let root = expandedRoot(rawRoot)
        var results: [QuickResult] = []
        var stopped = false
        walk(childEntries(of: root, limit: .max, deadline: .distantFuture, stopped: &stopped),
             remaining: max(1, depth), exclusions: exclusions,
             limit: limit, deadline: .distantFuture, stopped: &stopped, results: &results)
        return results
    }

    /// 只枚举根目录一次：用这次结果的规模决定深度，再继续向下走。
    /// 无论档位多深，都受 `automaticTimeBudget` 限制。
    public static func scanAutomatic(root rawRoot: String, exclusions: ExclusionRules,
                                     legacyDepthCap: Int? = nil,
                                     limit: Int = 500,
                                     timeBudget: TimeInterval = automaticTimeBudget)
        -> DirectoryScanOutcome {
        let root = expandedRoot(rawRoot)
        let deadline = Date().addingTimeInterval(timeBudget)
        var stopped = false
        // 根目录必须读完（有 500 项硬上限）：自动降档到 1 层时不能只看到半层目录。
        let rootEntries = childEntries(of: root, limit: automaticEntriesPerDirectory,
                                       deadline: .distantFuture, stopped: &stopped)
        let automatic = ScanDepthPolicy.automaticDepth(rootEntryCount: rootEntries.count)
        let depth = ScanDepthPolicy.effectiveDepth(automatic: automatic, legacyCap: legacyDepthCap)
        var results: [QuickResult] = []
        walk(rootEntries, remaining: depth, exclusions: exclusions,
             limit: limit, deadline: deadline, stopped: &stopped, results: &results)
        return DirectoryScanOutcome(results: results, depth: depth,
                                    rootEntryCount: rootEntries.count, truncated: stopped)
    }

    private static func expandedRoot(_ rawRoot: String) -> URL {
        let path = (rawRoot as NSString).expandingTildeInPath
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// 单个目录最多读这么多直属项：异常目录（下载目录里塞了几万个小文件）也要立刻收手。
    /// 与结果上限一致，保证大目录降档到 1 层时仍能拿全常见子目录。
    public static let automaticEntriesPerDirectory = 500

    private static func childEntries(of directory: URL, limit: Int, deadline: Date,
                                     stopped: inout Bool) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsSubdirectoryDescendants]
        ) else { return [] }
        var entries: [URL] = []
        for case let url as URL in enumerator {
            if Date() >= deadline {
                stopped = true
                break
            }
            entries.append(url)
            if entries.count >= limit {
                stopped = true
                break
            }
        }
        return entries.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func walk(_ entries: [URL], remaining: Int, exclusions: ExclusionRules,
                             limit: Int, deadline: Date, stopped: inout Bool,
                             results: inout [QuickResult]) {
        guard remaining > 0 else { return }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        for entry in entries {
            guard results.count < limit else { return }
            guard Date() < deadline else {
                stopped = true
                return
            }
            let values = try? entry.resourceValues(forKeys: Set(keys))
            // 跳过符号链接目录，避免扫描环。
            guard values?.isSymbolicLink != true else { continue }
            guard values?.isDirectory == true else { continue }
            guard !exclusions.isExcluded(path: entry.path, isDirectory: true) else { continue }
            results.append(QuickResult(path: entry.path, source: .finder))
            walk(childEntries(of: entry, limit: automaticEntriesPerDirectory,
                              deadline: deadline, stopped: &stopped),
                 remaining: remaining - 1, exclusions: exclusions,
                 limit: limit, deadline: deadline, stopped: &stopped, results: &results)
        }
    }
}
