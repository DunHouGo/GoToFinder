import Foundation

/// `/` 或 `~` 开头的直接路径输入补全：
/// 不依赖历史缓存或有限深度扫描，实时读取父目录的一层子目录做前缀过滤，
/// 命中存在目录时排在最前以便回车直达。
public enum PathCompletion {
    public struct ParsedPath: Equatable, Sendable {
        public let expandedQuery: String
        public let parentDirectory: String
        public let prefix: String
        public let includeHidden: Bool

        public init(expandedQuery: String, parentDirectory: String,
                    prefix: String, includeHidden: Bool) {
            self.expandedQuery = expandedQuery
            self.parentDirectory = parentDirectory
            self.prefix = prefix
            self.includeHidden = includeHidden
        }
    }

    public static func isPathQuery(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("/") || trimmed.hasPrefix("~")
    }

    public static func parse(_ raw: String, home: String = NSHomeDirectory()) -> ParsedPath? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") || trimmed.hasPrefix("~") else { return nil }

        let expanded: String
        if trimmed == "~" {
            expanded = home
        } else if trimmed.hasPrefix("~/") {
            let suffix = String(trimmed.dropFirst(2))
            expanded = suffix.isEmpty ? home + "/" : (home as NSString).appendingPathComponent(suffix)
        } else {
            expanded = trimmed
        }

        let endsWithSlash = trimmed.hasSuffix("/") || trimmed == "~"
        let parent: String
        let prefix: String
        if endsWithSlash {
            let standardized = (expanded as NSString).standardizingPath
            parent = standardized.isEmpty ? "/" : standardized
            prefix = ""
        } else {
            let ns = expanded as NSString
            let dir = (ns.deletingLastPathComponent as NSString).standardizingPath
            parent = dir.isEmpty ? "/" : dir
            prefix = ns.lastPathComponent.lowercased()
        }

        let standardizedQuery = (expanded as NSString).standardizingPath
        return ParsedPath(
            expandedQuery: standardizedQuery.isEmpty ? "/" : standardizedQuery,
            parentDirectory: parent,
            prefix: prefix,
            includeHidden: prefix.hasPrefix(".")
        )
    }

    /// 实时列举父目录子目录（建议在后台线程调用，避免网络卷或大目录阻塞主线程）。
    public static func complete(_ raw: String,
                                exclusions: ExclusionRules = ExclusionRules(),
                                limit: Int = 50,
                                home: String = NSHomeDirectory()) -> [QuickResult] {
        guard limit > 0, let parsed = parse(raw, home: home) else { return [] }
        let fm = FileManager.default
        let parentURL = URL(fileURLWithPath: parsed.parentDirectory, isDirectory: true)
        var results: [QuickResult] = []
        var seen = Set<String>()

        func appendIfDirectory(path: String, displayName: String? = nil) {
            let standardized = PathKey.standardized(path)
            let key = PathKey.normalize(standardized)
            guard !seen.contains(key) else { return }
            guard !exclusions.isExcluded(path: standardized, isDirectory: true) else { return }
            seen.insert(key)
            results.append(QuickResult(path: standardized,
                                       displayName: displayName,
                                       source: .finder,
                                       kind: .folder))
        }

        // 用户输入的路径本身已是存在目录时（如 `/usr/local` 或 `~`），置顶支持直接回车直达。
        if PathKey.isExistingDirectory(parsed.expandedQuery) {
            let name = parsed.expandedQuery == "/"
                ? "/"
                : (parsed.expandedQuery as NSString).lastPathComponent
            appendIfDirectory(path: parsed.expandedQuery, displayName: name)
        }

        let options: FileManager.DirectoryEnumerationOptions = parsed.includeHidden
            ? []
            : [.skipsHiddenFiles]
        if let children = try? fm.contentsOfDirectory(
            at: parentURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: options
        ) {
            var matched: [(name: String, path: String)] = []
            for url in children {
                let name = url.lastPathComponent
                if !parsed.prefix.isEmpty && !name.lowercased().hasPrefix(parsed.prefix) {
                    continue
                }
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                let isDir: Bool
                if values?.isDirectory == true {
                    isDir = true
                } else if values?.isSymbolicLink == true {
                    isDir = PathKey.isExistingDirectory(url.path)
                } else {
                    isDir = false
                }
                guard isDir else { continue }
                matched.append((name: name, path: url.path))
            }
            matched.sort { lhs, rhs in
                let lhsExact = !parsed.prefix.isEmpty && lhs.name.lowercased() == parsed.prefix
                let rhsExact = !parsed.prefix.isEmpty && rhs.name.lowercased() == parsed.prefix
                if lhsExact != rhsExact { return lhsExact }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            for item in matched {
                if results.count >= limit { break }
                appendIfDirectory(path: item.path, displayName: item.name)
            }
        }

        return Array(results.prefix(limit))
    }

    /// 供横栏展开面板使用：把实时补全结果转为带负合成 ID 的 `FolderSuggestion`。
    public static func folderSuggestions(for raw: String,
                                         exclusions: ExclusionRules = ExclusionRules(),
                                         limit: Int = 30,
                                         home: String = NSHomeDirectory()) -> [FolderSuggestion] {
        complete(raw, exclusions: exclusions, limit: limit, home: home)
            .enumerated()
            .map { index, result in
                FolderSuggestion(
                    id: Int64(-10_000 - index),
                    path: result.path,
                    displayName: result.displayName,
                    score: 1000.0 - Double(index),
                    visitCount: 0,
                    lastVisited: nil,
                    isFavorite: false,
                    isAppMemory: false,
                    isMissing: false
                )
            }
    }
}
