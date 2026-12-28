import Foundation
import CoreGraphics

/// 快速搜索面板的文字角色。字号统一走 `OverlayTypography`，不得低于 11pt 下限。
public enum QuickSearchTextRole: String, CaseIterable, Sendable {
    case input
    case rowName
    case rowPath
    case emptyTitle
    case scope
    case status
    case footer
}

public enum QuickSearchTypography {
    public static func size(for role: QuickSearchTextRole) -> CGFloat {
        switch role {
        case .input, .rowName, .emptyTitle:
            return OverlayTypography.bodySize
        case .rowPath, .scope, .status, .footer:
            return OverlayTypography.secondarySize
        }
    }
}

/// 快速搜索面板的非文本视觉：边框、选中底色、分隔线，开启增强对比度时统一加重。
public struct QuickSearchChromeTokens: Equatable, Sendable {
    public let borderOpacity: Double
    public let selectionFillOpacity: Double
    public let dividerOpacity: Double

    public init(borderOpacity: Double, selectionFillOpacity: Double, dividerOpacity: Double) {
        self.borderOpacity = borderOpacity
        self.selectionFillOpacity = selectionFillOpacity
        self.dividerOpacity = dividerOpacity
    }
}

public enum QuickSearchChrome {
    public static func tokens(increaseContrast: Bool) -> QuickSearchChromeTokens {
        QuickSearchChromeTokens(
            borderOpacity: increaseContrast ? 0.34 : 0.12,
            selectionFillOpacity: increaseContrast ? 0.24 : 0.14,
            dividerOpacity: increaseContrast ? 0.28 : 0.12)
    }
}

/// 快速搜索面板的表面度量：窗口尺寸、面板圆角、头部/页脚内边距、行距、空态与搜索图标。
/// 视图层（QuickSearchView / 窗口创建）一律从这里取值，禁止散写字面量。
public enum QuickSearchMetrics {
    public static let panelWidth: CGFloat = 560
    public static let panelHeight: CGFloat = 420
    public static let panelCornerRadius: CGFloat = 12
    public static let headerSpacing: CGFloat = 9
    public static let headerHorizontalPadding: CGFloat = 14
    public static let headerVerticalPadding: CGFloat = 12
    public static let listRowSpacing: CGFloat = 2
    public static let listPadding: CGFloat = 6
    public static let footerSpacing: CGFloat = 10
    public static let footerHorizontalPadding: CGFloat = 12
    public static let footerVerticalPadding: CGFloat = 7
    public static let emptyStateSpacing: CGFloat = 5
    /// 空态大图标与结果行图标同宽（20pt），保持视觉层级一致。
    public static let emptyIconSize: CGFloat = ResultRowLayout.iconWidth
    public static let searchIconSize: CGFloat = 14
}

/// VoiceOver 文本：行读成“名称，来源”，路径放在 value 里；“已选中”由 trait 表达。
public enum QuickSearchAccessibility {
    public static func rowLabel(name: String, source: QuickSource,
                                language: AppLanguage? = nil) -> String {
        let resolved = language ?? L10n.currentLanguage()
        let separator = resolved == .en ? ", " : "，"
        return name + separator + sourceDescription(source, language: resolved)
    }

    public static func sourceDescription(_ source: QuickSource,
                                         language: AppLanguage? = nil) -> String {
        switch source {
        case .favorite: return L10n.t(.overlaySectionFavorites, language: language)
        case .app: return L10n.t(.overlaySectionApp, language: language)
        case .recent: return L10n.t(.overlaySectionRecent, language: language)
        case .finder: return L10n.t(.quickSourceFinder, language: language)
        case .application: return L10n.t(.quickSourceApplication, language: language)
        }
    }
}
