import Foundation
import GoToFinderKit

/// 设置项 → 运行时动作的映射必须可验证：UI 写入键之后，App 层照着这张表执行，
/// 而不是依赖 `UserDefaults.didChangeNotification` 的隐式行为。
enum SettingsChangePlanTests {
    static func register(_ suite: TestSuite) {
        suite.test("hotkey keys request re-registration") {
            try expectEqual(SettingsChangePlan.effects(forKey: "quickSearchHotkey"), [.reRegisterHotkeys],
                            "quick search hotkey")
            try expectEqual(SettingsChangePlan.effects(forKey: "globalOverlayHotkey"), [.reRegisterHotkeys],
                            "global overlay hotkey")
        }

        suite.test("layout and trigger changes apply immediately") {
            try expectEqual(SettingsChangePlan.effects(forKey: "overlayPlacementMode"), [.repositionOverlay],
                            "placement")
            try expectEqual(SettingsChangePlan.effects(forKey: "quickSearchInvocation"), [.reRegisterHotkeys],
                            "quick search invocation")
        }

        suite.test("click mode applies immediately") {
            try expectEqual(SettingsChangePlan.effects(forKey: "overlayClickMode"), [.applyClickMode],
                            "click mode")
        }

        suite.test("candidate-affecting keys refresh the open panel") {
            try expectEqual(SettingsChangePlan.effects(forKey: "showFinderSidebar"), [.refreshPanelCandidates],
                            "finder sidebar group")
            // 排除规则不在 UserDefaults，用合成键名触发同一刷新动作。
            try expectEqual(SettingsChangePlan.effects(forKey: SettingsChangePlan.exclusionsKey),
                            [.refreshPanelCandidates],
                            "exclusions")
        }

        suite.test("retention change prunes history immediately") {
            try expectEqual(SettingsChangePlan.effects(forKey: "historyRetentionDays"), [.pruneHistory],
                            "retention")
        }

        suite.test("surface opacity redraws the visible overlay") {
            try expectEqual(SettingsChangePlan.effects(forKey: "overlaySurfaceOpacityPercent"),
                            [.refreshOverlayAppearance], "opacity")
        }

        suite.test("dock and language apply live") {
            try expectEqual(SettingsChangePlan.effects(forKey: "showInDock"), [.applyDockPolicy],
                            "dock")
            try expectEqual(SettingsChangePlan.effects(forKey: "appLanguage"), [.relocalize],
                            "language")
        }

        suite.test("panel filtering and auto jump keys are applied at use time") {
            // 这两项在每次输入/每次面板决策时读取，不需要额外的运行时动作。
            try expectEqual(SettingsChangePlan.effects(forKey: "typeToFilterPanel"), [],
                            "type to filter")
            try expectEqual(SettingsChangePlan.effects(forKey: "autoJumpEnabled"), [],
                            "auto jump enabled")
            try expectEqual(SettingsChangePlan.effects(forKey: "autoJumpPriority"), [],
                            "auto jump priority")
            try expectEqual(SettingsChangePlan.effects(forKey: "autoJumpFreshnessMinutes"), [],
                            "auto jump freshness")
        }

        suite.test("unrelated keys are no-ops") {
            try expectEqual(SettingsChangePlan.effects(forKey: "diagnosticsEnabled"), [],
                            "diagnostics read per write")
            try expectEqual(SettingsChangePlan.effects(forKey: "not-a-setting"), [],
                            "unknown key")
        }
    }
}
