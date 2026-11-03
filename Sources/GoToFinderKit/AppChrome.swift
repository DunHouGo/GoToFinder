import Foundation

/// 菜单栏菜单项：设置 / 日志 / 清理遗留面板 / 退出，最后一行显示版本号（不可点击）。
public enum AppMenuAction: String, CaseIterable, Sendable {
    case openSettings
    case openLogs
    case cleanupPanels
    case quit

    public var titleKey: L10nKey {
        switch self {
        case .openSettings: return .menuSettings
        case .openLogs: return .menuOpenLogs
        case .cleanupPanels: return .menuCleanupPanels
        case .quit: return .menuQuit
        }
    }

    public func title(language: AppLanguage? = nil) -> String {
        L10n.t(titleKey, language: language)
    }
}

public struct AppMenuItem: Equatable, Sendable {
    public let title: String
    public let action: AppMenuAction?

    public init(title: String, action: AppMenuAction?) {
        self.title = title
        self.action = action
    }
}

public enum AppMenu {
    public static func items(version: String?, language: AppLanguage? = nil) -> [AppMenuItem] {
        let commands = AppMenuAction.allCases.map {
            AppMenuItem(title: $0.title(language: language), action: $0)
        }
        let versionTitle = version.map {
            L10n.format(.menuVersion, language: language, $0)
        } ?? L10n.t(.menuVersionShort, language: language)
        return commands + [AppMenuItem(title: versionTitle, action: nil)]
    }
}
