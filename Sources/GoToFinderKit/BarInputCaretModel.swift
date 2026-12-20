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
    /// 字符偏移（0...text.count）；默认在文本末尾。
    public let caretIndex: Int
    /// 是否处于全选状态（⌘A）。
    public let selectAll: Bool
    /// 文本容器可见宽度；传入时超长文本自动滚动，保证光标始终可见。
    public let maxTextWidth: Double?
    /// 字体排版宽度（由 App 层用同一字体测量），不写死任何字符的宽度。
    public let measureTextWidth: (String) -> Double

    public init(isActive: Bool, text: String, placeholder: String,
                caretIndex: Int? = nil,
                selectAll: Bool = false,
                maxTextWidth: Double? = nil,
                measureTextWidth: @escaping (String) -> Double) {
        self.isActive = isActive
        self.text = text
        self.placeholder = placeholder
        let count = text.count
        self.caretIndex = min(max(0, caretIndex ?? count), count)
        self.selectAll = selectAll
        self.maxTextWidth = maxTextWidth
        self.measureTextWidth = measureTextWidth
    }

    /// 未激活或全选时不画闪烁竖线。
    public var showsCaret: Bool { isActive && !selectAll }

    /// 激活且全选且有文本时显示选区底色。
    public var showsSelection: Bool { isActive && selectAll && !text.isEmpty }

    /// 占位文字只在没有输入时出现；激活后它仍然显示，但要右移让位给光标。
    public var showsPlaceholder: Bool { text.isEmpty }

    private var measuredWidth: Double {
        measureTextWidth(text)
    }

    private var prefixWidth: Double {
        if caretIndex >= text.count { return measuredWidth }
        if caretIndex <= 0 { return 0 }
        return measureTextWidth(String(text.prefix(caretIndex)))
    }

    public var selectionWidth: Double {
        measuredWidth
    }

    /// 超出可见宽度时向左滚动的偏移量（<= 0），保证当前光标始终落在可见区内。
    public var textOffset: Double {
        guard let maxTextWidth, maxTextWidth > 0, measuredWidth > maxTextWidth else { return 0 }
        let caret = prefixWidth
        // 若光标靠近末尾，则滚到末尾；否则滚到刚好显示光标的位置。
        if caret >= maxTextWidth {
            return -(caret - maxTextWidth)
        }
        return 0
    }

    /// 激活且空 → 内边距；激活且有文本 → 内边距 + 光标前文本排版宽度 + 滚动偏移。
    public var caretX: Double {
        guard isActive else { return Self.horizontalPadding }
        let raw = prefixWidth + textOffset
        let clamped = maxTextWidth.map { min(max(0, raw), max(0, $0)) } ?? max(0, raw)
        return Self.horizontalPadding + clamped
    }

    /// 未激活：占位从内边距开始；激活且空：光标在内边距，占位放到光标之后。
    public var placeholderX: Double {
        Self.horizontalPadding + (isActive ? Self.caretAdvance : 0)
    }
}
