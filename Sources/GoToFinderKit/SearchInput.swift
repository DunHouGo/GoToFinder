import Foundation

/// 搜索输入的有效查询：已提交文本 + 输入法组词中的未上屏文本。
/// 中文输入法（拼音）组词期间就能参与过滤，选词上屏后无缝切到中文名称。
public enum SearchQuery {
    public static func effective(committed: String, marked: String) -> String {
        marked.isEmpty ? committed : committed + marked
    }
}

/// 快速搜索窗口的按键决策（纯逻辑，便于单测）。
/// 输入法组词期间除模式切换快捷键外全部放行给输入法，避免 Return/Esc/方向键被面板抢走。
public enum QuickSearchKeyAction: Equatable, Sendable {
    case switchMode(QuickSearchMode)
    case togglePin
    case close
    case activate
    case move(Int)
    case pass
}

public enum QuickSearchKeyPolicy {
    public static func action(keyCode: UInt16, modifiers: HotkeyModifierSet,
                              composing: Bool, mode: QuickSearchMode) -> QuickSearchKeyAction {
        if let mode = QuickSearchMode.forShortcut(keyCode: keyCode, modifiers: modifiers) {
            return .switchMode(mode)
        }
        if composing { return .pass }
        if mode == .applications,
           AppLaunchOrder.isPinShortcut(keyCode: keyCode, modifiers: modifiers) {
            return .togglePin
        }
        switch keyCode {
        case 53: return .close
        case 36, 76: return .activate
        case 126: return .move(-1)
        case 125: return .move(1)
        case 48: return .move(modifiers.contains(.shift) ? -1 : 1)
        default: return .pass
        }
    }
}
