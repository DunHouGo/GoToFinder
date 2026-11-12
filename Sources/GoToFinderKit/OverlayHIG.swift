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

/// 控件的统一圆角。浮层里的 chip、输入区、焦点环、设置页输入框都读这个值。
public enum OverlayControlMetrics {
    public static let cornerRadius: CGFloat = 6
}

/// 页脚“撤销”是纯文本链接，视觉高度约 17pt；AppKit 命中矩形要单独撑到 28pt。
public enum OverlayUndoLink {
    public static let minimumHitWidth = OverlayMetrics.hitSize(for: .undo).width
    public static let minimumHitHeight = OverlayMetrics.hitSize(for: .undo).height

    /// 文本自身更高时保留原高度，不再压缩。
    public static func hitHeight(textHeight: CGFloat) -> CGFloat {
        max(textHeight, minimumHitHeight)
    }
}

// MARK: - 侧栏行文字

public struct OverlaySidebarRowTokens: Equatable, Sendable {
    public let nameOpacity: Double
    public let pathOpacity: Double
    public let trailingOpacity: Double
    /// 整行透明度恒为 1：缺失/次要状态只下调文字 token，不能把整行压暗。
    public let rowOpacity: Double
    /// 选中态是否声明 `.isSelected` 无障碍 trait。
    public let announcesSelection: Bool

    public init(nameOpacity: Double, pathOpacity: Double, trailingOpacity: Double,
                rowOpacity: Double, announcesSelection: Bool) {
        self.nameOpacity = nameOpacity
        self.pathOpacity = pathOpacity
        self.trailingOpacity = trailingOpacity
        self.rowOpacity = rowOpacity
        self.announcesSelection = announcesSelection
    }
}

/// 侧栏（320pt 面板）行的文字层级全部来自表面 token：
/// 增强对比度时 `secondary/tertiary` 会一起提亮，缺失行只降一级，不再整行乘 0.55。
public enum OverlaySidebarRowStyle {
    public static func tokens(surface: OverlaySurfaceTokens,
                              isMissing: Bool,
                              isSelected: Bool) -> OverlaySidebarRowTokens {
        OverlaySidebarRowTokens(
            nameOpacity: isMissing ? surface.secondaryTextOpacity : surface.primaryTextOpacity,
            pathOpacity: isMissing ? surface.tertiaryTextOpacity : surface.secondaryTextOpacity,
            trailingOpacity: surface.tertiaryTextOpacity,
            rowOpacity: 1,
            announcesSelection: isSelected)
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
    /// `surfaceOpacity` 只缩放背景，不碰文字/图标透明度；1 表示维持当前观感。
    /// 低于 1 时按“最坏底图”（与 ink 相反的全白/全黑）混入来推算等效亮度，
    /// 供 `OverlaySurfaceOpacity` 判定对比度。
    public static func tokens(tone: OverlaySurfaceTone,
                              increaseContrast: Bool,
                              surfaceOpacity: Double = 1) -> OverlaySurfaceTokens {
        let base = baseTokens(tone: tone, increaseContrast: increaseContrast)
        guard surfaceOpacity < 1 else { return base }
        let opacity = min(max(surfaceOpacity, 0), 1)
        let backdrop: Double = tone == .dark ? 1 : 0
        let background = opacity * base.backgroundLuminance + (1 - opacity) * backdrop
        return OverlaySurfaceTokens(
            ink: base.ink,
            primaryTextOpacity: base.primaryTextOpacity,
            secondaryTextOpacity: base.secondaryTextOpacity,
            tertiaryTextOpacity: base.tertiaryTextOpacity,
            fillWhite: base.fillWhite,
            scrimBlack: base.scrimBlack,
            borderOpacity: base.borderOpacity,
            backgroundLuminance: background,
            primaryTextLuminance: composite(ink: base.ink == .light ? 1 : 0,
                                            opacity: base.primaryTextOpacity,
                                            over: background))
    }

    private static func baseTokens(tone: OverlaySurfaceTone,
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

// MARK: - 表面背景不透明度

/// 浮层背景可调不透明度（1 = 当前观感）。下限不是拍脑袋的滑块端点，而是由对比度反算：
/// 把表面按不透明度混入“最坏底图”（深色外观假设桌面全白、浅色外观假设全黑），
/// 要求正文与次要文字都还满足 `requiredRatio`。Increase Contrast 时目标抬到 7:1，
/// 并额外保证不低于普通外观的下限（用户要求“开了增强对比度，下限只能更高”）。
public enum OverlaySurfaceOpacity {
    public static let defaultValue: Double = 1
    /// 滑块本身的可拖范围；真正下限还会按外观/对比度再夹紧。
    public static let allowedPercent: ClosedRange<Int> = 50...100

    public static func requiredRatio(increaseContrast: Bool) -> Double {
        increaseContrast ? 7 : 4.5
    }

    public static func minimum(tone: OverlaySurfaceTone, increaseContrast: Bool) -> Double {
        let normal = contrastMinimum(tone: tone, increaseContrast: false,
                                     ratio: requiredRatio(increaseContrast: false))
        guard increaseContrast else { return normal }
        let strong = contrastMinimum(tone: tone, increaseContrast: true,
                                     ratio: requiredRatio(increaseContrast: true))
        return min(1, max(strong, normal + 0.05))
    }

    public static func minimumPercent(tone: OverlaySurfaceTone,
                                      increaseContrast: Bool) -> Int {
        Int((minimum(tone: tone, increaseContrast: increaseContrast) * 100).rounded())
    }

    public static func clamped(_ opacity: Double, tone: OverlaySurfaceTone,
                               increaseContrast: Bool) -> Double {
        min(max(opacity, minimum(tone: tone, increaseContrast: increaseContrast)),
            defaultValue)
    }

    /// 下限处正文 / 次要文字里更低的那个对比度（供断言与诊断）。
    public static func contrast(at opacity: Double, tone: OverlaySurfaceTone,
                                increaseContrast: Bool) -> Double {
        let tokens = OverlaySurfaceStyle.tokens(tone: tone, increaseContrast: increaseContrast)
        let background = background(at: opacity, tone: tone, base: tokens)
        let ink: Double = tokens.ink == .light ? 1 : 0
        return [tokens.primaryTextOpacity, tokens.secondaryTextOpacity].map { textOpacity in
            let foreground = ink * textOpacity + background * (1 - textOpacity)
            return HIGContrast.ratio(foreground: foreground, background: background)
        }.min() ?? 1
    }

    public static func percent(_ opacity: Double) -> Int {
        let clamped = min(max(opacity, Double(allowedPercent.lowerBound) / 100),
                          Double(allowedPercent.upperBound) / 100)
        return Int((clamped * 100).rounded())
    }

    public static func opacity(percent: Int) -> Double {
        Double(min(max(percent, allowedPercent.lowerBound), allowedPercent.upperBound)) / 100
    }

    private static func contrastMinimum(tone: OverlaySurfaceTone, increaseContrast: Bool,
                                        ratio: Double) -> Double {
        let tokens = OverlaySurfaceStyle.tokens(tone: tone, increaseContrast: increaseContrast)
        let ink: Double = tokens.ink == .light ? 1 : 0
        func passes(_ opacity: Double) -> Bool {
            let background = background(at: opacity, tone: tone, base: tokens)
            for textOpacity in [tokens.primaryTextOpacity, tokens.secondaryTextOpacity] {
                let foreground = ink * textOpacity + background * (1 - textOpacity)
                if HIGContrast.ratio(foreground: foreground, background: background) < ratio {
                    return false
                }
            }
            return true
        }
        guard !passes(0) else { return 0 }
        guard passes(1) else { return 1 }
        var low = 0.0
        var high = 1.0
        for _ in 0..<50 {
            let mid = (low + high) / 2
            if passes(mid) { high = mid } else { low = mid }
        }
        // 向上取整到 1%，避免滑块显示 82% 而实际被夹到 82.2% 的口径不一致。
        return (high * 100).rounded(.up) / 100
    }

    private static func background(at opacity: Double, tone: OverlaySurfaceTone,
                                   base: OverlaySurfaceTokens) -> Double {
        let value = min(max(opacity, 0), 1)
        let backdrop: Double = tone == .dark ? 1 : 0
        return value * base.backgroundLuminance + (1 - value) * backdrop
    }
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
