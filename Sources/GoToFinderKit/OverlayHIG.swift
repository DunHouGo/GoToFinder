import Foundation
import CoreGraphics

// MARK: - 字号等级

/// 浮层里文字的角色。层级靠字重与透明度区分，不再靠缩小字号。
public enum OverlayTextRole: String, CaseIterable, Sendable {
    /// 行名、输入框、chip 标题。
    case body
    /// 路径、说明文字、段标题。
    case secondary
    /// 状态徽章（PINNED / APP / MISSING / CURRENT）。
    case badge
    /// 页脚提示、快捷键提示。
    case caption
}

/// HIG 字号下限：正文 13pt、辅助 11pt，任何角色都不得低于 11pt。
public enum OverlayTypography {
    public static let bodySize: CGFloat = 13
    public static let secondarySize: CGFloat = 11
    public static let minimumSize: CGFloat = 11

    /// 所有分段标题（CURRENT / RECENT / FAVORITES / THIS APP / FOLDERS / FILES，
    /// 以及侧栏的收藏 / 最近访问）共用 caption 角色，属于辅助层级。
    public static let sectionTitleSize: CGFloat = size(for: .caption)

    public static func size(for role: OverlayTextRole) -> CGFloat {
        switch role {
        case .body: return bodySize
        case .secondary, .badge, .caption: return secondarySize
        }
    }

    /// 把历史写死的小字号抬到下限；已经够大的保持不变。
    public static func readableSize(_ size: CGFloat) -> CGFloat {
        max(size, minimumSize)
    }
}

// MARK: - 命中目标

public enum OverlayControlKind: String, CaseIterable, Sendable {
    case chip
    case gear
    case overflow
    case menu
    case input
    case undo
    case row
}

/// macOS 默认控件 28×28；浮层里所有可点击控件都不得小于这个值。
public enum OverlayMetrics {
    public static let minimumHitTarget: CGFloat = 28
    public static let rowHeight: CGFloat = 36

    public static func hitSize(for kind: OverlayControlKind) -> CGSize {
        switch kind {
        case .row: return CGSize(width: 44, height: rowHeight)
        case .input: return CGSize(width: 120, height: minimumHitTarget)
        case .chip: return CGSize(width: 44, height: minimumHitTarget)
        case .gear, .overflow, .menu, .undo:
            return CGSize(width: minimumHitTarget, height: minimumHitTarget)
        }
    }
}

// MARK: - 非激活窗口 / Increase Contrast

public struct OverlayChromeTokens: Equatable, Sendable {
    public let selectionFillOpacity: Double
    public let selectionBorderOpacity: Double
    public let hoverFillOpacity: Double
    public let surfaceBorderOpacity: Double
    public let dividerOpacity: Double
    /// 非激活窗口（浮层恒为这种状态）不使用强调色选择。
    public let usesAccentForSelection: Bool

    public init(selectionFillOpacity: Double, selectionBorderOpacity: Double,
                hoverFillOpacity: Double, surfaceBorderOpacity: Double,
                dividerOpacity: Double, usesAccentForSelection: Bool) {
        self.selectionFillOpacity = selectionFillOpacity
        self.selectionBorderOpacity = selectionBorderOpacity
        self.hoverFillOpacity = hoverFillOpacity
        self.surfaceBorderOpacity = surfaceBorderOpacity
        self.dividerOpacity = dividerOpacity
        self.usesAccentForSelection = usesAccentForSelection
    }
}

public enum OverlayWindowChrome {
    public static func tokens(isKey: Bool, increaseContrast: Bool) -> OverlayChromeTokens {
        OverlayChromeTokens(
            // 非 key 窗口的选择用中性灰；只有 key 窗口才配强调色。
            selectionFillOpacity: isKey ? 0.18 : 0.14,
            selectionBorderOpacity: increaseContrast ? 0.38 : 0.22,
            hoverFillOpacity: 0.06,
            surfaceBorderOpacity: increaseContrast ? 0.32 : 0.14,
            dividerOpacity: increaseContrast ? 0.20 : 0.10,
            usesAccentForSelection: isKey)
    }
}

// MARK: - 表面色调

public enum OverlayInk: String, Sendable {
    case light
    case dark
}

public enum OverlaySurfaceTone: String, CaseIterable, Sendable {
    case dark
    case light
}

public struct OverlaySurfaceTokens: Equatable, Sendable {
    public let ink: OverlayInk
    public let primaryTextOpacity: Double
    public let secondaryTextOpacity: Double
    public let tertiaryTextOpacity: Double
    /// 叠在模糊材质上的白色高光权重。
    public let fillWhite: Double
    /// 叠在模糊材质上的黑色压暗权重。
    public let scrimBlack: Double
    public let borderOpacity: Double
    /// 表面合成后的等效亮度，供对比度判定用。
    public let backgroundLuminance: Double
    /// 正文合成后的等效亮度，供对比度判定用。
    public let primaryTextLuminance: Double

    public init(ink: OverlayInk, primaryTextOpacity: Double, secondaryTextOpacity: Double,
                tertiaryTextOpacity: Double, fillWhite: Double, scrimBlack: Double,
                borderOpacity: Double, backgroundLuminance: Double,
                primaryTextLuminance: Double) {
        self.ink = ink
        self.primaryTextOpacity = primaryTextOpacity
        self.secondaryTextOpacity = secondaryTextOpacity
        self.tertiaryTextOpacity = tertiaryTextOpacity
        self.fillWhite = fillWhite
        self.scrimBlack = scrimBlack
        self.borderOpacity = borderOpacity
        self.backgroundLuminance = backgroundLuminance
        self.primaryTextLuminance = primaryTextLuminance
    }
}

/// 深色外观沿用原来的深灰 HUD；浅色外观翻成浅色玻璃并把文字改为深色。
public enum OverlaySurfaceStyle {
    public static func tokens(tone: OverlaySurfaceTone,
                              increaseContrast: Bool) -> OverlaySurfaceTokens {
        switch tone {
        case .dark:
            let primary = increaseContrast ? 0.98 : 0.92
            let background = 0.10
            return OverlaySurfaceTokens(
                ink: .light,
                primaryTextOpacity: primary,
                secondaryTextOpacity: increaseContrast ? 0.82 : 0.58,
                // 11pt 辅助文字也要过 4.5:1；0.50 是深色底上的下限。
                tertiaryTextOpacity: increaseContrast ? 0.68 : 0.50,
                fillWhite: 0.06,
                scrimBlack: increaseContrast ? 0.66 : 0.58,
                borderOpacity: increaseContrast ? 0.32 : 0.14,
                backgroundLuminance: background,
                primaryTextLuminance: composite(ink: 1, opacity: primary, over: background))
        case .light:
            let primary = increaseContrast ? 0.94 : 0.86
            let background = 0.86
            return OverlaySurfaceTokens(
                ink: .dark,
                primaryTextOpacity: primary,
                secondaryTextOpacity: increaseContrast ? 0.86 : 0.68,
                tertiaryTextOpacity: increaseContrast ? 0.74 : 0.55,
                fillWhite: increaseContrast ? 0.82 : 0.72,
                scrimBlack: 0.10,
                borderOpacity: increaseContrast ? 0.34 : 0.16,
                backgroundLuminance: background,
                primaryTextLuminance: composite(ink: 0, opacity: primary, over: background))
        }
    }

    private static func composite(ink: Double, opacity: Double, over background: Double) -> Double {
        ink * opacity + background * (1 - opacity)
    }
}

// MARK: - 对比度

/// WCAG 风格的相对亮度与对比度比值。灰度输入（0…1），用于判定文字是否还读得清。
public enum HIGContrast {
    public static func relativeLuminance(_ channel: Double) -> Double {
        let c = min(max(channel, 0), 1)
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    public static func ratio(foreground: Double, background: Double) -> Double {
        let a = relativeLuminance(foreground)
        let b = relativeLuminance(background)
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    public static func passesText(_ ratio: Double) -> Bool { ratio >= 4.5 }
    public static func passesLargeText(_ ratio: Double) -> Bool { ratio >= 3.0 }
}

// MARK: - 动效降级

public enum OverlayMotion {
    /// Reduce Motion 开启时不播放非必要动画，直接落位。
    public static func duration(_ base: TimeInterval, reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : base
    }
}

// MARK: - 文案宽度预算

/// 320pt 侧栏面板的页脚可用宽度。提示语超宽会折出孤字，必须在文案层就受约束。
public enum OverlayTextBudget {
    /// 面板宽 320pt，左右各 10pt 内边距。
    public static let footerLineWidth: CGFloat = 300

    /// 保守估算行宽：CJK/全角标点/箭头按 1em，ASCII 按 0.55em，空格 0.3em。
    public static func estimatedWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        var em: CGFloat = 0
        for scalar in text.unicodeScalars {
            switch scalar {
            case " ":
                em += 0.3
            case "\t":
                em += 1.2
            case _ where scalar.value >= 0x2000:
                em += 1.0
            default:
                em += 0.55
            }
        }
        return em * fontSize
    }
}
