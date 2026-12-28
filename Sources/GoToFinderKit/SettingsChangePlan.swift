import Foundation

/// 设置项变更后需要立刻执行的运行时动作。
/// App 层只负责接线：设置页写入键后调用 `SettingsChangePlan.effects(forKey:)`，
/// 再按返回的清单逐条执行，避免“只写 UserDefaults、界面看起来没反应”。
public enum SettingsLiveEffect: String, Equatable, Sendable, CaseIterable {
    /// 注销旧热键并按新预设重新注册。
    case reRegisterHotkeys
    /// 立即切换激活策略（Dock 图标）。
    case applyDockPolicy
    /// 按新的保留周期立即清理历史。
    case pruneHistory
    /// 重新计算当前面板的候选（Finder 侧边栏组、排除规则）。
    case refreshPanelCandidates
    /// 按新的位置/间距重排当前浮层。
    case repositionOverlay
    /// 按新的表面不透明度立即重绘当前浮层。
    case refreshOverlayAppearance
    /// 点击方式改为「关闭」时立刻收起浮层。
    case applyClickMode
    /// App 启动目录变化后立即重扫应用 catalog（快速搜索 App 模式）。
    case rescanApplicationCatalog
    /// 重新渲染文案（状态栏菜单、浮层、设置页）。
    case relocalize
}

public enum SettingsChangePlan {
    /// 排除规则存在 ExclusionStore 而不是 UserDefaults，
    /// 设置页用这个合成键名走同一条刷新路径。
    public static let exclusionsKey = "exclusions"

    /// 键名 → 需要立即执行的动作。
    /// 返回空数组表示该设置在被使用的地方实时读取，不需要额外动作。
    public static func effects(forKey key: String) -> [SettingsLiveEffect] {
        switch key {
        case "quickSearchHotkey", "quickSearchInvocation":
            return [.reRegisterHotkeys]
        case "showInDock":
            return [.applyDockPolicy]
        case "historyRetentionDays":
            return [.pruneHistory]
        case "showFinderSidebar", exclusionsKey:
            return [.refreshPanelCandidates]
        case "overlayPlacementMode":
            return [.repositionOverlay]
        case "overlaySurfaceOpacityPercent":
            return [.refreshOverlayAppearance]
        case "overlayClickMode":
            return [.applyClickMode]
        case "appLanguage":
            return [.relocalize]
        case AppSearchRootsStore.settingsKey:
            return [.rescanApplicationCatalog]
        default:
            return []
        }
    }
}
