import Foundation

/// 浮层搜索词与面板自身搜索框的同步规则（纯逻辑，便于测试副作用）。
public enum PanelSearchSync {
    /// 80–120ms 之间，既能跟上输入又不会每个字符都打一次 AX。
    public static let debounceMilliseconds = 100
    /// 面板搜索框的无障碍标识（实测 NSOpenPanel 的字段 id 为 Search）。
    public static let fieldIdentifier = "Search"

    public static func keyword(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 返回要写入面板的值；`nil` 表示不动。空串表示清空面板搜索框。
    public static func write(for query: String, previous: String) -> String? {
        let current = keyword(query)
        guard current != keyword(previous) else { return nil }
        return current
    }

    /// 浮层隐藏 / Esc 关闭时必须清空，否则面板会永远停在过滤状态。
    public static let onHideWrite: String? = ""

    /// 文本类控件：只有这些角色才可能“接手”用户输入。
    public static let textEntryRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]

    /// 面板里另一个文本框（新建文件夹的命名框、另存为的文件名框……）持有焦点时，
    /// 按键属于它而不是浮层：浮层必须让出键盘，也不能再把关键字抄进面板搜索框。
    /// 面板自己的搜索框（id 为 `fieldIdentifier`）仍然归浮层，输入即搜不变。
    public static func shouldYieldText(focusedRole: String?, focusedIdentifier: String?) -> Bool {
        guard let role = focusedRole, textEntryRoles.contains(role) else { return false }
        return focusedIdentifier != fieldIdentifier
    }
}

/// 记录已经写入面板的关键字，避免重复写同值；关闭/重开时强制清空。
public struct PanelSearchSyncState: Sendable {
    public private(set) var lastWritten: String?

    public init() {}

    public mutating func plan(for query: String) -> String? {
        PanelSearchSync.write(for: query, previous: lastWritten ?? "")
    }

    public mutating func markWritten(_ value: String?) {
        lastWritten = value
    }

    /// 浮层关闭：无论上一次写的是什么，都补一次空串，面板不能留在过滤状态。
    public mutating func planForHide() -> String { "" }

    /// 浮层重新出现：防御性清空，避免上一个会话的搜索词残留。
    public mutating func planForShow() -> String { "" }
}
