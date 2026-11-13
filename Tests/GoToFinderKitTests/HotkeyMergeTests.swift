import Foundation
import GoToFinderKit

/// 两个热键合并：保留快速搜索热键，旧的无面板浮层热键按修饰键迁移过来。
enum HotkeyMergeTests {
    static func register(_ suite: TestSuite) {
        suite.test("legacy overlay hotkey migrates to the retained quick search key") {
            let defaults = UserDefaults(suiteName: "HotkeyMerge-\(UUID().uuidString)")!
            defaults.set("controlG", forKey: "globalOverlayHotkey")
            let settings = AppSettings(defaults: defaults)

            settings.migrateLegacySettings()

            try expectEqual(settings.quickSearchHotkeyBinding.displayName, "⌃Space",
                            "⌃G 必须迁移成 ⌃Space，而不是被静默丢掉")
            try expectNil(defaults.string(forKey: "globalOverlayHotkey"),
                          "迁移后要删掉旧键")
        }

        suite.test("an explicit quick search hotkey wins the merge") {
            let defaults = UserDefaults(suiteName: "HotkeyMerge-\(UUID().uuidString)")!
            defaults.set("commandShiftSpace", forKey: "quickSearchHotkey")
            defaults.set("controlG", forKey: "globalOverlayHotkey")
            let settings = AppSettings(defaults: defaults)

            settings.migrateLegacySettings()

            try expectEqual(settings.quickSearchHotkeyBinding,
                            HotkeyBinding(keyCode: 49, modifiers: [.command, .shift]),
                            "用户已经改过的快速搜索热键不能被旧浮层热键覆盖")
            try expectNil(defaults.string(forKey: "globalOverlayHotkey"),
                          "旧键仍要清理")
        }

        suite.test("hotkey merge is idempotent and falls back to the default") {
            let defaults = UserDefaults(suiteName: "HotkeyMerge-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)

            settings.migrateLegacySettings()
            try expectEqual(settings.quickSearchHotkeyBinding.displayName, "⌥Space", "没有旧键时用默认 ⌥Space")
            settings.migrateLegacySettings()
            try expectEqual(settings.quickSearchHotkeyBinding.displayName, "⌥Space", "重复迁移不改变结果")
        }

        suite.test("every legacy overlay key keeps its modifiers") {
            try expectEqual(HotkeyMerge.quickSearchPreset(forLegacyOverlay: "optionG"), .optionSpace,
                            "⌥G → ⌥Space")
            try expectEqual(HotkeyMerge.quickSearchPreset(forLegacyOverlay: "controlG"), .controlSpace,
                            "⌃G → ⌃Space")
            try expectEqual(HotkeyMerge.quickSearchPreset(forLegacyOverlay: "optionShiftG"),
                            .optionShiftSpace, "⌥⇧G → ⌥⇧Space")
            try expectNil(HotkeyMerge.quickSearchPreset(forLegacyOverlay: "bogus"),
                          "未知旧值不能生成非法热键")
        }

        suite.test("the removed overlay hotkey no longer requests re-registration") {
            try expectEqual(SettingsChangePlan.effects(forKey: "globalOverlayHotkey"), [],
                            "旧键已迁移，不应再触发注册")
            try expectEqual(SettingsChangePlan.effects(forKey: "quickSearchHotkey"),
                            [.reRegisterHotkeys], "唯一的热键键位仍然立即重新注册")
        }
    }
}
