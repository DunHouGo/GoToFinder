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
        suite.test("chips start with the panel current folder, then sidebar, favorites, recent, app") {
            let chips = OverlayBarLayout.chips(
                currentPath: "/Users/dunhou/Project",
                favorites: [item(1, "/Users/dunhou/Documents", "Documents", favorite: true)],
                finderSidebar: [item(2, "/Volumes/Work", "Work", finderSidebar: true)],
                recent: [item(3, "/tmp", "tmp")],
                app: [item(4, "/Users/dunhou/Project/Notes", "Notes")])
            try expectEqual(chips.map(\.kind),
                            [.current, .finderSidebar, .favorite, .recent, .app], "chip 顺序")
            try expectEqual(chips.first?.isCurrent, true, "第一个 chip 是当前目录")
            try expectEqual(chips.first?.title, "Project", "当前 chip 用目录名")
            try expectEqual(chips.dropFirst().map(\.isCurrent), [false, false, false, false], "其余不是当前")
        }

        suite.test("chip limit leaves room for 13pt names and the current-folder badge") {
            // 13pt 正文 + 11pt“当前”徽标后，单 chip 约 104pt；估算偏小会把当前 chip 裁掉。
            try expectEqual(OverlayBarLayout.chipLimit(availableWidth: 720), 3, "720pt 横栏")
            try expectEqual(OverlayBarLayout.chipLimit(availableWidth: 900), 5, "900pt 横栏")
            try expectEqual(OverlayBarLayout.chipLimit(availableWidth: 400), 1, "再窄也保留当前目录")
        }

        suite.test("this app group follows the panel app, or the frontmost app without a panel") {
            try expectEqual(OverlayBarLayout.thisAppName(panelApp: "Preview", frontmostApp: "Finder"),
                            "Preview", "有面板取面板 App")
            try expectEqual(OverlayBarLayout.thisAppName(panelApp: nil, frontmostApp: "Finder"),
                            "Finder", "无面板取前台 App")
            try expectEqual(OverlayBarLayout.thisAppName(panelApp: nil, frontmostApp: nil),
                            nil, "两个都没有")
        }

        suite.test("chip set keeps priority order and reports overflow count") {
            let favorites = (1...3).map { item(Int64($0), "/fav/\($0)", "fav\($0)", favorite: true) }
            let sidebar = (4...5).map { item(Int64($0), "/side/\($0)", "side\($0)", finderSidebar: true) }
            let recent = (6...8).map { item(Int64($0), "/recent/\($0)", "recent\($0)") }
            let app = [item(9, "/app/Notes", "Notes")]
            let set = OverlayBarLayout.chipSet(
                currentPath: "/Users/dunhou/Project",
                favorites: favorites, finderSidebar: sidebar, recent: recent, app: app,
                limit: 5)
            try expectEqual(set.visible.map(\.kind),
                            [.current, .finderSidebar, .finderSidebar, .favorite, .favorite],
                            "按 CUR → SIDEBAR → FAVORITES 优先级保留")
            try expectEqual(set.overflowCount, 5, "剩余 1 favorite + 3 recent + 1 app")
            try expectEqual(set.overflow.map(\.kind), [.favorite, .recent, .recent, .recent, .app],
                            "溢出菜单按原顺序")
            try expectEqual(set.visible.count + set.overflow.count, 10, "不丢 chip")
        }

        suite.test("chip set does not show a dangling overflow marker when everything fits") {
            let set = OverlayBarLayout.chipSet(
                currentPath: "/Users/dunhou/Project",
                favorites: [item(1, "/fav", "fav", favorite: true)],
                finderSidebar: [], recent: [], app: [], limit: 8)
            try expectEqual(set.overflowCount, 0, "没有溢出")
            try expectEqual(set.overflow, [], "没有溢出条目")
        }

        suite.test("chip style resolves normal, hover, pressed and keyboard selected states") {
            try expectEqual(OverlayChipStyle.state(isHovered: false, isPressed: false, isSelected: false),
                            .normal, "普通")
            try expectEqual(OverlayChipStyle.state(isHovered: true, isPressed: false, isSelected: false),
                            .hovered, "悬停")
            try expectEqual(OverlayChipStyle.state(isHovered: true, isPressed: true, isSelected: false),
                            .pressed, "按下优先于悬停")
            try expectEqual(OverlayChipStyle.state(isHovered: false, isPressed: false, isSelected: true),
                            .selected, "键盘焦点")
            try expectEqual(OverlayChipStyle.state(isHovered: true, isPressed: false, isSelected: true),
                            .hovered, "悬停先于键盘焦点，但两者 token 仍可区分")
        }

        suite.test("chip style tokens separate hover from keyboard focus and use a pointer cursor") {
            let normal = OverlayChipStyle.tokens(for: .normal)
            let hovered = OverlayChipStyle.tokens(for: .hovered)
            let pressed = OverlayChipStyle.tokens(for: .pressed)
            let selected = OverlayChipStyle.tokens(for: .selected)
            try expectGreaterThanOrEqual(hovered.backgroundOpacity, normal.backgroundOpacity + 0.04, "hover 有浅背景")
            try expectGreaterThanOrEqual(hovered.borderOpacity, normal.borderOpacity + 0.10, "hover 边框加深")
            try expectGreaterThanOrEqual(hovered.shadowOpacity, normal.shadowOpacity + 0.02, "hover 阴影")
            try expectGreaterThanOrEqual(pressed.backgroundOpacity, hovered.backgroundOpacity, "按下更深")
            try expectEqual(hovered.usesPointingHand, true, "悬停指针")
            try expectEqual(normal.usesPointingHand, false, "离开恢复箭头")
            try expectEqual(selected.accentBorder, true, "键盘焦点用强调色边框")
            try expectEqual(hovered.accentBorder, false, "悬停不用强调色，层级可区分")
            try expectEqual(OverlayChipStyle.hoverFadeDuration, 0.12, "120ms 淡入")
        }

        suite.test("chip icons and hit geometry are consistent") {
            try expectEqual(OverlayChipStyle.icon(for: .current), "folder.fill", "当前目录")
            try expectEqual(OverlayChipStyle.icon(for: .favorite), "star.fill", "收藏")
            try expectEqual(OverlayChipStyle.icon(for: .finderSidebar), "sidebar.left", "Finder 侧边栏")
            try expectEqual(OverlayChipStyle.icon(for: .recent), "clock", "最近")
            try expectEqual(OverlayChipStyle.icon(for: .app), "app.badge", "当前 App")
            try expectGreaterThanOrEqual(OverlayChipStyle.minHitHeight, 24, "最小点击高度 ≥ 24pt")
            try expectGreaterThanOrEqual(OverlayChipStyle.verticalPadding, 3, "垂直内边距")
            try expectGreaterThanOrEqual(OverlayChipStyle.horizontalPadding, 7, "水平内边距")
        }

        suite.test("bar uses one radius on all four corners") {
            for mode in [OverlayPlacementMode.bottom, .top, .auto, .side] {
                let radii = OverlayChipStyle.barCornerRadii(mode: mode)
                try expectEqual(radii.topLeading, radii.topTrailing, "\(mode) 上角一致")
                try expectEqual(radii.bottomLeading, radii.bottomTrailing, "\(mode) 下角一致")
                try expectEqual(radii.topLeading, radii.bottomLeading, "\(mode) 四角一致")
                try expectGreaterThanOrEqual(radii.topLeading, 8, "\(mode) 圆角不小于 8")
            }
        }

        suite.test("shortcut keycaps lay out one rounded key per symbol with 2–4pt gaps") {
            let single = OverlayShortcutKeycaps.layout(for: "G")
            try expectEqual(single.keys.map(\.symbol), ["G"], "单键")
            try expectEqual(single.keys.count, 1, "单键数量")
            try expectEqual(single.totalWidth, single.keys[0].width, "单键总宽")
            try expectEqual(single.keySpacing, 3, "键间距 3pt（2–4 范围内）")
            try expectGreaterThanOrEqual(single.gapToLabel, 8, "文字与 keycap ≥ 8pt")
            try expectGreaterThanOrEqual(single.fontSize, 11, "字号 ≥ 11pt")

            let double = OverlayShortcutKeycaps.layout(for: "⌘G")
            try expectEqual(double.keys.map(\.symbol), ["⌘", "G"], "双键")
            try expectEqual(double.totalWidth,
                            double.keys[0].width + double.keys[1].width + double.keySpacing, "双键总宽")
            try expectEqual(double.fits, true, "默认可用宽度足够")

            let triple = OverlayShortcutKeycaps.layout(for: "⌘⇧G")
            try expectEqual(triple.keys.map(\.symbol), ["⌘", "⇧", "G"], "三键")
            try expectEqual(triple.totalWidth,
                            triple.keys.map(\.width).reduce(0, +) + triple.keySpacing * 2, "三键总宽")
        }

        suite.test("shortcut keycaps never compress spacing to zero when width is tight") {
            let layout = OverlayShortcutKeycaps.layout(for: "⌘⇧G", availableWidth: 20)
            try expectGreaterThanOrEqual(layout.keySpacing, 2, "宽度不足也不能压到 0")
            try expectEqual(layout.fits, false, "标记放不下，交给外层换行/截断")
            try expectGreaterThanOrEqual(layout.totalWidth, layout.keys.map(\.width).reduce(0, +), "总宽不缩")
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
            try expectEqual(chips.map(\.kind), [.current, .finderSidebar], "去重保留优先级更高的 FINDER SIDEBAR")
        }

        suite.test("query filters chips but keeps the current folder first") {
            let favorites = [item(1, "/Users/dunhou/Docs/Alpha", "Alpha", favorite: true),
                             item(2, "/Users/dunhou/Docs/Beta", "Beta", favorite: true)]
            let chips = OverlayBarLayout.chips(currentPath: "/Users/dunhou/Project",
                                               favorites: favorites, finderSidebar: [], recent: [],
                                               query: "beta")
            try expectEqual(chips.map(\.title), ["Project", "Beta"], "当前目录常驻 + 匹配项")
        }

        suite.test("bar menu depends on panel, favorite and default context") {
            let panel = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: true,
                                              appName: "Preview", isFavorite: false,
                                              isDefaultForApp: false)
            try expectEqual(OverlayBarLayout.menuActions(context: panel),
                            [.pinCurrentFolder, .setCurrentAsDefault,
                             .copyPath, .settings, .closeOverlay], "有面板 / 非收藏 / 非默认")

            var favorited = panel
            favorited.isFavorite = true
            try expectEqual(OverlayBarLayout.menuActions(context: favorited),
                            [.unpinCurrentFolder, .setCurrentAsDefault,
                             .copyPath, .settings, .closeOverlay], "已是收藏 → Unpin")

            var alreadyDefault = favorited
            alreadyDefault.isDefaultForApp = true
            try expectEqual(OverlayBarLayout.menuActions(context: alreadyDefault),
                            [.unpinCurrentFolder, .copyPath, .settings, .closeOverlay],
                            "已是默认 → 不再重复设置")

            let global = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: false,
                                               appName: nil, isFavorite: false,
                                               isDefaultForApp: false)
            try expectEqual(OverlayBarLayout.menuActions(context: global),
                            [.pinCurrentFolder, .copyPath, .settings, .closeOverlay],
                            "无面板不提供 App 默认目录")

            let noCurrent = OverlayBarMenuContext(hasCurrentPath: false, hasPanel: true,
                                                  appName: "Preview", isFavorite: false,
                                                  isDefaultForApp: false)
            try expectEqual(OverlayBarLayout.menuActions(context: noCurrent),
                            [.settings, .closeOverlay], "没有当前目录时不提供 pin/copy")
        }

        suite.test("bar menu titles distinguish Pin from Set as default") {
            let context = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: true,
                                                appName: "Preview", isFavorite: false,
                                                isDefaultForApp: false)
            try expectEqual(OverlayBarMenuAction.pinCurrentFolder.title(language: .en, context: context),
                            "Pin as favorite", "收藏文案")
            try expectEqual(OverlayBarMenuAction.setCurrentAsDefault.title(language: .en, context: context),
                            "Set as default for Preview", "默认目录文案带 App 名")
            try expectEqual(OverlayBarMenuAction.setCurrentAsDefault.title(language: .zhHans, context: context),
                            "设为 Preview 的默认目录", "中文默认目录文案")
            for action in OverlayBarMenuAction.allCases {
                try expect(!action.title(language: .zhHans, context: context).isEmpty,
                           "\(action) 中文标题")
                try expect(!action.title(language: .en, context: context).isEmpty,
                           "\(action) 英文标题")
            }
        }

        suite.test("bar chip context menu offers Pin and Set as default for the app") {
            let context = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: true,
                                                appName: "Preview", isFavorite: false,
                                                isDefaultForApp: false)
            let actions = OverlayContextMenu.actions(for: item(1, "/tmp", "tmp"),
                                                     context: context)
            try expect(actions.contains(.pin), "任意 chip 可以 Pin")
            try expect(actions.contains(.setAsDefault), "任意 chip 可以设为该 App 默认目录")
            try expectEqual(actions.first, .pin, "Pin 在第一位")
            var favorite = context
            favorite.isFavorite = true
            try expectEqual(OverlayContextMenu.actions(for: item(1, "/tmp", "tmp", favorite: true),
                                                       context: favorite).first, .unpin, "已收藏 → Unpin")
            let global = OverlayBarMenuContext(hasCurrentPath: true, hasPanel: false,
                                               appName: nil, isFavorite: false,
                                               isDefaultForApp: false)
            try expect(!OverlayContextMenu.actions(for: item(1, "/tmp", "tmp"),
                                                  context: global).contains(.setAsDefault),
                       "无面板不提供 App 默认目录")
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
