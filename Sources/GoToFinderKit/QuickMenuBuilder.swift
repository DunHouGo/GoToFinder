import Foundation

public struct QuickMenuEntry: Equatable, Sendable {
    public let path: String
    public let title: String

    public init(path: String, title: String) {
        self.path = path
        self.title = title
    }
}

public struct QuickMenuSection: Equatable, Sendable {
    public let isFavorites: Bool
    public let entries: [QuickMenuEntry]

    public init(isFavorites: Bool, entries: [QuickMenuEntry]) {
        self.isFavorites = isFavorites
        self.entries = entries
    }
}

/// 菜单栏“收藏 / 最近”子菜单的纯数据构造：收藏在前、最近去掉重复、每段最多 8 条。
public enum QuickMenuBuilder {
    public static let limit = 8

    public static func sections(favorites: [FavoriteRow], recent: [RecentFolderRow]) -> [QuickMenuSection] {
        let favoriteEntries = favorites
            .filter { !$0.isMissing }
            .prefix(limit)
            .map { QuickMenuEntry(path: $0.path, title: title(for: $0.path)) }
        let favoritePaths = Set(favorites.map { PathKey.normalize($0.path) })
        let recentEntries = recent
            .filter { !favoritePaths.contains(PathKey.normalize($0.path)) }
            .prefix(limit)
            .map { QuickMenuEntry(path: $0.path, title: title(for: $0.path)) }

        var sections: [QuickMenuSection] = []
        if !favoriteEntries.isEmpty {
            sections.append(QuickMenuSection(isFavorites: true, entries: favoriteEntries))
        }
        if !recentEntries.isEmpty {
            sections.append(QuickMenuSection(isFavorites: false, entries: Array(recentEntries)))
        }
        return sections
    }

    private static func title(for path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty ? path : last
    }
}
