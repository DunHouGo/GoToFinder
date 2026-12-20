import Foundation
import GoToFinderKit

/// 菜单栏与设置分组：条目顺序、版本号显示、分组完整性。
enum AppChromeTests {
    static func register(_ suite: TestSuite) {
        suite.test("menu bar groups commands and puts quit last") {
            let items = AppMenu.items(version: "1.4.0",
                                      hotkeyStatus: "Hotkey: ⌘⇧G",
                                      language: .en)
            try expectEqual(items.compactMap(\.action),
                            [.quickSearch, .openSettings, .openLogs, .cleanupPanels,
                             .testDialog, .diagnose, .quit], "动作顺序")
            try expectEqual(items.last?.action, .quit, "退出必须在最后")
            try expectEqual(items.filter(\.isSeparator).count, 3, "三处分隔线")
            try expect(items.contains { $0.title.contains("1.4.0") && $0.action == nil },
                       "必须显示版本号且不可点击：\(items.map(\.title))")
            let hotkeyIndex = items.firstIndex { $0.title == "Hotkey: ⌘⇧G" }
            try expectNotNil(hotkeyIndex, "热键状态不可点击但要可见")
            if let hotkeyIndex {
                try expect(hotkeyIndex < items.count - 1, "热键状态在退出之前")
            }
        }

        suite.test("settings uses the standard command-comma shortcut") {
            try expectEqual(AppMenuAction.openSettings.keyEquivalent, ",", "设置用 ⌘, ")
            try expectEqual(AppMenuAction.openLogs.keyEquivalent, "", "其它项不抢快捷键")
        }

        suite.test("missing version still yields a version row") {
            let items = AppMenu.items(version: nil, language: .en)
            try expect(items.contains { $0.title.hasPrefix("Version") }, "无版本号时也要有占位：\(items.map(\.title))")
            let zhItems = AppMenu.items(version: nil, language: .zhHans)
            try expect(zhItems.contains { $0.title.hasPrefix("版本") }, "中文占位：\(zhItems.map(\.title))")
        }

        suite.test("dynamic quick sections insert before the separator before quit") {
            let items = AppMenu.items(version: "1.4.0", language: .en)
            let quitIndex = items.firstIndex { $0.action == .quit }
            try expectNotNil(quitIndex, "必须有退出项")
            guard let quitIndex else { return }
            let index = StatusMenuOrdering.quickSectionInsertionIndex(
                isSeparator: items.map(\.isSeparator), before: quitIndex)
            try expectEqual(index, items.count - 2, "插在退出前那条分隔线之前")
            guard let index else { return }

            // 模拟 menuWillOpen：分隔线 + 收藏/最近两项插到 boundary 处。
            var modeled = items
            modeled.insert(.separator, at: index)
            modeled.insert(AppMenuItem(title: "Favorites", action: nil), at: index + 1)
            modeled.insert(AppMenuItem(title: "Recent", action: nil), at: index + 2)
            try expectEqual(modeled.last?.action, .quit, "退出仍是最末一项")
            try expect(modeled[index].isSeparator, "动态分组前有自己的分隔线")
            try expect(modeled[modeled.count - 2].isSeparator, "退出前仍是分隔线")
        }

        suite.test("settings captions never fall below the 11pt floor") {
            try expectGreaterThanOrEqual(SettingsTypography.captionSize,
                                         OverlayTypography.minimumSize)
            try expectEqual(SettingsTypography.readable(10), 11, accuracy: 0.001, "10pt 抬到 11")
            try expectEqual(SettingsTypography.readable(12), 12, accuracy: 0.001, "够大的不改")
        }

        suite.test("settings sections are complete and ordered") {
            try expectEqual(SettingsTab.allCases,
                            [.general, .behavior, .memory, .permissions, .diagnostics], "五页顺序")
            for tab in SettingsTab.allCases {
                try expect(!tab.title(language: .zhHans).isEmpty, "\(tab) 中文标题")
                try expect(!tab.title(language: .en).isEmpty, "\(tab) 英文标题")
            }
        }
    }
}
