import Foundation
import GoToFinderKit

/// 中英文文案表、语言切换与设置页 tab 结构。
enum LocalizationTests {
    static func register(_ suite: TestSuite) {
        suite.test("every key has non-empty zh-Hans and en translations") {
            let keys = Set(L10nKey.allCases)
            let zh = L10n.allTranslations(for: .zhHans)
            let en = L10n.allTranslations(for: .en)
            try expectEqual(Set(zh.keys), keys, "中文缺键：\(keys.subtracting(zh.keys))")
            try expectEqual(Set(en.keys), keys, "英文缺键：\(keys.subtracting(en.keys))")
            for key in L10nKey.allCases {
                let z = zh[key] ?? ""
                let e = en[key] ?? ""
                try expect(!z.isEmpty, "\(key.rawValue) 中文为空")
                try expect(!e.isEmpty, "\(key.rawValue) 英文为空")
                try expect(z != key.rawValue, "\(key.rawValue) 中文回退成 key 字面量")
                try expect(e != key.rawValue, "\(key.rawValue) 英文回退成 key 字面量")
            }
        }

        suite.test("language resolution and switching return expected strings") {
            try expectEqual(L10n.resolve(.system, preferred: ["zh-Hans-CN"]), .zhHans, "系统中文")
            try expectEqual(L10n.resolve(.system, preferred: ["en-US"]), .en, "系统英文")
            try expectEqual(L10n.resolve(.en, preferred: ["zh-Hans"]), .en, "显式英文优先")
            try expectEqual(L10n.t(.menuSettings, language: .zhHans), "设置…", "中文菜单")
            try expectEqual(L10n.t(.menuSettings, language: .en), "Settings…", "英文菜单")
            try expectEqual(L10n.t(.tabGeneral, language: .zhHans), "通用", "中文 tab")
            try expectEqual(L10n.t(.tabGeneral, language: .en), "General", "英文 tab")
            try expectEqual(L10n.t(.overlayFooterGlobalSingle, language: .zhHans),
                            "单击在 Finder 中打开该目录 · ↑↓ 选择 · Return 打开 · Esc 关闭", "中文提示")
            try expect(L10n.t(.overlayFooterGlobalSingle, language: .en).contains("Finder"), "英文提示")
        }

        suite.test("settings tabs are the five fixed pages") {
            try expectEqual(SettingsTab.allCases,
                            [.general, .behavior, .memory, .permissions, .diagnostics], "五个固定 tab")
            for tab in SettingsTab.allCases {
                try expect(!tab.title(language: .zhHans).isEmpty, "\(tab) 中文标题")
                try expect(!tab.title(language: .en).isEmpty, "\(tab) 英文标题")
            }
            let zhTitles = Set(SettingsTab.allCases.map { $0.title(language: .zhHans) })
            try expectEqual(zhTitles.count, SettingsTab.allCases.count, "中文 tab 标题不能重复")
        }

        suite.test("menu and overlay strings are localized") {
            try expectEqual(AppMenuAction.openLogs.title(language: .en), "Open log folder", "英文菜单")
            try expectEqual(AppMenuAction.quit.title(language: .zhHans), "退出 GoToFinder", "中文菜单")
            try expect(L10n.t(.overlayLoading, language: .en).contains("Reading"), "英文加载态")
            try expect(L10n.t(.errorAccessibility, language: .zhHans).contains("辅助功能"), "中文错误")
        }

        suite.test("quick search labels distinguish folder navigation from app launch") {
            try expectEqual(L10n.t(.quickFoldersMode, language: .zhHans), "目录", "中文目录模式")
            try expectEqual(L10n.t(.quickApplicationsMode, language: .zhHans), "App", "中文应用模式")
            try expectEqual(L10n.t(.quickApplicationsMode, language: .en), "Apps", "英文应用模式")
            try expectEqual(L10n.t(.quickLaunchBadge, language: .zhHans), "启动", "中文启动标记")
            try expectEqual(L10n.t(.quickApplicationsEmpty, language: .en), "No matching apps", "英文空结果")
        }
    }
}
