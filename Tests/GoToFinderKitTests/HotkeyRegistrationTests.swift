import Foundation
import GoToFinderKit

/// 全局热键：注册失败要可见、失败要能降级到事件监听、两个热键 ID 不得撞车、
/// 设置变更必须重新注册、残留会话不能让热键失效、第二个实例必须拒绝启动。
enum HotkeyRegistrationTests {
    static func register(_ suite: TestSuite) {
        suite.test("register status non-zero falls back to event monitor") {
            try expectEqual(HotkeyRegistrationPolicy.mechanism(handlerStatus: 0, registerStatus: 0),
                            .carbon, "寄存器与 handler 都成功 → Carbon")
            try expectEqual(HotkeyRegistrationPolicy.mechanism(handlerStatus: 0,
                                                               registerStatus: HotkeyRegistrationPolicy.eventHotKeyExistsErr),
                            .eventMonitor, "register=-9868（被占用）必须转监听兜底，不能静默")
            try expectEqual(HotkeyRegistrationPolicy.mechanism(handlerStatus: -9878, registerStatus: 0),
                            .eventMonitor, "handler 装不上时同样要兜底")
            let reason = HotkeyRegistrationPolicy.osStatusReason(-9868)
            try expect(reason.contains("eventHotKeyExistsErr"), "状态行要给出可读码名，实际=\(reason)")
            try expect(reason.contains("占用"), "并说明是被其他应用占用，实际=\(reason)")
            try expectEqual(HotkeyRegistrationPolicy.osStatusReason(0), "noErr", "成功码可读")
        }

        suite.test("two hotkeys share the signature with different ids") {
            try expectEqual(HotkeyIdentity(id: 1).signature, 0x47544F46, "签名固定 'GTOF'")
            try expectEqual(HotkeyIdentity(id: 2).id, 2, "id 各不相同")
            try expect(HotkeyRegistrationPolicy.identitiesAreUnique([
                HotkeyIdentity(id: 1), HotkeyIdentity(id: 2)
            ]), "同 signature + 不同 id 必须判为唯一")
            try expect(!HotkeyRegistrationPolicy.identitiesAreUnique([
                HotkeyIdentity(id: 1), HotkeyIdentity(id: 1)
            ]), "同 signature + 同 id 会互相覆盖，必须判为冲突")
            try expectEqual(HotkeyRegistrationPolicy.duplicateIdentityIndex([
                HotkeyIdentity(id: 1), HotkeyIdentity(id: 1)
            ]), 1, "能指出重复的是第二个")
            try expectNil(HotkeyRegistrationPolicy.duplicateIdentityIndex([
                HotkeyIdentity(id: 1), HotkeyIdentity(id: 2)
            ]), "不重复时为 nil")
        }

        suite.test("settings change triggers re-registration") {
            try expect(HotkeyRegistrationPolicy.shouldReRegister(currentPreset: nil,
                                                                 desiredPreset: "optionSpace"),
                       "尚未注册时必须注册")
            try expect(!HotkeyRegistrationPolicy.shouldReRegister(currentPreset: "optionSpace",
                                                                  desiredPreset: "optionSpace"),
                       "同一个预设不重复注册")
            try expect(HotkeyRegistrationPolicy.shouldReRegister(currentPreset: "optionSpace",
                                                                 desiredPreset: "controlSpace"),
                       "用户改了预设必须注销后重注册")
            try expect(HotkeyRegistrationPolicy.shouldReRegister(currentPreset: "optionG",
                                                                 desiredPreset: "optionShiftG"),
                       "无面板浮层热键同样要重注册")
        }

        suite.test("second instance refuses to start") {
            try expect(SingleInstancePolicy.shouldTerminateSecondInstance(
                ownBundleID: "com.gotofinder.app",
                otherRunningBundleIDs: ["com.gotofinder.app"]),
                       "已有同 bundle 实例时必须拒绝启动")
            try expect(!SingleInstancePolicy.shouldTerminateSecondInstance(
                ownBundleID: "com.gotofinder.app",
                otherRunningBundleIDs: ["com.apple.TextEdit"]),
                       "别的 App 在跑不影响")
            try expect(!SingleInstancePolicy.shouldTerminateSecondInstance(
                ownBundleID: "com.gotofinder.app",
                otherRunningBundleIDs: []),
                       "只有一个实例时正常启动")
            try expect(!SingleInstancePolicy.shouldTerminateSecondInstance(
                ownBundleID: nil,
                otherRunningBundleIDs: ["com.gotofinder.app"]),
                       "没有 bundle id 的进程（CLI/测试）不拦")
        }

        suite.test("event monitor matches only the exact modifier set") {
            try expect(HotkeyEventMatch.matches(keyCode: 5, modifiers: .option,
                                                expectedKeyCode: 5, required: .option),
                       "⌥G 必须命中")
            try expect(!HotkeyEventMatch.matches(keyCode: 5, modifiers: [.option, .shift],
                                                 expectedKeyCode: 5, required: .option),
                       "⌥⇧G 不能误触发 ⌥G")
            try expect(!HotkeyEventMatch.matches(keyCode: 49, modifiers: .option,
                                                 expectedKeyCode: 5, required: .option),
                       "键位不同不命中")
            try expect(HotkeyEventMatch.matches(keyCode: 49, modifiers: .option,
                                                expectedKeyCode: 49, required: .option),
                       "⌥Space 必须命中")
        }

        suite.test("stale global session still reopens on hotkey") {
            try expectEqual(GlobalOverlayToggle.decide(isOverlayVisible: false, overlayMode: nil,
                                                       sessionActive: .global),
                            .open, "浮层已被点外关闭但会话残留时，⌥G 必须能再次打开")
            try expectEqual(GlobalOverlayToggle.decide(isOverlayVisible: true, overlayMode: .global,
                                                       sessionActive: .global),
                            .close, "可见的无面板浮层再按一次关闭")
            try expectEqual(GlobalOverlayToggle.decide(isOverlayVisible: true, overlayMode: .panel,
                                                       sessionActive: .panel),
                            .ignored, "面板浮层可见时不能顶掉")
            try expectEqual(GlobalOverlayToggle.decide(isOverlayVisible: false, overlayMode: nil,
                                                       sessionActive: nil),
                            .open, "没有会话时正常打开")
            try expectEqual(GlobalOverlayToggle.decide(isOverlayVisible: false, overlayMode: nil,
                                                       sessionActive: .panel),
                            .ignored, "面板会话仍有效时不抢")
        }
    }
}
