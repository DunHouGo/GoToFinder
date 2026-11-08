import Foundation
import CoreGraphics

/// 快速搜索面板的文字角色。字号统一走 `OverlayTypography`，不得低于 11pt 下限。
public enum QuickSearchTextRole: String, CaseIterable, Sendable {
    case input
    case rowName
    case rowPath
    case badge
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
        case .rowPath, .badge, .scope, .status, .footer:
            return OverlayTypography.secondarySize
        }
    }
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
