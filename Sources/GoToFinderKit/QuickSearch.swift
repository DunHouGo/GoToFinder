import Foundation

public enum QuickSource: String, CaseIterable, Sendable {
    case favorite
    case app
    case recent
    case finder

    /// 行内标记保持英文原词（与悬浮层一致）。
    public var badge: String {
        switch self {
        case .favorite: return "FAVORITE"
        case .app: return "APP"
        case .recent: return "RECENT"
        case .finder: return "FINDER"
        }
    }

    public var priority: Int {
        switch self {
        case .favorite: return 0
        case .app: return 1
        case .recent: return 2
        case .finder: return 3
        }
    }
}

public struct QuickResult: Identifiable, Equatable, Sendable {
    public let path: String
    public let displayName: String
    public let source: QuickSource

    public var id: String { path }

    public init(path: String, displayName: String? = nil, source: QuickSource) {
        let standardized = (path as NSString).standardizingPath
        self.path = standardized
        self.displayName = displayName ?? (standardized as NSString).lastPathComponent
        self.source = source
    }
}

/// 全局快速搜索的匹配与合并逻辑（不读磁盘，磁盘扫描在 DirectoryScan）。
public enum QuickSearch {
    /// 0 名称前缀 → 1 词前缀 → 2 名称子串 → 3 全拼 → 4 拼音首字母 → 5 路径。
    public static func rank(name: String, path: String, query rawQuery: String) -> Int? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return 0 }
        let lowerName = name.lowercased()
        if lowerName.hasPrefix(query) { return 0 }
        if words(name).contains(where: { $0.hasPrefix(query) }) { return 1 }
        if lowerName.contains(query) { return 2 }
        let latinQuery = latin(query)
        if !latinQuery.isEmpty, latin(name).contains(latinQuery) { return 3 }
        if initials(name).hasPrefix(query) { return 4 }
        if path.lowercased().contains(query) { return 5 }
        return nil
    }

    public static func merge(_ groups: [(QuickSource, [String])], query: String,
                             exclusions: ExclusionRules) -> [QuickResult] {
        var best: [String: (result: QuickResult, rank: Int)] = [:]
        for (source, paths) in groups {
            for raw in paths {
                let path = (raw as NSString).expandingTildeInPath
                let standardized = (path as NSString).standardizingPath
                guard !exclusions.isExcluded(path: standardized, isDirectory: true) else { continue }
                let name = (standardized as NSString).lastPathComponent
                guard let rank = rank(name: name, path: standardized, query: query) else { continue }
                if let existing = best[standardized] {
                    if rank < existing.rank
                        || (rank == existing.rank && source.priority < existing.result.source.priority) {
                        best[standardized] = (QuickResult(path: standardized, source: source), rank)
                    }
                } else {
                    best[standardized] = (QuickResult(path: standardized, source: source), rank)
                }
            }
        }
        return best.values
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                if $0.result.source.priority != $1.result.source.priority {
                    return $0.result.source.priority < $1.result.source.priority
                }
                return $0.result.displayName.localizedStandardCompare($1.result.displayName) == .orderedAscending
            }
            .map(\.result)
    }

    public static func latin(_ value: String) -> String {
        let transformed = value.applyingTransform(.toLatin, reverse: false) ?? value
        return transformed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: " ", with: "")
            .lowercased()
    }

    public static func initials(_ value: String) -> String {
        let folded = value
            .applyingTransform(.toLatin, reverse: false) ?? value
        let separators = CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "-_./"))
        return folded
            .components(separatedBy: separators)
            .compactMap { $0.first }
            .map(String.init)
            .joined()
            .lowercased()
    }

    private static func words(_ value: String) -> [String] {
        value.lowercased()
            .components(separatedBy: CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: "-_./")))
            .filter { !$0.isEmpty }
    }
}

/// 快速搜索的可测状态：扫描进行中不阻塞输入与上下选择。
public struct QuickSearchSession: Sendable {
    public private(set) var query = ""
    public private(set) var results: [QuickResult] = []
    public private(set) var isIndexing = false
    public private(set) var selectedIndex: Int?

    private var base: [QuickResult]
    private var scanned: [QuickResult] = []

    public init(base: [QuickResult] = []) {
        self.base = base
        recompute(exclusions: ExclusionRules())
    }

    public var selected: QuickResult? {
        guard let selectedIndex, results.indices.contains(selectedIndex) else { return nil }
        return results[selectedIndex]
    }

    public mutating func setBase(_ newBase: [QuickResult], exclusions: ExclusionRules = ExclusionRules()) {
        base = newBase
        scanned = []
        recompute(exclusions: exclusions)
    }

    public mutating func update(query newQuery: String, exclusions: ExclusionRules) {
        query = newQuery
        recompute(exclusions: exclusions)
    }

    /// 目录扫描开始：已有结果继续显示，输入与导航不受影响。
    /// 空查询也会显示 indexing…（打开面板时扫描就开始了）。
    public mutating func beginScan() {
        isIndexing = true
    }

    public mutating func finishScan(_ extra: [QuickResult], exclusions: ExclusionRules) {
        scanned = extra
        isIndexing = false
        recompute(exclusions: exclusions)
    }

    public mutating func moveSelection(by delta: Int) {
        guard !results.isEmpty else {
            selectedIndex = nil
            return
        }
        let current = selectedIndex ?? (delta > 0 ? -1 : results.count)
        let next = max(0, min(results.count - 1, current + delta))
        selectedIndex = next
    }

    private mutating func recompute(exclusions: ExclusionRules) {
        let previousPath = selected?.path
        var best: [String: (result: QuickResult, rank: Int)] = [:]
        for result in base + scanned {
            guard !exclusions.isExcluded(path: result.path, isDirectory: true) else { continue }
            guard let rank = QuickSearch.rank(name: result.displayName, path: result.path, query: query) else {
                continue
            }
            if let existing = best[result.path] {
                if rank < existing.rank
                    || (rank == existing.rank && result.source.priority < existing.result.source.priority) {
                    best[result.path] = (result, rank)
                }
            } else {
                best[result.path] = (result, rank)
            }
        }
        results = best.values
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                if $0.result.source.priority != $1.result.source.priority {
                    return $0.result.source.priority < $1.result.source.priority
                }
                return $0.result.displayName.localizedStandardCompare($1.result.displayName) == .orderedAscending
            }
            .map(\.result)

        if let previousPath, let index = results.firstIndex(where: { $0.path == previousPath }) {
            selectedIndex = index
        } else {
            selectedIndex = results.isEmpty ? nil : 0
        }
    }
}
