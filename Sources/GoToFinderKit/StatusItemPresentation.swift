import Foundation

/// 菜单栏图标实际可用的来源。菜单栏里最容易“装了但看不见”的情况是
/// SF Symbol 取不到、或图像与标题都为空导致宽度塌成 0。
public enum StatusItemIconChoice: Equatable, Sendable {
    /// 用应用图标同款字形（文件夹 + 跳转箭头）画出的 template 图，菜单栏与应用图标视觉一致。
    case appGlyph
    case symbol(name: String)
    case appIcon
    case text(String)
}

public struct StatusItemPresentation: Equatable, Sendable {
    public let icon: StatusItemIconChoice
    /// 菜单栏图标必须是 template image，才能跟随深浅色菜单栏自动反色。
    public let isTemplate: Bool
    /// 仅文字兜底时非空；有图时为空，避免图 + 字重复占宽。
    public let title: String

    public init(icon: StatusItemIconChoice, isTemplate: Bool, title: String) {
        self.icon = icon
        self.isTemplate = isTemplate
        self.title = title
    }
}

public enum StatusItemPresentationPolicy {
    public static let fallbackTitle = "GF"

    /// 菜单栏首选符号。实测墨迹 14.5×12pt（宽高比 1.21），
    /// 能在 18pt 正方形内达到邻居系统图标的 13pt 墨迹高度；
    /// 旧的 `folder.badge.gearshape` 墨迹宽高比 1.41，最多只能到 12.7pt，故换掉。
    public static let preferredSymbolName = "folder.fill"
    /// 首选符号的实测墨迹宽高比，供 `StatusItemIconSizing.reachesNeighborInkHeight` 校验。
    public static let preferredSymbolInkAspect: CGFloat = 14.5 / 12

    public static func decide(symbolName: String,
                              symbolAvailable: Bool,
                              appGlyphAvailable: Bool = false,
                              appIconAvailable: Bool) -> StatusItemPresentation {
        if symbolAvailable {
            return StatusItemPresentation(icon: .symbol(name: symbolName),
                                          isTemplate: true,
                                          title: "")
        }
        if appGlyphAvailable {
            return StatusItemPresentation(icon: .appGlyph, isTemplate: true, title: "")
        }
        if appIconAvailable {
            return StatusItemPresentation(icon: .appIcon, isTemplate: true, title: "")
        }
        return StatusItemPresentation(icon: .text(fallbackTitle),
                                      isTemplate: true,
                                      title: fallbackTitle)
    }

    /// 宽度为 0、或既无图又无文字时，状态项在菜单栏上完全不可见。
    public static func isVisible(hasImage: Bool, title: String, width: Double) -> Bool {
        guard width > 0 else { return false }
        return hasImage || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 状态项窗口是否真的落在屏幕范围内。Hidden Bar / Bartender 折叠时会把
    /// 状态项窗口移到屏幕左侧之外（实测 x=-4417），此时图标“存在但不可见”。
    public static func isOnScreen(frameX: Double, frameWidth: Double,
                                  screenMinX: Double, screenMaxX: Double) -> Bool {
        guard frameWidth > 0 else { return false }
        return frameX + frameWidth > screenMinX && frameX < screenMaxX
    }
}
