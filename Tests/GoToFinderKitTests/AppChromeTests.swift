import Foundation
import GoToFinderKit

/// 菜单栏与设置分组：条目顺序、版本号显示、分组完整性。
enum AppChromeTests {
    static func register(_ suite: TestSuite) {
        suite.test("menu bar exposes settings, logs, cleanup and quit in order") {
            let items = AppMenu.items(version: "1.4.0", language: .en)
            let actions = items.compactMap(\.action)
            try expectEqual(actions, [.openSettings, .openLogs, .cleanupPanels, .quit], "动作顺序")
            try expect(items.contains { $0.title.contains("1.4.0") && $0.action == nil },
                       "必须显示版本号且不可点击：\(items.map(\.title))")
        }

        suite.test("missing version still yields a version row") {
            let items = AppMenu.items(version: nil, language: .en)
            try expect(items.contains { $0.title.hasPrefix("Version") }, "无版本号时也要有占位：\(items.map(\.title))")
            let zhItems = AppMenu.items(version: nil, language: .zhHans)
            try expect(zhItems.contains { $0.title.hasPrefix("版本") }, "中文占位：\(zhItems.map(\.title))")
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
