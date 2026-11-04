import Foundation

/// 横栏输入区光标的纯几何：只有真正进入输入态时才画光标，x 由文本的真实排版宽度决定。
/// 坐标系以“文本容器”左边缘为 0，`horizontalPadding` 是文本起点到容器左边缘的间距。
public struct BarInputCaretModel {
    public static let horizontalPadding: Double = 10
    public static let caretWidth: Double = 1.4
    public static let caretGap: Double = 3.6
    /// 光标本身 + 与后一个字符的间隙：激活且无文本时，占位文字要让出这段宽度。
    public static let caretAdvance: Double = caretWidth + caretGap

    public let isActive: Bool
    public let text: String
    public let placeholder: String
    /// 字体排版宽度（由 App 层用同一字体测量），不写死任何字符的宽度。
    public let measureTextWidth: (String) -> Double

    public init(isActive: Bool, text: String, placeholder: String,
                measureTextWidth: @escaping (String) -> Double) {
        self.isActive = isActive
        self.text = text
        self.placeholder = placeholder
        self.measureTextWidth = measureTextWidth
    }

    /// 未激活时连静态竖线都不画。
    public var showsCaret: Bool { isActive }

    /// 占位文字只在没有输入时出现；激活后它仍然显示，但要右移让位给光标。
    public var showsPlaceholder: Bool { text.isEmpty }

    /// 激活且空 → 内边距；激活且有文本 → 内边距 + 文本排版宽度。
    public var caretX: Double {
        Self.horizontalPadding + (isActive ? measureTextWidth(text) : 0)
    }

    /// 未激活：占位从内边距开始；激活且空：光标在内边距，占位放到光标之后。
    public var placeholderX: Double {
        Self.horizontalPadding + (isActive ? Self.caretAdvance : 0)
    }
}
