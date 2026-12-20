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
    /// 文本容器可见宽度；传入时超长文本自动左滚，保证末尾字符与光标始终可见。
    public let maxTextWidth: Double?
    /// 字体排版宽度（由 App 层用同一字体测量），不写死任何字符的宽度。
    public let measureTextWidth: (String) -> Double

    public init(isActive: Bool, text: String, placeholder: String,
                maxTextWidth: Double? = nil,
                measureTextWidth: @escaping (String) -> Double) {
        self.isActive = isActive
        self.text = text
        self.placeholder = placeholder
        self.maxTextWidth = maxTextWidth
        self.measureTextWidth = measureTextWidth
    }

    /// 未激活时连静态竖线都不画。
    public var showsCaret: Bool { isActive }

    /// 占位文字只在没有输入时出现；激活后它仍然显示，但要右移让位给光标。
    public var showsPlaceholder: Bool { text.isEmpty }

    private var measuredWidth: Double {
        measureTextWidth(text)
    }

    /// 超出可见宽度时向左滚动的偏移量（<= 0）。
    public var textOffset: Double {
        guard let maxTextWidth, maxTextWidth > 0, measuredWidth > maxTextWidth else { return 0 }
        return -(measuredWidth - maxTextWidth)
    }

    /// 激活且空 → 内边距；激活且有文本 → 内边距 + 文本排版宽度（夹在可见宽内）。
    public var caretX: Double {
        guard isActive else { return Self.horizontalPadding }
        let advance = maxTextWidth.map { min(measuredWidth, max(0, $0)) } ?? measuredWidth
        return Self.horizontalPadding + advance
    }

    /// 未激活：占位从内边距开始；激活且空：光标在内边距，占位放到光标之后。
    public var placeholderX: Double {
        Self.horizontalPadding + (isActive ? Self.caretAdvance : 0)
    }
}
