import Foundation
import GoToFinderKit

enum HotkeyBindingTests {
    static func register(_ suite: TestSuite) {
        suite.test("a recorded binding round-trips through storage") {
            let binding = HotkeyBinding(keyCode: 40, modifiers: [.control, .option]) // K
            try expectEqual(HotkeyBinding.decode(binding.encoded), binding, "编码可还原")
            try expectEqual(binding.displayName, "⌃⌥K", "修饰键显示顺序 ⌃⌥⇧⌘")
            try expectEqual(binding.carbonModifiers, 4096 + 2048, "Carbon 修饰值")
            try expectEqual(HotkeyBinding.defaultValue.displayName, "⌥Space", "默认仍是 ⌥Space")
        }

        suite.test("legacy preset values keep working") {
            try expectEqual(HotkeyBinding.decode("optionSpace"),
                            HotkeyBinding(keyCode: 49, modifiers: .option), "旧 ⌥Space 可读")
            try expectEqual(HotkeyBinding.decode("commandShiftSpace"),
                            HotkeyBinding(keyCode: 49, modifiers: [.command, .shift]),
                            "旧 ⌘⇧Space 可读")
            try expectNil(HotkeyBinding.decode("nope"), "坏值返回 nil")
            try expectNil(HotkeyBinding.decode(nil), "缺省值返回 nil")
        }

        suite.test("recorder rejects modifier-only and bare keys") {
            try expectEqual(HotkeyRecorder.capture(keyCode: 53, modifiers: .option), .cancelled,
                            "Esc 取消录制")
            try expectEqual(HotkeyRecorder.capture(keyCode: 59, modifiers: .control),
                            .ignored("modifier"), "只按修饰键不结束录制")
            try expectEqual(HotkeyRecorder.capture(keyCode: 40, modifiers: []),
                            .invalid("需要至少一个 ⌘/⌥/⌃ 修饰键"), "裸键不合法")
            try expectEqual(HotkeyRecorder.capture(keyCode: 40, modifiers: .shift),
                            .invalid("需要至少一个 ⌘/⌥/⌃ 修饰键"), "只有 Shift 不合法")
            try expectEqual(HotkeyRecorder.capture(keyCode: 40, modifiers: [.control, .option]),
                            .binding(HotkeyBinding(keyCode: 40, modifiers: [.control, .option])),
                            "合法组合")
        }

        suite.test("registration conflict reverts to the previous key") {
            let previous = HotkeyBinding.defaultValue
            let candidate = HotkeyBinding(keyCode: 40, modifiers: .command)
            try expectEqual(HotkeyConflictDecision.afterRegistration(status: 0,
                                                                    candidate: candidate,
                                                                    previous: previous),
                            .applied(candidate), "注册成功即采用")
            guard case let .reverted(key, reason) =
                    HotkeyConflictDecision.afterRegistration(status: -9868,
                                                             candidate: candidate,
                                                             previous: previous) else {
                try expect(false, "冲突必须回退旧键")
                return
            }
            try expectEqual(key, previous, "回退到旧键")
            try expect(reason.contains("占用"), "错误原因必须说清楚：\(reason)")
        }

        suite.test("settings persist the recorded binding and still read the old format") {
            let defaults = UserDefaults(suiteName: "HotkeyBinding-\(UUID().uuidString)")!
            let settings = AppSettings(defaults: defaults)
            try expectEqual(settings.quickSearchHotkeyBinding, .defaultValue, "默认 ⌥Space")

            let recorded = HotkeyBinding(keyCode: 40, modifiers: [.control, .option])
            settings.quickSearchHotkeyBinding = recorded
            try expectEqual(AppSettings(defaults: defaults).quickSearchHotkeyBinding, recorded,
                            "新格式落盘")

            defaults.set("controlSpace", forKey: "quickSearchHotkey")
            try expectEqual(AppSettings(defaults: defaults).quickSearchHotkeyBinding.keyCode, 49,
                            "旧格式仍可读")
            try expectEqual(AppSettings(defaults: defaults).quickSearchHotkeyBinding.modifiers,
                            .control, "旧格式修饰键仍可读")
        }
    }
}
