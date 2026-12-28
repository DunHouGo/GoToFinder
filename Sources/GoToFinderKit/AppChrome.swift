import Foundation

/// 菜单栏菜单项：设置 / 日志 / 清理遗留面板 ｜ 测试对话框 / 诊断 ｜ 版本号 / 热键状态 ｜ 退出。
/// 退出固定在最末并单独分组，符合 macOS 菜单惯例。
public enum AppMenuAction: String, CaseIterable, Sendable {
    case openUpdate
    case quickSearch
    case openSettings
    case openLogs
    case cleanupPanels
    case testDialog
    case diagnose
    case quit

    public var titleKey: L10nKey {
        switch self {
        case .openUpdate: return .menuUpdateFormat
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
public enum SettingsTextRole: String, CaseIterable, Sendable {
    /// 分组/表单的段标题（排除目录、按 App 记忆等 sheet 的组名）。
    case sectionHeader
    /// 设置行的主标签与状态卡标题。
    case rowLabel
    /// 帮助文案、列表路径、徽章、页脚说明。
    case caption
}

public enum SettingsTypography {
    public static let captionSize = OverlayTypography.minimumSize
    public static let rowLabelSize = OverlayTypography.bodySize
    public static let headerSize: CGFloat = 12

    public static func size(for role: SettingsTextRole) -> CGFloat {
        switch role {
        case .sectionHeader: return headerSize
        case .rowLabel: return rowLabelSize
        case .caption: return captionSize
        }
    }

    public static func readable(_ size: CGFloat) -> CGFloat {
        OverlayTypography.readableSize(size)
    }
}

/// 设置页的度量单源：控件列宽、行高、行内间距、卡片圆角/内边距、分隔线缩进、
/// 输入圆角全部来自这里，禁止在视图层散写字面量。
/// `dividerInset == cardPadding` 是对齐不变量：分隔线必须与行文字左缘对齐。
public enum SettingsMetrics {
    public static let cardPadding: CGFloat = 12
    public static let cardCornerRadius: CGFloat = 10
    public static let controlWidth: CGFloat = 170
    public static let rowHeight: CGFloat = 29
    public static let rowSpacing: CGFloat = 10
    public static let dividerInset: CGFloat = cardPadding
    public static let controlCornerRadius: CGFloat = OverlayControlMetrics.cornerRadius
    /// 设置窗口与引导窗口的固定尺寸：窗口创建不得散写 660×360 / 600×500。
    public static let windowWidth: CGFloat = 480
    public static let windowHeight: CGFloat = 360
    /// 从设置页弹出的管理面板宽度。
    public static let sheetWidth: CGFloat = 460
    /// 滑竿行的标签列宽。
    public static let sliderLabelWidth: CGFloat = 184
    public static let onboardingWidth: CGFloat = 600
    public static let onboardingHeight: CGFloat = 500
}

public enum AppMenu {
    public static func items(version: String?,
                             hotkeyStatus: String? = nil,
                             updateVersion: String? = nil,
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
        if let updateVersion {
            let title = L10n.format(.menuUpdateFormat, language: language, updateVersion)
            result.insert(contentsOf: [AppMenuItem(title: title, action: .openUpdate), .separator], at: 0)
        }
        return result
    }

    private static func actionItem(_ action: AppMenuAction,
                                   language: AppLanguage?) -> AppMenuItem {
        AppMenuItem(title: action.title(language: language), action: action)
    }
}
