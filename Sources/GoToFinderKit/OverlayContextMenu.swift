import Foundation

/// 右键菜单动作。每一项都对应一个真实的存储/系统动作。
public enum OverlayContextAction: String, CaseIterable, Sendable {
    case pin
    case unpin
    case setAsDefault
    case removeFromRecent
    case copyPath
    case revealInFinder
    case settings

    public var title: String {
        switch self {
        case .pin: return "Pin as favorite"
        case .unpin: return "Unpin"
        case .setAsDefault: return "Set as default"
        case .removeFromRecent: return "Remove from list"
        case .copyPath: return "Copy path"
        case .revealInFinder: return "Reveal in Finder"
        case .settings: return "Settings…"
        }
    }

    /// 菜单项文案跟随 App 语言；`Set as default for <App>` 需要 App 名。
    public func title(language: AppLanguage? = nil, appName: String? = nil) -> String {
        switch self {
        case .pin: return L10n.t(.contextPin, language: language)
        case .unpin: return L10n.t(.contextUnpin, language: language)
        case .setAsDefault:
            if let appName {
                return L10n.format(.contextSetAsDefaultFormat, language: language, appName)
            }
            return L10n.t(.contextSetAsDefault, language: language)
        case .removeFromRecent: return L10n.t(.contextRemoveFromList, language: language)
        case .copyPath: return L10n.t(.overlayCopyPath, language: language)
        case .revealInFinder: return L10n.t(.contextRevealInFinder, language: language)
        case .settings: return L10n.t(.menuSettings, language: language)
        }
    }
}

public enum OverlayContextMenu {
    /// 无上下文的旧行为：已收藏 → Unpin；目录不存在 → 不提供 Reveal；最后固定 Settings…。
    public static func actions(for item: FolderSuggestion) -> [OverlayContextAction] {
        actions(for: item, context: nil)
    }

    /// `Set as default for <App>` 只在有面板时出现；其它菜单项与旧行为一致。
    public static func actions(for item: FolderSuggestion,
                               context: OverlayBarMenuContext?) -> [OverlayContextAction] {
        groups(for: item, context: context).flatMap { $0 }
    }

    /// 分组顺序：整理 → 清理 → 路径工具 → 设置。组间由调用方插入分隔线，
    /// 符合菜单按功能分组、设置类固定在末尾的惯例。
    public static func groups(for item: FolderSuggestion,
                              context: OverlayBarMenuContext?) -> [[OverlayContextAction]] {
        var organize: [OverlayContextAction] = [item.isFavorite ? .unpin : .pin]
        if let context, context.hasPanel {
            organize.append(.setAsDefault)
        }
        // Finder 侧边栏条目不是“最近访问”记录，删它只会是空操作。
        let cleanup: [OverlayContextAction] = item.isFinderSidebar ? [] : [.removeFromRecent]
        var locate: [OverlayContextAction] = [.copyPath]
        if !item.isMissing { locate.append(.revealInFinder) }

        return [organize, cleanup, locate, [.settings]].filter { !$0.isEmpty }
    }
}
