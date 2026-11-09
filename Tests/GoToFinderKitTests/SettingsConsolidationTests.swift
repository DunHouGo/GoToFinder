import Foundation
import GoToFinderKit

/// 设置项收敛：旧的两个独立入口（热键常开 + 可选双击 Ctrl）合并成一个“唤起方式”单选，
/// 横栏间距去掉用户可调。旧键必须能被读出来再迁走，不能静默丢掉用户原来的选择。
enum SettingsConsolidationTests {
    private static func defaults(_ tag: String) -> UserDefaults {
        UserDefaults(suiteName: "gtf-consolidation-\(tag)-\(UUID().uuidString)")!
    }

    static func register(_ suite: TestSuite) {
        suite.test("quick search activation defaults to the hotkey only") {
            let settings = AppSettings(defaults: defaults("default"))
            try expectEqual(settings.quickSearchInvocation, .hotkey, "默认只开热键")
            try expect(settings.quickSearchInvocation.usesHotkey, "热键应生效")
            try expect(!settings.quickSearchInvocation.usesDoubleControl, "双击 Ctrl 默认关闭")
        }

        suite.test("legacy double control on migrates to both triggers") {
            let defaults = defaults("legacy-on")
            defaults.set(true, forKey: "quickSearchDoubleControl")
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.quickSearchInvocation, .both,
                            "旧版开双击 Ctrl 时热键仍然可用，迁移必须保留热键")
        }

        suite.test("legacy double control off migrates to the hotkey only") {
            let defaults = defaults("legacy-off")
            defaults.set(false, forKey: "quickSearchDoubleControl")
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.quickSearchInvocation, .hotkey, "旧版关闭双击 Ctrl")
        }

        suite.test("explicit activation wins over the legacy flag") {
            let defaults = defaults("explicit")
            defaults.set(true, forKey: "quickSearchDoubleControl")
            defaults.set(QuickSearchInvocation.hotkey.rawValue, forKey: "quickSearchInvocation")
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.quickSearchInvocation, .hotkey, "新键已存在时不再看旧键")
        }

        suite.test("legacy migration is idempotent and removes the old key") {
            let defaults = defaults("migrate")
            defaults.set(true, forKey: "quickSearchDoubleControl")
            AppSettings(defaults: defaults).migrateLegacySettings()
            try expectEqual(defaults.string(forKey: "quickSearchInvocation"),
                            QuickSearchInvocation.both.rawValue, "迁移结果落盘")
            try expectNil(defaults.object(forKey: "quickSearchDoubleControl"),
                          "旧键迁走后就该清掉，避免以后又被读到")

            AppSettings(defaults: defaults).migrateLegacySettings()
            try expectEqual(defaults.string(forKey: "quickSearchInvocation"),
                            QuickSearchInvocation.both.rawValue, "重复执行不改变结果")
        }

        suite.test("dirty legacy values fall back to the default instead of crashing") {
            let defaults = defaults("dirty")
            defaults.set("yes", forKey: "quickSearchDoubleControl")
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.quickSearchInvocation, .hotkey, "非布尔脏值按未开启处理")

            defaults.set("nonsense", forKey: "quickSearchInvocation")
            try expectEqual(settings.quickSearchInvocation, .hotkey, "未知枚举值回退默认")
        }

        suite.test("bar gap is fixed at 6 points and ignores stored junk") {
            let defaults = defaults("gap")
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.overlayBarGap, OverlayPlacement.dialogGap, "固定间距")
            try expectEqual(settings.overlayBarGap, 6, "固定 6pt")

            defaults.set(0, forKey: "overlayBarGap")
            try expectEqual(settings.overlayBarGap, 6, "旧值 0 被忽略")
            defaults.set(16, forKey: "overlayBarGap")
            try expectEqual(settings.overlayBarGap, 6, "旧值 16 被忽略")
            defaults.set("abc", forKey: "overlayBarGap")
            try expectEqual(settings.overlayBarGap, 6, "类型脏数据不报错也不生效")
        }
    }
}
