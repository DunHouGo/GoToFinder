import Foundation
import GoToFinderKit

enum QuickMenuTests {
    static func register(_ suite: TestSuite) {
        suite.test("favorites come first and use the last path component") {
            let sections = QuickMenuBuilder.sections(
                favorites: [FavoriteRow(path: "/Users/dunhou/Work/Reports", isMissing: false),
                            FavoriteRow(path: "/Users/dunhou/Downloads", isMissing: false)],
                recent: [RecentFolderRow(path: "/Users/dunhou/tmp", visits: 3,
                                         lastVisited: Date(), isFavorite: false)]
            )
            try expectEqual(sections.count, 2, "favorites + recent")
            try expectEqual(sections[0].isFavorites, true, "favorites first")
            try expectEqual(sections[0].entries.map(\.title), ["Reports", "Downloads"])
            try expectEqual(sections[1].entries.map(\.title), ["tmp"])
        }

        suite.test("missing favorites are hidden") {
            let sections = QuickMenuBuilder.sections(
                favorites: [FavoriteRow(path: "/Users/dunhou/Gone", isMissing: true),
                            FavoriteRow(path: "/Users/dunhou/Here", isMissing: false)],
                recent: []
            )
            try expectEqual(sections.count, 1, "only the favorites section remains")
            try expectEqual(sections[0].entries.map(\.title), ["Here"])
        }

        suite.test("recent entries dedupe favorites and cap at limit") {
            let favorites = (0..<3).map { FavoriteRow(path: "/Users/dunhou/Fav\($0)", isMissing: false) }
            let recents = (0..<12).map {
                RecentFolderRow(path: "/Users/dunhou/Dir\($0)", visits: 1,
                                lastVisited: Date(), isFavorite: $0 < 2)
            }
            let sections = QuickMenuBuilder.sections(favorites: favorites, recent: recents)
            try expectEqual(sections[0].entries.count, 3)
            try expectEqual(sections[1].entries.count, QuickMenuBuilder.limit,
                            "recent section caps at \(QuickMenuBuilder.limit)")
            try expect(!sections[1].entries.contains { $0.path == "/Users/dunhou/Fav0" },
                        "recent must not repeat a favorite")
        }

        suite.test("favorites also cap at the menu limit") {
            let favorites = (0..<12).map {
                FavoriteRow(path: "/Users/dunhou/Fav\($0)", isMissing: false)
            }
            let sections = QuickMenuBuilder.sections(favorites: favorites, recent: [])
            try expectEqual(sections[0].entries.count, QuickMenuBuilder.limit,
                            "收藏菜单最多 \(QuickMenuBuilder.limit) 条")
        }

        suite.test("empty inputs produce no sections") {
            try expectEqual(QuickMenuBuilder.sections(favorites: [], recent: []).count, 0)
        }
    }
}
