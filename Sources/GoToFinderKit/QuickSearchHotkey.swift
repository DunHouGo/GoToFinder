import Foundation

/// 全局快速搜索的快捷键预设。Carbon key code 49 是空格；修饰键沿用 Carbon 的旧常量。
public enum QuickSearchHotkey: String, CaseIterable, Identifiable, Sendable {
    case optionSpace = "optionSpace"
    case controlSpace = "controlSpace"
    case commandShiftSpace = "commandShiftSpace"
    case optionShiftSpace = "optionShiftSpace"

    public static let defaultValue: QuickSearchHotkey = .optionSpace

    public var id: String { rawValue }

    /// 键位固定为空格：各套预设只换修饰键，避免用户把普通字母占成全局热键。
    public var keyCode: UInt32 { 49 }

    /// 事件监听兜底与 Carbon 共用同一套修饰键。
    public var requiredModifiers: HotkeyModifierSet {
        switch self {
        case .optionSpace: return .option
        case .controlSpace: return .control
        case .commandShiftSpace: return [.command, .shift]
        case .optionShiftSpace: return [.option, .shift]
        }
    }

    public var carbonModifiers: UInt32 { requiredModifiers.carbonValue }

    public var displayName: String {
        switch self {
        case .optionSpace: return "⌥Space"
        case .controlSpace: return "⌃Space"
        case .commandShiftSpace: return "⌘⇧Space"
        case .optionShiftSpace: return "⌥⇧Space"
        }
    }
}

/// 热键合并迁移：旧的无面板浮层热键（G）换成保留的快速搜索热键（Space），修饰键不变。
public enum HotkeyMerge {
    public static func quickSearchPreset(forLegacyOverlay raw: String) -> QuickSearchHotkey? {
        guard let legacy = GlobalOverlayHotkey(rawValue: raw) else { return nil }
        switch legacy {
        case .optionG: return .optionSpace
        case .controlG: return .controlSpace
        case .optionShiftG: return .optionShiftSpace
        }
    }
}
