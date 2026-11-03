import Foundation

/// 浮层内搜索：名称前缀优先 → 名称子串 → 路径子串 → 全拼首字母/全拼。
/// 空查询保持传入顺序；排序相同则保持原始相对顺序（稳定）。
public enum FolderSearch {
    public static func filter(_ items: [FolderSuggestion], query: String) -> [FolderSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        let ranked = items.enumerated().compactMap { offset, item -> (Int, Int, FolderSuggestion)? in
            guard let rank = rank(name: item.displayName, path: item.path, query: trimmed) else { return nil }
            return (rank, offset, item)
        }
        return ranked.sorted { lhs, rhs in
            lhs.0 != rhs.0 ? lhs.0 < rhs.0 : lhs.1 < rhs.1
        }.map(\.2)
    }

    /// 0 前缀 / 1 名称子串 / 2 路径子串 / 3 全拼首字母 / 4 全拼 / 5 完整路径子串；nil 不命中。
    public static func rank(name: String, path: String, query: String) -> Int? {
        let q = query.lowercased()
        guard !q.isEmpty else { return 0 }
        let lowerName = name.lowercased()
        let last = (path as NSString).lastPathComponent.lowercased()
        if lowerName.hasPrefix(q) || last.hasPrefix(q) { return 0 }
        if lowerName.contains(q) { return 1 }
        if last.contains(q) { return 2 }
        let latin = latinForm(name).lowercased()
        if initials(of: latin).contains(q) { return 3 }
        let compact = latin.replacingOccurrences(of: " ", with: "")
        if compact.contains(q) { return 4 }
        if path.lowercased().contains(q) { return 5 }
        return nil
    }

    private static func latinForm(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    /// "zhuo mian" → "zm"。
    private static func initials(of latin: String) -> String {
        latin.split(whereSeparator: { !$0.isLetter }).compactMap { $0.first }.map(String.init).joined()
    }
}

/// Esc 的两段式语义：先清空过滤，只有已经为空时才关浮层。
public enum OverlayEscape {
    public enum Outcome: Equatable, Sendable {
        case clearQuery
        case closeOverlay
    }

    public static func outcome(query: String) -> Outcome {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .closeOverlay : .clearQuery
    }
}
