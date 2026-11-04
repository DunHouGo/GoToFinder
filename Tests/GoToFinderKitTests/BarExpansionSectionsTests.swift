import Foundation
import GoToFinderKit

/// 二次面板的分段：空闲态 CURRENT → RECENT → FAVORITES → THIS APP；
/// 搜索态 Folders → Files，且最近命中目录仍留在 Folders。
enum BarExpansionSectionsTests {
    static func folder(_ path: String, name: String? = nil, score: Double,
                       favorite: Bool = false, app: Bool = false,
                       lastVisited: Date? = nil) -> FolderSuggestion {
        FolderSuggestion(id: Int64(abs(path.hashValue % 100_000)),
                         path: path,
                         displayName: name ?? (path as NSString).lastPathComponent,
                         score: score, visitCount: Int(max(score, 0)),
                         lastVisited: lastVisited, isFavorite: favorite,
                         isAppMemory: app, isMissing: false)
    }

    static func paths(_ section: BarExpansionSection) -> [String] {
        section.rows.map(\.path)
    }

    static func register(_ suite: TestSuite) {
        suite.test("idle sections keep CURRENT, RECENT, FAVORITES, THIS APP order") {
            let current = folder("/Users/me/current", score: 4)
            let recent = [folder("/Users/me/alpha", score: 9),
                          folder("/Users/me/beta", score: 6),
                          folder("/Users/me/current", score: 4)]
            let favorites = [folder("/Users/me/gamma", score: 2, favorite: true),
                             folder("/Users/me/beta", score: 6, favorite: true)]
            let app = [folder("/Users/me/delta", score: 1, app: true),
                       folder("/Users/me/gamma", score: 2, favorite: true, app: true)]
            let sections = BarExpansionSections.build(query: "", recent: recent,
                                                      favorites: favorites, app: app,
                                                      current: current)
            try expectEqual(sections.map(\.kind),
                            [.current, .recent, .favorites, .app], "空闲态四段顺序")
            try expectEqual(paths(sections[0]), ["/Users/me/current"])
            try expectEqual(paths(sections[1]), ["/Users/me/alpha"],
                            "current/收藏/App 已出现的路径不得在 RECENT 重复")
            try expectEqual(paths(sections[2]), ["/Users/me/gamma", "/Users/me/beta"])
            try expectEqual(paths(sections[3]), ["/Users/me/delta"],
                            "收藏优先于 App，同一路径只出现一次")
        }

        suite.test("empty sections are omitted") {
            let onlyCurrent = BarExpansionSections.build(query: "",
                                                         recent: [], favorites: [], app: [],
                                                         current: folder("/Users/me/current", score: 1))
            try expectEqual(onlyCurrent.map(\.kind), [.current])
            let nothing = BarExpansionSections.build(query: "", recent: [], favorites: [],
                                                     app: [], current: nil)
            try expectEqual(nothing.isEmpty, true, "全空时没有任何段，不占位")
        }

        suite.test("search mode produces Folders then Files") {
            let files = [SearchResultItem(name: "report.pdf", path: "/Users/me/report.pdf",
                                          kind: .file, frecency: 0)]
            let sections = BarExpansionSections.build(
                query: "re",
                recent: [folder("/Users/me/reports", score: 8)],
                favorites: [folder("/Users/me/Research", score: 3, favorite: true)],
                app: [folder("/Users/me/Receipts", score: 2, app: true)],
                current: nil,
                files: files)
            try expectEqual(sections.map(\.kind), [.folders, .files])
            try expectEqual(paths(sections[0]).sorted(),
                            ["/Users/me/Receipts", "/Users/me/Research", "/Users/me/reports"],
                            "所有命中的文件夹都在 Folders 组")
            guard case .file(let item) = sections[1].rows.first else {
                throw failure("Files 组第一行必须是文件")
            }
            try expectEqual(item.name, "report.pdf")
        }

        suite.test("a matching recent folder stays visible after searching") {
            let sections = BarExpansionSections.build(
                query: "alp",
                recent: [folder("/Users/me/alpha", score: 9),
                         folder("/Users/me/beta", score: 2)],
                favorites: [], app: [], current: nil)
            try expectEqual(sections.map(\.kind), [.folders],
                            "搜索态不能因为进了搜索就丢掉 RECENT 入口")
            try expectEqual(paths(sections[0]), ["/Users/me/alpha"])
        }

        suite.test("files are ignored in the idle state") {
            let sections = BarExpansionSections.build(
                query: "", recent: [], favorites: [], app: [], current: nil,
                files: [SearchResultItem(name: "a.txt", path: "/tmp/a.txt",
                                         kind: .file, frecency: 0)])
            try expectEqual(sections.isEmpty, true)
        }

        suite.test("search dedupes the same path across sources") {
            let shared = "/Users/me/alpha"
            let sections = BarExpansionSections.build(
                query: "alp",
                recent: [folder(shared, score: 9)],
                favorites: [folder(shared, score: 9, favorite: true)],
                app: [], current: nil)
            try expectEqual(sections.count, 1)
            try expectEqual(paths(sections[0]), [shared])
        }
    }
}
