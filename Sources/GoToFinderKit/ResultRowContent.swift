import Foundation
import CoreGraphics

/// 结果行的呈现模型。
///
/// 来源已经在分组标题里表达，行内不再产出来源徽章（`badge` 只留给 MISSING 这类状态）；
/// 但来源仍然写进无障碍标签与 tooltip —— 视觉省略不等于语义省略。
public struct ResultRowContent: Equatable, Sendable {
    public let name: String
    public let path: String
    /// 已本地化的来源，例如“收藏”“最近访问”。
    public let sourceText: String
    /// 行内徽章：来源徽章恒为 nil，只有状态类标记（MISSING）才有值。
    public let badge: String?
    public let accessibilityValue: String

    public init(name: String, path: String, sourceText: String,
                badge: String? = nil, accessibilityValue: String? = nil) {
        self.name = name
        self.path = path
        self.sourceText = sourceText
        self.badge = badge
        self.accessibilityValue = accessibilityValue ?? path
    }

    /// VoiceOver：名称 + 来源。
    public func accessibilityLabel(language: AppLanguage? = nil) -> String {
        name + Self.separator(language) + sourceText
    }

    /// 悬停提示：路径 + 来源。
    public var tooltip: String { path + " · " + sourceText }

    /// 浮层文件夹行。来源只进标题 / 无障碍 / tooltip，不再渲染徽章。
    public static func folder(name: String, path: String, source: SuggestionSource,
                              isMissing: Bool = false, language: AppLanguage? = nil) -> Self {
        let sourceText = source.displayName(language: language)
        let missingText = L10n.t(.overlayMissingFolder, language: language)
        return ResultRowContent(
            name: name,
            path: path,
            sourceText: sourceText,
            badge: isMissing ? "MISSING" : nil,
            accessibilityValue: isMissing ? missingText + separator(language) + path : path)
    }

    /// 全局快速搜索行。FAVORITE / APP / RECENT / FINDER / APP 徽章全部移除。
    public static func quick(_ result: QuickResult, language: AppLanguage? = nil) -> Self {
        let path = (result.path as NSString).abbreviatingWithTildeInPath
        return ResultRowContent(
            name: result.displayName,
            path: path,
            sourceText: QuickSearchAccessibility.sourceDescription(result.source, language: language),
            badge: nil,
            accessibilityValue: path)
    }

    private static func separator(_ language: AppLanguage?) -> String {
        (language ?? L10n.currentLanguage()) == .en ? ", " : "，"
    }
}

extension SuggestionSource {
    /// 来源的可读名称，同时用于分组标题的语义与无障碍 / tooltip。
    public func displayName(language: AppLanguage? = nil) -> String {
        switch self {
        case .favorite: return L10n.t(.overlaySectionFavorites, language: language)
        case .app: return L10n.t(.overlaySectionApp, language: language)
        case .recent: return L10n.t(.overlaySectionRecent, language: language)
        case .finderSidebar: return L10n.t(.overlaySectionFinderSidebar, language: language)
        }
    }
}

public enum ResultRowLayout {
    public static let horizontalPadding: CGFloat = 7
    public static let iconWidth: CGFloat = 20
    public static let spacing: CGFloat = 8
    public static let badgeSpacing: CGFloat = 4
    /// 行内上下内边距：与 36pt 行高共同构成不小于控件下限的命中区。
    public static let rowVerticalPadding: CGFloat = 5

    /// 名称列的可用宽度：整行减去内边距、图标、间距、行内状态徽章与右侧附件（相对时间）。
    /// 来源徽章移除后 `badgeWidth` 传 0，名称正好多出 `badgeSpacing + 徽章宽`。
    public static func nameWidth(rowWidth: CGFloat, trailingWidth: CGFloat = 0,
                                 badgeWidth: CGFloat = 0,
                                 iconWidth: CGFloat = iconWidth,
                                 spacing: CGFloat = spacing) -> CGFloat {
        let badge = badgeWidth > 0 ? badgeSpacing + badgeWidth : 0
        return max(0, rowWidth - horizontalPadding * 2 - iconWidth - spacing - trailingWidth - badge)
    }

    /// 等宽字体的估算宽度（ASCII 约 0.62em，CJK 约 1em），用于给右侧时间预留列宽。
    public static func monospacedWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        text.unicodeScalars.reduce(0) { partial, scalar in
            partial + (scalar.isASCII ? 0.62 : 1) * fontSize
        }
    }
}
