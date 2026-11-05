import Foundation
import GoToFinderKit

/// 横栏与展开面板的职责划分：横栏只放固定快捷入口（当前目录 / 侧边栏卷 / 收藏），
/// 展开面板空闲态只放动态历史（最近访问 / 此 App），两处不再重复同一批内容。
enum BarSurfacePartitionTests {
    private static func folder(_ id: Int64, _ path: String, _ name: String) -> FolderSuggestion {
        FolderSuggestion(id: id, path: path, displayName: name, score: 0, visitCount: 0,
                         lastVisited: nil, isFavorite: false, isAppMemory: false,
                         isMissing: false, isFinderSidebar: false)
    }

    static func register(_ suite: TestSuite) {
        suite.test("bar keeps only current, sidebar and favorites as fixed shortcuts") {
            let set = OverlayBarLayout.shortcutChips(
                currentPath: "/Users/dunhou/Project",
                favorites: [folder(1, "/Users/dunhou/Documents", "Documents")],
                finderSidebar: [folder(2, "/Volumes/Work", "Work")],
                query: "", limit: 8)
            try expectEqual(set.visible.map(\.kind),
                            [.current, .finderSidebar, .favorite], "横栏只保留固定入口")
            try expectEqual(set.overflow.count, 0, "没有多余条目进溢出菜单")
        }

        suite.test("idle panel only lists recents and this app so it does not repeat the bar") {
            let sections = BarExpansionSections.idlePanel(
                recent: [folder(3, "/tmp", "tmp")],
                app: [folder(4, "/Users/dunhou/Project/Notes", "Notes")])
            try expectEqual(sections.map(\.kind), [.recent, .app], "面板只列最近与此 App")
        }

        suite.test("idle panel omits empty sections instead of reserving space") {
            try expectEqual(BarExpansionSections.idlePanel(recent: [], app: []).map(\.kind),
                            [], "两段都为空时不占位")
        }
    }
}
