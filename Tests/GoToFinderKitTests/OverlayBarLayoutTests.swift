import Foundation
import GoToFinderKit

/// 横栏（贴对话框的 jump bar）内部布局：chip 顺序、当前目录标识、溢出菜单、快捷键提示。
enum OverlayBarLayoutTests {
    private static func item(_ id: Int64, _ path: String, _ name: String,
                             favorite: Bool = false, finderSidebar: Bool = false) -> FolderSuggestion {
        FolderSuggestion(id: id, path: path, displayName: name, score: 0, visitCount: 0,
                         lastVisited: nil, isFavorite: favorite, isAppMemory: false,
                         isMissing: false, isFinderSidebar: finderSidebar)
    }

    static func register(_ suite: TestSuite) {
        suite.test("chips start with the panel current folder, then favorites, sidebar, recent") {
            let chips = OverlayBarLayout.chips(
                currentPath: "/Users/dunhou/Project",
                favorites: [item(1, "/Users/dunhou/Documents", "Documents", favorite: true)],
                finderSidebar: [item(2, "/Volumes/Work", "Work", finderSidebar: true)],
                recent: [item(3, "/tmp", "tmp")])
            try expectEqual(chips.map(\.kind),
                            [.current, .favorite, .finderSidebar, .recent], "chip 顺序")
            try expectEqual(chips.first?.isCurrent, true, "第一个 chip 是当前目录")
            try expectEqual(chips.first?.title, "Project", "当前 chip 用目录名")
            try expectEqual(chips.dropFirst().map(\.isCurrent), [false, false, false], "其余不是当前")
        }

        suite.test("chips deduplicate the current path and repeated paths") {
            let chips = OverlayBarLayout.chips(
                currentPath: "/Users/dunhou/Documents",
                favorites: [item(1, "/Users/dunhou/Documents", "Documents", favorite: true),
                            item(2, "/Users/dunhou/Desktop", "Desktop", favorite: true)],
                finderSidebar: [item(3, "/Users/dunhou/Desktop", "Desktop", finderSidebar: true)],
                recent: [item(4, "/Users/dunhou/Desktop", "desktop")])
            try expectEqual(chips.map(\.path),
                            ["/Users/dunhou/Documents", "/Users/dunhou/Desktop"], "同路径只保留第一次出现")
            try expectEqual(chips.map(\.kind), [.current, .favorite], "顺序不因去重改变")
        }

        suite.test("query filters chips but keeps the current folder first") {
            let favorites = [item(1, "/Users/dunhou/Docs/Alpha", "Alpha", favorite: true),
                             item(2, "/Users/dunhou/Docs/Beta", "Beta", favorite: true)]
            let chips = OverlayBarLayout.chips(currentPath: "/Users/dunhou/Project",
                                               favorites: favorites, finderSidebar: [], recent: [],
                                               query: "beta")
            try expectEqual(chips.map(\.title), ["Project", "Beta"], "当前目录常驻 + 匹配项")
        }

        suite.test("overflow menu has settings, pin current, copy path, close overlay") {
            try expectEqual(OverlayBarLayout.menuActions(hasCurrentPath: true),
                            [.settings, .pinCurrentFolder, .copyPath, .closeOverlay], "菜单顺序")
            try expectEqual(OverlayBarLayout.menuActions(hasCurrentPath: false),
                            [.settings, .closeOverlay], "没有当前目录时不提供 pin/copy")
            for action in OverlayBarMenuAction.allCases {
                try expect(!action.title(language: .zhHans).isEmpty, "\(action) 中文标题")
                try expect(!action.title(language: .en).isEmpty, "\(action) 英文标题")
            }
        }

        suite.test("shortcut hint is shown on the bar and hidden in side mode") {
            try expectEqual(OverlayBarLayout.showsShortcutHint(mode: .bottom), true, "bottom")
            try expectEqual(OverlayBarLayout.showsShortcutHint(mode: .top), true, "top")
            try expectEqual(OverlayBarLayout.showsShortcutHint(mode: .auto), true, "auto 解析后是横栏")
            try expectEqual(OverlayBarLayout.showsShortcutHint(mode: .side), false, "侧栏隐藏")
            try expectEqual(OverlayBarLayout.shortcutHint, "⌘⇧G", "真实跳转快捷键")
        }
    }
}
