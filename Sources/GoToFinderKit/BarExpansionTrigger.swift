import Foundation

/// 二次面板的展开条件：输入区聚焦或查询非空；两者都不满足就收起。
/// 没有内容时不展开，避免出现一片空白的面板。
public enum BarExpansionTrigger {
    public static func shouldExpand(focused: Bool, query: String, hasContent: Bool) -> Bool {
        let hasQuery = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard focused || hasQuery else { return false }
        return hasContent
    }
}
