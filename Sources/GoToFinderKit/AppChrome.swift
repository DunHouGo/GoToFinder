import Foundation

/// 菜单栏菜单项：设置 / 日志 / 清理遗留面板 ｜ 测试对话框 / 诊断 ｜ 版本号 / 热键状态 ｜ 退出。
/// 退出固定在最末并单独分组，符合 macOS 菜单惯例。
public enum AppMenuAction: String, CaseIterable, Sendable {
    case quickSearch
    case openSettings
    case openLogs
    case cleanupPanels
    case testDialog
    case diagnose
    case quit

    public var titleKey: L10nKey {
        switch self {
        case .quickSearch: return .menuQuickSearch
        case .openSettings: return .menuSettings
        case .openLogs: return .menuOpenLogs
        case .cleanupPanels: return .menuCleanupPanels
        case .testDialog: return .menuTestDialog
        case .diagnose: return .menuDiagnose
        case .quit: return .menuQuit
        }
    }

    public func title(language: AppLanguage? = nil) -> String {
        L10n.t(titleKey, language: language)
    }

    /// 设置窗口的标准快捷键是 ⌘,；其余项沿用系统惯例（退出由 NSMenu 自动绑定 ⌘Q）。
    public var keyEquivalent: String {
        self == .openSettings ? "," : ""
    }
}

public struct AppMenuItem: Equatable, Sendable {
    public let title: String
    public let action: AppMenuAction?
    public let isSeparator: Bool

    public init(title: String, action: AppMenuAction?, isSeparator: Bool = false) {
        self.title = title
        self.action = action
        self.isSeparator = isSeparator
    }

    public static let separator = AppMenuItem(title: "", action: nil, isSeparator: true)
}

/// 菜单栏动态分组（收藏 / 最近目录）的插入位置。
/// HIG：退出固定最末；动态项必须落在“退出”前那条分隔线之前，而不是追加到退出之后。
public enum StatusMenuOrdering {
    public static func quickSectionInsertionIndex(isSeparator: [Bool],
                                                  before quitIndex: Int) -> Int? {
        guard quitIndex > 0, quitIndex <= isSeparator.count else { return nil }
        var index = quitIndex - 1
        while index >= 0, !isSeparator[index] { index -= 1 }
        return index >= 0 ? index : nil
    }
}

/// 设置页字号：辅助文案不得低于 HIG 的 11pt 下限。
public enum SettingsTypography {
    public static let captionSize = OverlayTypography.minimumSize

    public static func readable(_ size: CGFloat) -> CGFloat {
        OverlayTypography.readableSize(size)
    }
}

public enum AppMenu {
    public static func items(version: String?,
                             hotkeyStatus: String? = nil,
                             language: AppLanguage? = nil) -> [AppMenuItem] {
        let versionTitle = version.map {
            L10n.format(.menuVersion, language: language, $0)
        } ?? L10n.t(.menuVersionShort, language: language)

        var result: [AppMenuItem] = [
            actionItem(.quickSearch, language: language),
            actionItem(.openSettings, language: language),
            actionItem(.openLogs, language: language),
            actionItem(.cleanupPanels, language: language),
            .separator,
            actionItem(.testDialog, language: language),
            actionItem(.diagnose, language: language),
            .separator,
            AppMenuItem(title: versionTitle, action: nil),
        ]
        if let hotkeyStatus, !hotkeyStatus.isEmpty {
            result.append(AppMenuItem(title: hotkeyStatus, action: nil))
        }
        result.append(.separator)
        result.append(actionItem(.quit, language: language))
        return result
    }

    private static func actionItem(_ action: AppMenuAction,
                                   language: AppLanguage?) -> AppMenuItem {
        AppMenuItem(title: action.title(language: language), action: action)
    }
}
