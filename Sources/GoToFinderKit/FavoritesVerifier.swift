import Foundation

/// `--verify-favorites`：真实写入当前数据库的 favorites 表，并证明
/// “收藏是全局的、置顶的、与最近列表去重的、会出现在 FAVORITES 分组”。
///
/// 不依赖辅助功能权限；点浮层里的 Pin 走的是同一条 `store.setFavorite` 链路。
public enum FavoritesVerifier {
    public static let usage = """
    用法：
      GoToFinder --verify-favorites /绝对/目录 [--app com.apple.TextEdit] [--unpin]

    会真实写入 favorites 表并打印：
      - favorites 表现状
      - 该 App 的浮层分组（FAVORITES / APP / RECENT）
      - 全局性：所有 App 的 suggestions 都能看到这条收藏
      - 去重：同一路径在三个分组里只出现一次
    退出码：0 通过；4 写入或校验失败。
    """

    public static func run(path: String, appBundle: String?, unpin: Bool) -> Int32 {
        guard path.hasPrefix("/") else {
            print(usage)
            return 2
        }
        let store: SQLiteStore
        do {
            store = try SQLiteStore()
        } catch {
            print("FAIL: 无法打开数据库：\(error.localizedDescription)")
            return 4
        }

        var failures: [String] = []
        let normalized = PathKey.standardized(path)
        let app = appBundle ?? "com.apple.TextEdit"

        do {
            print("[1] before favorites=\(try store.favoritePaths())")
            try store.setFavorite(path: normalized, favorite: true)
            let favorites = try store.favoritePaths()
            print("[2] after pin favorites=\(favorites)")
            let contains = favorites.contains { PathKey.normalize($0) == PathKey.normalize(normalized) }
            print("[3] table contains target=\(contains)")
            if !contains { failures.append("favorites 表里找不到 \(normalized)") }

            // 全局性：换一个 App 再查一次，收藏必须仍然可见。
            for bundle in [app, "com.apple.Preview", ""] {
                let items = try store.suggestions(for: bundle.isEmpty ? nil : bundle, limit: 30)
                let sections = SuggestionGrouping.sections(items)
                let inFavorites = sections.favorites.contains {
                    PathKey.normalize($0.path) == PathKey.normalize(normalized)
                }
                let occurrences = sections.all.filter {
                    PathKey.normalize($0.path) == PathKey.normalize(normalized)
                }.count
                print("[4] app=\(bundle.isEmpty ? "<nil>" : bundle) group=FAVORITES "
                    + "contains=\(inFavorites) occurrences=\(occurrences) "
                    + "groups=[favorites=\(sections.favorites.count) app=\(sections.app.count) "
                    + "recent=\(sections.recent.count)]")
                if !inFavorites { failures.append("\(bundle.isEmpty ? "<nil>" : bundle) 的 FAVORITES 分组缺收藏") }
                if occurrences != 1 { failures.append("\(bundle) 同一路径出现 \(occurrences) 次（应为 1）") }
            }

            // 置顶：FAVORITES 分组必须排在 APP / RECENT 之前，且收藏项带 favorite 标记。
            let items = try store.suggestions(for: app, limit: 30)
            let sections = SuggestionGrouping.sections(items)
            let ordered = sections.all
            if let favoriteIndex = ordered.firstIndex(where: {
                PathKey.normalize($0.path) == PathKey.normalize(normalized)
            }) {
                let nonFavoriteBefore = ordered[..<favoriteIndex].contains { !$0.isFavorite }
                print("[5] order favoriteIndex=\(favoriteIndex) "
                    + "nonFavoriteBefore=\(nonFavoriteBefore) pinned=\(ordered[favoriteIndex].isFavorite)")
                if nonFavoriteBefore { failures.append("收藏没有置顶：前面出现了非收藏项") }
                if !ordered[favoriteIndex].isFavorite { failures.append("收藏项没有 favorite 标记") }
            } else {
                failures.append("排序结果里找不到收藏项")
            }

            if unpin {
                try store.setFavorite(path: normalized, favorite: false)
                let remaining = try store.favoritePaths()
                print("[6] after unpin favorites=\(remaining)")
                if remaining.contains(where: { PathKey.normalize($0) == PathKey.normalize(normalized) }) {
                    failures.append("Unpin 后 favorites 表仍有该路径")
                }
            }
        } catch {
            print("FAIL: 数据库操作失败：\(error.localizedDescription)")
            return 4
        }

        if failures.isEmpty {
            print("[7] RESULT: PASS 收藏链路（写入 → FAVORITES 置顶 → 全局可见 → 去重）")
            return 0
        }
        print("[7] RESULT: FAIL \(failures.joined(separator: "；"))")
        return 4
    }
}
