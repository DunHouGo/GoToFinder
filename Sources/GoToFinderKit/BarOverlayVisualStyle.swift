import Foundation
import CoreGraphics

public struct BarChipPresentation: Equatable, Sendable {
    public let showsStatusDot: Bool
    public let showsCurrentLabel: Bool

    public init(showsStatusDot: Bool, showsCurrentLabel: Bool) {
        self.showsStatusDot = showsStatusDot
        self.showsCurrentLabel = showsCurrentLabel
    }
}

/// 横栏与二次面板的参考样式 token：深色扁平横栏、紧凑行距、细分隔线。
/// App 层只读这些值渲染，避免在视图里散落写死的数字。
public enum BarOverlayVisualStyle {
    public static let barCornerRadius: CGFloat = 10
    public static let panelCornerRadius: CGFloat = 10
    public static let barHorizontalPadding: CGFloat = 10
    public static let barItemSpacing: CGFloat = 10
    public static let appBadgeSize: CGFloat = 28
    public static let appBadgeCornerRadius: CGFloat = 7
    public static let searchMinWidth: CGFloat = 160
    public static let searchMaxWidth: CGFloat = 230

    /// 深色底（近似黑）上再叠一层白色，最终得到参考图的深灰卡片。
    public static let panelFillWhite: Double = 0.13
    public static let panelFillOpacity: Double = 0.98
    public static let panelBorderOpacity: Double = 0.14
    public static let barFillWhite: Double = 0.06
    public static let barFillOpacity: Double = 0.98
    /// 当前项在参考图里有一层很轻的底，其余 chip 默认完全透明。
    public static let currentChipFillOpacity: Double = 0.07
    public static let surfaceBorderOpacity: Double = 0.14
    public static let dividerOpacity: Double = 0.10

    public static let rowHeight: CGFloat = 36
    public static let rowHorizontalPadding: CGFloat = 14
    public static let rowIconColumnWidth: CGFloat = 18
    public static let rowNameFontSize: CGFloat = OverlayTypography.bodySize
    public static let rowPathFontSize: CGFloat = OverlayTypography.secondarySize
    public static let rowDividerOpacity: Double = 0.10
    public static let sectionHeaderFontSize: CGFloat = OverlayTypography.sectionTitleSize
    public static let sectionHeaderTopPadding: CGFloat = 12
    public static let sectionHeaderBottomPadding: CGFloat = 6

    public static let secondaryTextOpacity: Double = 0.55
    public static let tertiaryTextOpacity: Double = 0.38

    public static func chipPresentation(isCurrent: Bool) -> BarChipPresentation {
        BarChipPresentation(showsStatusDot: isCurrent, showsCurrentLabel: isCurrent)
    }

    /// 参考样式：默认完全透明，hover/按下/选中才出现浅白底。选中另加一条细边框。
    public static func chipFillOpacity(_ state: OverlayChipVisualState) -> Double {
        switch state {
        case .normal: return 0
        case .hovered: return 0.07
        case .pressed: return 0.11
        case .selected: return 0.09
        }
    }

    public static func chipBorderOpacity(_ state: OverlayChipVisualState) -> Double {
        switch state {
        case .normal, .hovered, .pressed: return 0
        case .selected: return 0.20
        }
    }

    public static func rowFillOpacity(_ emphasis: BarRowEmphasis) -> Double {
        switch emphasis {
        case .none: return 0
        case .hover: return 0.06
        case .selected: return 0.11
        }
    }

    /// 段标题使用句式大小写（不再 `.uppercase`），中英文都复用本地化文案。
    public static func sectionTitle(_ kind: BarExpansionSectionKind,
                                    language: AppLanguage) -> String {
        switch kind {
        case .current: return L10n.t(.overlaySectionCurrent, language: language)
        case .recent: return L10n.t(.overlaySectionRecent, language: language)
        case .favorites: return L10n.t(.overlaySectionFavorites, language: language)
        case .app: return L10n.t(.overlaySectionApp, language: language)
        case .folders: return L10n.t(.overlayResultsFolders, language: language)
        case .files: return L10n.t(.overlayResultsFiles, language: language)
        }
    }

    public static func appBadgeInitial(name: String?) -> String {
        guard let first = name?.trimmingCharacters(in: .whitespacesAndNewlines).first else {
            return "?"
        }
        return String(first).uppercased()
    }
}
