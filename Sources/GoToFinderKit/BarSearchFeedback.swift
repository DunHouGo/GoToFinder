import Foundation

public enum BarSearchMatchKind: Equatable, Sendable {
    case prefix
    case substring
    case pinyin
    case none
}

public struct BarSearchHighlight: Equatable, Sendable {
    public let kind: BarSearchMatchKind
    /// UTF-16 区间（直接喂给 NSAttributedString）。拼音命中无法逐字对齐，整名强调。
    public let ranges: [NSRange]

    public init(kind: BarSearchMatchKind, ranges: [NSRange]) {
        self.kind = kind
        self.ranges = ranges
    }
}

public enum BarRowEmphasis: Equatable, Sendable {
    case none
    case hover
    case selected
}

public enum BarEmptyKind: Equatable, Sendable {
    case none
    case noInput
    case noMatch
    case loading
}

/// 横栏输入区的视觉反馈 token 与纯逻辑：焦点淡入、结果淡入、关键字高亮、空态分类。
public enum BarSearchFeedback {
    public static let focusFadeDuration = 0.12
    public static let resultsFadeDuration = 0.15
    public static let panelTransitionDuration = 0.16
    public static let keyEmphasisDuration = 0.08
    public static let caretPeriod = 0.5

    /// 行底色优先级：键盘选中 > 鼠标 hover > 无；两种行（文件夹/文件）共用。
    public static func rowEmphasis(selected: Bool, hovered: Bool) -> BarRowEmphasis {
        if selected { return .selected }
        return hovered ? .hover : .none
    }

    /// 行底色透明度（0–1），由 emphasis 决定。
    public static func rowFillOpacity(_ emphasis: BarRowEmphasis) -> Double {
        switch emphasis {
        case .none: return 0
        case .hover: return 0.06
        case .selected: return 0.16
        }
    }

    public static func caretVisible(at elapsed: Double) -> Bool {
        guard elapsed >= 0 else { return true }
        return Int(floor(elapsed / caretPeriod)) % 2 == 0
    }

    public static func emptyKind(query: String, hasItems: Bool, isLoading: Bool) -> BarEmptyKind {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .noInput }
        if isLoading { return .loading }
        return hasItems ? .none : .noMatch
    }

    /// 只高亮结果行里的匹配片段：前缀 → 开头，子串 → 命中位置，全拼 → 整名。
    public static func highlight(name: String, query: String) -> BarSearchHighlight {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !name.isEmpty else {
            return BarSearchHighlight(kind: .none, ranges: [])
        }
        let folded = trimmed.lowercased()
        let lowerName = name.lowercased()
        let nameLength = (name as NSString).length

        if lowerName.hasPrefix(folded) {
            let length = (trimmed as NSString).length
            return BarSearchHighlight(kind: .prefix, ranges: [NSRange(location: 0, length: length)])
        }
        if let range = lowerName.range(of: folded) {
            return BarSearchHighlight(kind: .substring, ranges: [NSRange(range, in: lowerName)])
        }
        // 全拼 / 首字母：把名字转成无音标、无空格的拉丁串再比对。
        let latin = (name.applyingTransform(.toLatin, reverse: false) ?? "")
            .applyingTransform(.stripDiacritics, reverse: false)?
            .lowercased()
            .replacingOccurrences(of: " ", with: "") ?? ""
        if !latin.isEmpty, latin.contains(folded) {
            return BarSearchHighlight(kind: .pinyin, ranges: [NSRange(location: 0, length: nameLength)])
        }
        return BarSearchHighlight(kind: .none, ranges: [])
    }
}
