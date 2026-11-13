import Foundation
import GoToFinderKit

enum QuickSearchSettingsTests {
    static func register(_ suite: TestSuite) {
        suite.test("hotkey presets expose the space key and expected modifiers") {
            try expectEqual(QuickSearchHotkey.defaultValue, .optionSpace, "默认 ⌥Space")
            for preset in QuickSearchHotkey.allCases {
                try expectEqual(preset.keyCode, 49, "所有预设都用 Space 键位")
            }
            try expectEqual(QuickSearchHotkey.optionSpace.carbonModifiers, 2048, "⌥ = optionKey")
            try expectEqual(QuickSearchHotkey.controlSpace.carbonModifiers, 4096, "⌃ = controlKey")
            try expectEqual(QuickSearchHotkey.commandShiftSpace.carbonModifiers, 768, "⌘⇧ = cmdKey + shiftKey")
            try expectEqual(QuickSearchHotkey.optionSpace.displayName, "⌥Space", "显示文案")
            try expectEqual(QuickSearchHotkey(rawValue: "commandShiftSpace"), .commandShiftSpace, "从设置值还原")
            try expectNil(QuickSearchHotkey(rawValue: "nope"), "未知值返回 nil")
        }

        suite.test("quick search settings default to Listary behaviour") {
            let defaults = UserDefaults(suiteName: "QuickSearchSettings-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expect(settings.typeToFilterPanel, "Type-to-filter 默认开启")
            try expectEqual(settings.quickSearchHotkeyBinding.displayName, "⌥Space", "默认热键 ⌥Space")
            try expect(!settings.quickSearchInvocation.usesDoubleControl, "双击 Ctrl 默认关闭")
            try expectNil(settings.legacyScanDepthCap, "没有旧设置时扫描深度完全自动")
        }

        suite.test("legacy scan depth is clamped to one through three") {
            let defaults = UserDefaults(suiteName: "QuickSearchDepth-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            defaults.set(0, forKey: "quickSearchScanDepth")
            try expectEqual(settings.legacyScanDepthCap, 1, "下限 1")
            defaults.set(9, forKey: "quickSearchScanDepth")
            try expectEqual(settings.legacyScanDepthCap, 3, "上限 3")
            settings.quickSearchHotkeyBinding = HotkeyBinding(keyCode: 49, modifiers: [.command, .shift])
            try expectEqual(settings.quickSearchHotkeyBinding,
                            HotkeyBinding(keyCode: 49, modifiers: [.command, .shift]), "热键持久化")
        }

        suite.test("sync state clears the panel on hide and show") {
            var state = PanelSearchSyncState()
            try expectEqual(state.plan(for: "doc"), "doc", "输入写入面板")
            state.markWritten("doc")
            try expectNil(state.plan(for: "doc"), "相同关键字不重复写")
            try expectEqual(state.plan(for: ""), "", "清空关键字写空串")
            try expectEqual(state.planForHide(), "", "浮层关闭必须清空面板搜索框")
            try expectEqual(state.planForShow(), "", "重新打开前也要清空，避免残留过滤")
        }

        suite.test("Finder sidebar import stays available when favorites are empty") {
            let empty = FavoriteManagementActions.available(favoriteCount: 0)
            try expect(empty.contains(.importFinderSidebar), "first Finder import must be reachable")
            try expect(!empty.contains(.clearFavorites), "empty favorites have nothing to clear")

            let populated = FavoriteManagementActions.available(favoriteCount: 2)
            try expect(populated.contains(.importFinderSidebar), "additional Finder paths remain importable")
            try expect(populated.contains(.clearFavorites), "clear is available with saved favorites")
        }
    }
}
