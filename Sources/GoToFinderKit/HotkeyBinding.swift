import Foundation

/// 用户录制的全局热键：一个物理键 + 一组修饰键。
/// 与预设 `QuickSearchHotkey` 不同，键位可以是任意键，存储用 v2 文本格式，
/// 旧预设值（`optionSpace` 等）仍能被 `decode` 读出。
public struct HotkeyBinding: Equatable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: HotkeyModifierSet

    /// 默认仍是 ⌥Space，与旧预设保持一致。
    public static let defaultValue = HotkeyBinding(keyCode: 49, modifiers: .option)

    public init(keyCode: UInt32, modifiers: HotkeyModifierSet) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var carbonModifiers: UInt32 { modifiers.carbonValue }

    public var encoded: String { "v2:\(keyCode):\(modifiers.rawValue)" }

    /// 修饰键按 ⌃⌥⇧⌘ 的 Apple 习惯顺序排列，再跟键名。
    public var displayName: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.keyLabel(for: keyCode)
    }

    /// 解析设置值：优先 v2 格式，其次旧预设名。无法识别或组合不合法时返回 nil。
    public static func decode(_ raw: String?) -> HotkeyBinding? {
        guard let raw, !raw.isEmpty else { return nil }
        if raw.hasPrefix("v2:") {
            let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 3,
                  let keyCode = UInt32(parts[1]),
                  let modifierRaw = UInt8(parts[2]) else { return nil }
            let binding = HotkeyBinding(keyCode: keyCode,
                                        modifiers: HotkeyModifierSet(rawValue: modifierRaw))
            return isValid(binding) ? binding : nil
        }
        guard let preset = QuickSearchHotkey(rawValue: raw) else { return nil }
        return HotkeyBinding(keyCode: preset.keyCode, modifiers: preset.requiredModifiers)
    }

    /// 全局热键必须带 ⌘/⌥/⌃ 之一，否则会和正常打字冲突。
    public static func isValid(_ binding: HotkeyBinding) -> Bool {
        !binding.modifiers.intersection([.command, .option, .control]).isEmpty
    }

    private static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 49: return "Space"
        case 36: return "↩"
        case 76: return "⌤"
        case 48: return "⇥"
        case 51: return "⌫"
        case 53: return "⎋"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PageUp"
        case 121: return "PageDown"
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 31: return "O"
        case 32: return "U"
        case 34: return "I"
        case 35: return "P"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 45: return "N"
        case 46: return "M"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        case 27: return "-"
        case 24: return "="
        case 33: return "["
        case 30: return "]"
        case 41: return ";"
        case 39: return "'"
        case 43: return ","
        case 47: return "."
        case 44: return "/"
        case 42: return "\\"
        case 50: return "`"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return "Key\(keyCode)"
        }
    }
}

/// 录制交互的纯逻辑：设置页只负责把 keyDown 喂进来。
public enum HotkeyRecorder {
    public enum Capture: Equatable, Sendable {
        case binding(HotkeyBinding)
        case cancelled
        /// 只按了修饰键：继续录制，不报错。
        case ignored(String)
        /// 组合不合法：给出原因，留在录制态。
        case invalid(String)
    }

    public static let needsModifierMessage = "需要至少一个 ⌘/⌥/⌃ 修饰键"

    private static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    public static func capture(keyCode: UInt16, modifiers: HotkeyModifierSet) -> Capture {
        if keyCode == 53 { return .cancelled }
        if modifierKeyCodes.contains(keyCode) { return .ignored("modifier") }
        guard !modifiers.intersection([.command, .option, .control]).isEmpty else {
            return .invalid(needsModifierMessage)
        }
        return .binding(HotkeyBinding(keyCode: UInt32(keyCode), modifiers: modifiers))
    }
}

/// Carbon 注册结果 → 采用还是回退。冲突时不静默降级：别的 App 已占用，
/// 事件监听也抢不到同一次按键，必须把真实错误告诉用户并恢复旧键。
public enum HotkeyConflictDecision {
    public enum Result: Equatable, Sendable {
        case applied(HotkeyBinding)
        case reverted(previous: HotkeyBinding, reason: String)
    }

    public static func afterRegistration(status: Int32, candidate: HotkeyBinding,
                                         previous: HotkeyBinding) -> Result {
        guard status != 0 else { return .applied(candidate) }
        return .reverted(previous: previous,
                         reason: HotkeyRegistrationPolicy.osStatusReason(status))
    }
}
