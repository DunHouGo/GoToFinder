import Foundation
import GoToFinderKit

/// 无面板全局浮层：热键预设、会话互斥、动作语义、齿轮命中、内容合并、热键状态。
enum GlobalOverlayTests {
    private static func item(id: Int64 = 1, favorite: Bool = false, missing: Bool = false) -> FolderSuggestion {
        FolderSuggestion(id: id, path: "/Users/dunhou/Desktop", displayName: "Desktop",
                         score: 0, visitCount: 1, lastVisited: nil,
                         isFavorite: favorite, isAppMemory: false, isMissing: missing)
    }

    static func register(_ suite: TestSuite) {
        suite.test("global overlay hotkey defaults to Option-G with three presets") {
            try expectEqual(GlobalOverlayHotkey.defaultValue, .optionG, "默认 ⌥G")
            try expectEqual(GlobalOverlayHotkey.allCases.count, 3, "三个预设")
            for preset in GlobalOverlayHotkey.allCases {
                try expectEqual(preset.keyCode, 5, "所有预设都用 G 键位")
            }
            try expectEqual(GlobalOverlayHotkey.optionG.carbonModifiers, 2048, "⌥ = optionKey")
            try expectEqual(GlobalOverlayHotkey.controlG.carbonModifiers, 4096, "⌃ = controlKey")
            try expectEqual(GlobalOverlayHotkey.optionShiftG.carbonModifiers, 2560, "⌥⇧ = optionKey + shiftKey")
            try expectEqual(GlobalOverlayHotkey.optionG.displayName, "⌥G", "显示文案")
            try expectEqual(GlobalOverlayHotkey(rawValue: "optionShiftG"), .optionShiftG, "从设置值还原")
            try expectNil(GlobalOverlayHotkey(rawValue: "nope"), "未知值返回 nil")
        }

        suite.test("session state keeps only one overlay and isolates panel close") {
            var state = OverlaySessionState()
            try expectNil(state.beginPanel(), "首个面板会话直接接管")
            try expect(!state.beginGlobal(), "面板浮层可见时拒绝第二个浮层")
            try expect(!state.end(.global), "别的会话的关闭通知不能误伤面板浮层")
            try expect(state.end(.panel), "面板关闭结束面板会话")
            try expect(state.beginGlobal(), "没有面板时可以唤起全局浮层")
            try expectEqual(state.beginPanel(), .global, "面板出现必须顶掉无面板浮层")
            try expect(state.end(.panel), "面板关闭结束面板会话")
            try expect(state.beginGlobal(), "面板关闭后仍能再次唤起无面板浮层")
            try expect(state.end(.global), "热键再按一次关闭无面板浮层")
        }

        suite.test("global mode activates in Finder and says so in the footer") {
            try expectEqual(OverlaySessionMode.panel.activationTarget, .panel, "有面板时跳转面板")
            try expectEqual(OverlaySessionMode.global.activationTarget, .finder, "无面板时用 Finder 打开")
            let hint = OverlayHint.footer(mode: .global, clickMode: .singleJump)
            try expect(hint.contains("Finder"), "无面板提示必须写明在 Finder 打开")
            try expect(hint.contains("Esc"), "关闭方式写进提示")
            try expect(!OverlayHint.footer(mode: .panel, clickMode: .singleJump).contains("Finder"),
                       "有面板的提示不应提到 Finder")
            let doubleHint = OverlayHint.footer(mode: .global, clickMode: .doubleJump)
            try expect(doubleHint.contains("双击"), "双击模式下写明双击才打开")
        }

        suite.test("gear hit wins over row tolerance so it never triggers a jump") {
            let gear = CGRect(x: 280, y: 6, width: 18, height: 18)
            // 行矩形故意与齿轮重叠，验证齿轮优先级：命中齿轮绝不能落到行上。
            let rows = [OverlayRowRect(id: 7, rect: CGRect(x: 8, y: 2, width: 304, height: 24))]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 289, y: 15),
                                                       rows: rows, gear: gear),
                            .gear, "齿轮优先于行命中")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 20, y: 15),
                                                       rows: rows, gear: gear),
                            .row(7), "齿轮之外仍是行")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 20, y: 100),
                                                       rows: rows, gear: gear),
                            .none, "空白区域不命中")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 289, y: 15),
                                                       rows: rows, gear: nil),
                            .row(7), "没有齿轮矩形时退回普通行命中")
        }

        suite.test("secondary ellipsis button wins over rows and sits below the gear") {
            let gear = CGRect(x: 262, y: 13, width: 18, height: 18)
            let menu = CGRect(x: 284, y: 13, width: 16, height: 18)
            // 行矩形覆盖整个横栏：两个按钮都必须先于行命中。
            let rows = [OverlayRowRect(id: 7, rect: CGRect(x: 8, y: 4, width: 300, height: 36))]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 292, y: 22),
                                                       rows: rows, gear: gear, menu: menu),
                            .menu, "次级按钮优先于行")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 271, y: 22),
                                                       rows: rows, gear: gear, menu: menu),
                            .gear, "齿轮仍优先于次级按钮")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 20, y: 22),
                                                       rows: rows, gear: gear, menu: menu),
                            .row(7), "按钮之外才是行")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 292, y: 22),
                                                       rows: rows, gear: gear, menu: nil),
                            .row(7), "没有次级按钮时退回行命中")
        }

        suite.test("undo hit wins over gear and rows while the window is open") {
            let undo = CGRect(x: 300, y: 318, width: 32, height: 16)
            let gear = CGRect(x: 280, y: 6, width: 18, height: 18)
            // 行矩形故意与撤销矩形重叠：撤销必须最优先，否则会触发新跳转。
            let rows = [OverlayRowRect(id: 7, rect: CGRect(x: 8, y: 310, width: 304, height: 24))]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 306, y: 326),
                                                       rows: rows, gear: gear, undo: undo),
                            .undo, "撤销优先于行")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 289, y: 15),
                                                       rows: rows, gear: gear, undo: undo),
                            .gear, "撤销矩形之外仍是齿轮")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 306, y: 326),
                                                       rows: rows, gear: gear, undo: nil),
                            .row(7), "没有撤销时退回行命中")
        }

        suite.test("context menu offers Settings… without breaking existing actions") {
            try expectEqual(OverlayContextAction.settings.title, "Settings…", "菜单项保持英文原词")
            let actions = OverlayContextMenu.actions(for: item())
            try expect(actions.contains(.settings), "右键菜单包含 Settings…")
            try expectEqual(actions.last, .settings, "Settings… 放在最后")
            try expect(actions.contains(.copyPath), "已有动作保留")
        }

        suite.test("global content merges favorites app memory and recent with exclusions") {
            let rules = ExclusionRules(folderEntries: ["/Users/shared/private"],
                                       extensionEntries: [])
            let favorites = [GlobalOverlayEntry(path: "/Users/shared/Fav")]
            let appMemory = [GlobalOverlayEntry(path: "/Users/shared/App", visits: 2,
                                                lastVisited: Date(timeIntervalSince1970: 100))]
            let recent = [
                GlobalOverlayEntry(path: "/Users/shared/Fav", visits: 3,
                                   lastVisited: Date(timeIntervalSince1970: 200)),
                GlobalOverlayEntry(path: "/Users/shared/private/deep", visits: 1),
                GlobalOverlayEntry(path: "/Users/shared/Recent", visits: 4)
            ]
            let items = GlobalOverlayContent.suggestions(favorites: favorites,
                                                         appMemory: appMemory,
                                                         recent: recent,
                                                         exclusions: rules)
            try expectEqual(items.count, 3, "排除目录被丢弃，收藏与最近同一路径去重")
            let sections = SuggestionGrouping.sections(items)
            try expectEqual(sections.favorites.map(\.path), ["/Users/shared/Fav"], "FAVORITES")
            try expectEqual(sections.app.map(\.path), ["/Users/shared/App"], "THIS APP")
            try expectEqual(sections.recent.map(\.path), ["/Users/shared/Recent"], "RECENT")
            try expect(!items.contains { $0.path.contains("/private/") }, "排除目录整棵子树不出现")
            try expect(items.allSatisfy { $0.id < 0 }, "全局项使用负数临时 id，避免与数据库 id 冲突")
        }

        suite.test("hotkey status reports the real register code and suggests an alternative") {
            let failed = HotKeyRegistrationStatus(handlerStatus: 0, registerStatus: -9878)
            try expect(!failed.isRegistered, "非零 register 视为失败")
            try expect(failed.summary.contains("register=-9878"), "设置页可以看到真实 register 码")
            try expectEqual(GlobalOverlayHotkeyAdvice.suggestion(for: .optionG), .controlG,
                            "被占用时给出替代快捷键")
        }

        suite.test("retry copy dismiss and clear-query hits win over input and rows") {
            let input = CGRect(x: 0, y: 0, width: 320, height: 34)
            let clear = CGRect(x: 210, y: 8, width: 16, height: 16)
            let retry = CGRect(x: 220, y: 50, width: 44, height: 28)
            let copy = CGRect(x: 268, y: 50, width: 44, height: 28)
            let dismiss = CGRect(x: 290, y: 8, width: 28, height: 28)
            let rows = [OverlayRowRect(id: 1, rect: CGRect(x: 8, y: 45, width: 304, height: 36))]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 218, y: 16),
                                                       rows: rows, gear: nil,
                                                       input: input, clearQuery: clear),
                            .clearQuery, "clear button inside header wins over input area")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 240, y: 64),
                                                       rows: rows, gear: nil,
                                                       retry: retry, copyPath: copy),
                            .retry, "retry wins over row")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 280, y: 64),
                                                       rows: rows, gear: nil,
                                                       retry: retry, copyPath: copy),
                            .copyPath, "copyPath wins over row")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 300, y: 16),
                                                       rows: rows, gear: nil,
                                                       input: input, dismissFeedback: dismiss),
                            .dismissFeedback, "dismiss wins over input")
        }

        suite.test("overflow hit wins over rows and is disabled while feedback banner is shown") {
            let overflow = CGRect(x: 240, y: 8, width: 32, height: 24)
            let rows = [OverlayRowRect(id: 1, rect: CGRect(x: 8, y: 4, width: 300, height: 32))]
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 256, y: 20),
                                                       rows: rows, gear: nil,
                                                       overflow: overflow),
                            .overflow, "overflow +N button wins over rows when active")
            try expectEqual(OverlayChromeHitTesting.hit(point: CGPoint(x: 256, y: 20),
                                                       rows: [], gear: nil,
                                                       overflow: nil),
                            .none, "stale overflow rect must be suppressed during feedback banner")
            try expect(OverlayChromeHitTesting.shouldEnableClearQuery(query: "", markedText: "ni"),
                       "clear button stays clickable when IME markedText is active even if query is empty")
            try expect(!OverlayChromeHitTesting.shouldEnableClearQuery(query: "", markedText: ""),
                       "clear button stays disabled when both query and markedText are empty")
        }
    }
}
