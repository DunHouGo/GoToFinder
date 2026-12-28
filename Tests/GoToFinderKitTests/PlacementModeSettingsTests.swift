import Foundation
import GoToFinderKit

/// 浮层位置三态之外的持久化：默认 auto、写入读回、脏值回退。
enum PlacementModeSettingsTests {
    static func register(_ suite: TestSuite) {
        suite.test("placement mode defaults to auto and persists") {
            let name = "gtf-placement-\(UUID().uuidString)"
            let defaults = try expectNotNil(temporaryDefaults(named: name), "suite defaults")
            defer { defaults.removePersistentDomain(forName: name) }
            let settings = AppSettings(defaults: defaults)

            try expectEqual(settings.overlayPlacementMode, .auto, "默认 auto")
            settings.overlayPlacementMode = .bottom
            try expectEqual(AppSettings(defaults: defaults).overlayPlacementMode, .bottom, "读回 bottom")
            settings.overlayPlacementMode = .top
            try expectEqual(AppSettings(defaults: defaults).overlayPlacementMode, .top, "读回 top")
            settings.overlayPlacementMode = .side
            try expectEqual(AppSettings(defaults: defaults).overlayPlacementMode, .side, "读回 side")
        }

        suite.test("unknown raw value falls back to auto") {
            let name = "gtf-placement-bad-\(UUID().uuidString)"
            let defaults = try expectNotNil(temporaryDefaults(named: name), "suite defaults")
            defer { defaults.removePersistentDomain(forName: name) }
            defaults.set("nonsense", forKey: "overlayPlacementMode")
            try expectEqual(AppSettings(defaults: defaults).overlayPlacementMode, .auto, "脏值回退")
        }

        suite.test("placement mode exposes the four modes in order") {
            try expectEqual(OverlayPlacementMode.allCases, [.auto, .bottom, .top, .side], "四种模式")
            try expectEqual(OverlayPlacementMode.defaultValue, .auto, "默认值")
        }

        suite.test("dialog gap only applies to bar placements") {
            try expectEqual(OverlayPlacementMode.auto.usesDialogGap, true, "auto 可能落到横栏")
            try expectEqual(OverlayPlacementMode.bottom.usesDialogGap, true, "bottom")
            try expectEqual(OverlayPlacementMode.top.usesDialogGap, true, "top")
            try expectEqual(OverlayPlacementMode.side.usesDialogGap, false, "侧栏不使用间距")
        }
    }
}
