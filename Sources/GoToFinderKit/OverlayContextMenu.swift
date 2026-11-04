import Foundation

/// 右键菜单动作。每一项都对应一个真实的存储/系统动作。
public enum OverlayContextAction: String, CaseIterable, Sendable {
    case pin
    case unpin
    case removeFromRecent
    case copyPath
    case revealInFinder
    case settings

    public var title: String {
        switch self {
        case .pin: return "Pin"
        case .unpin: return "Unpin"
        case .removeFromRecent: return "Remove from list"
        case .copyPath: return "Copy path"
        case .revealInFinder: return "Reveal in Finder"
        case .settings: return "Settings…"
        }
    }

    /// Pin / Unpin 按既有偏好保持英文；其余菜单项跟随 App 语言。
    public func title(language: AppLanguage? = nil) -> String {
        switch self {
        case .pin, .unpin: return title
        case .removeFromRecent: return L10n.t(.contextRemoveFromList, language: language)
        case .copyPath: return L10n.t(.overlayCopyPath, language: language)
        case .revealInFinder: return L10n.t(.contextRevealInFinder, language: language)
        case .settings: return L10n.t(.menuSettings, language: language)
        }
    }
}

public enum OverlayContextMenu {
    /// 已收藏 → Unpin；目录不存在 → 不提供 Reveal；最后一行固定是 Settings…。
    public static func actions(for item: FolderSuggestion) -> [OverlayContextAction] {
        var actions: [OverlayContextAction] = [
            item.isFavorite ? .unpin : .pin,
        ]
        // Finder 侧边栏条目不是“最近访问”记录，删它只会是空操作。
        if !item.isFinderSidebar { actions.append(.removeFromRecent) }
        actions.append(.copyPath)
        if !item.isMissing { actions.append(.revealInFinder) }
        actions.append(.settings)
        return actions
    }
}
