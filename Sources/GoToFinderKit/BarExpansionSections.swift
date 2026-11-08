import Foundation

/// 二次面板的分段类型：空闲态用前四种，搜索态用后两种。
public enum BarExpansionSectionKind: String, CaseIterable, Equatable, Sendable {
    case current
    case recent
    case favorites
    case app
    case folders
    case files
}

public struct BarExpansionSection: Equatable, Sendable {
    public let kind: BarExpansionSectionKind
    public let rows: [BarResultRow]

    public init(kind: BarExpansionSectionKind, rows: [BarResultRow]) {
        self.kind = kind
        self.rows = rows
    }
}

/// 二次面板的分段规则：
/// - 空闲态：横栏已经放了固定入口（当前目录 / 侧边栏卷 / 收藏），面板只列动态历史
///   RECENT → THIS APP；同路径只出现一次；
/// - 搜索态：Folders（收藏/App/最近/当前目录里命中的文件夹）→ Files（当前目录一层扫描结果）。
/// 空段直接省略，不占位。
public enum BarExpansionSections {
    public static func build(query: String,
                             recent: [FolderSuggestion],
                             favorites: [FolderSuggestion],
                             app: [FolderSuggestion],
                             current: FolderSuggestion?,
                             files: [SearchResultItem] = []) -> [BarExpansionSection] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return idle(recent: recent, favorites: favorites, app: app, current: current)
        }
        return search(query: trimmed, recent: recent, favorites: favorites,
                      app: app, current: current, files: files)
    }

    /// 空闲态专用：横栏负责固定入口，面板只补动态历史，避免同一批路径在两处重复。
    public static func idlePanel(recent: [FolderSuggestion],
                                 app: [FolderSuggestion]) -> [BarExpansionSection] {
        var seen: Set<String> = []
        var sections: [BarExpansionSection] = []

        let recentRows = SuggestionRanking.ordered(recent).filter {
            seen.insert(PathKey.normalize($0.path)).inserted
        }
        if !recentRows.isEmpty {
            sections.append(BarExpansionSection(kind: .recent,
                                                rows: recentRows.map(BarResultRow.folder)))
        }

        let appRows = app.filter { seen.insert(PathKey.normalize($0.path)).inserted }
        if !appRows.isEmpty {
            sections.append(BarExpansionSection(kind: .app,
                                                rows: appRows.map(BarResultRow.folder)))
        }
        return sections
    }

    private static func idle(recent: [FolderSuggestion], favorites: [FolderSuggestion],
                             app: [FolderSuggestion],
                             current: FolderSuggestion?) -> [BarExpansionSection] {
        var shown: Set<String> = []
        var sections: [BarExpansionSection] = []

        if let current, !current.path.isEmpty {
            shown.insert(PathKey.normalize(current.path))
            sections.append(BarExpansionSection(kind: .current,
                                                rows: [.folder(current)]))
        }

        // 更强的来源优先占位：收藏/App 已出现的路径不再进 RECENT。
        var stronger = shown
        favorites.forEach { stronger.insert(PathKey.normalize($0.path)) }
        app.forEach { stronger.insert(PathKey.normalize($0.path)) }
        var recentSeen = stronger
        let recentRows = SuggestionRanking.ordered(recent).filter {
            recentSeen.insert(PathKey.normalize($0.path)).inserted
        }
        if !recentRows.isEmpty {
            sections.append(BarExpansionSection(kind: .recent,
                                                rows: recentRows.map(BarResultRow.folder)))
        }

        var favoriteSeen = shown
        let favoriteRows = favorites.filter {
            favoriteSeen.insert(PathKey.normalize($0.path)).inserted
        }
        if !favoriteRows.isEmpty {
            sections.append(BarExpansionSection(kind: .favorites,
                                                rows: favoriteRows.map(BarResultRow.folder)))
        }

        var appSeen = favoriteSeen
        let appRows = app.filter { appSeen.insert(PathKey.normalize($0.path)).inserted }
        if !appRows.isEmpty {
            sections.append(BarExpansionSection(kind: .app,
                                                rows: appRows.map(BarResultRow.folder)))
        }
        return sections
    }

    private static func search(query: String, recent: [FolderSuggestion],
                               favorites: [FolderSuggestion], app: [FolderSuggestion],
                               current: FolderSuggestion?,
                               files: [SearchResultItem]) -> [BarExpansionSection] {
        let folders = SuggestionRanking.deduped(favorites + app + recent
            + (current.map { [$0] } ?? []))
        let matched = folders.compactMap { item -> (FolderSuggestion, Int)? in
            guard let rank = QuickSearch.rank(name: item.displayName, path: item.path,
                                              query: query) else { return nil }
            return (item, rank)
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            if lhs.0.score != rhs.0.score { return lhs.0.score > rhs.0.score }
            let leftName = lhs.0.displayName.lowercased()
            let rightName = rhs.0.displayName.lowercased()
            if leftName != rightName { return leftName < rightName }
            return lhs.0.path < rhs.0.path
        }

        var sections: [BarExpansionSection] = []
        if !matched.isEmpty {
            sections.append(BarExpansionSection(kind: .folders,
                                                rows: matched.map { BarResultRow.folder($0.0) }))
        }
        let uniqueFiles = SearchResultKind.deduped(files)
        if !uniqueFiles.isEmpty {
            sections.append(BarExpansionSection(kind: .files,
                                                rows: uniqueFiles.map(BarResultRow.file)))
        }
        return sections
    }
}
