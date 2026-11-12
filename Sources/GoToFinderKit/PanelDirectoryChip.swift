/// 浮层“当前目录” chip 的两段式取值。
///
/// 面板目录要靠 AX 读取，实测 200ms 以上；放在浮层显示路径上会直接拖垮打开延迟。
/// 所以显示时只采用兜底值（Finder 上次目录），AX 读取在后台完成后再回写 chip。
///
/// 回写必须带代际令牌：期间换了面板、换了目录、浮层已关闭时，旧读取结果一律丢弃，
/// 不能覆盖新状态。
public struct PanelDirectoryChipState: Sendable {
    public private(set) var displayed: String?
    private var gate = LatestRequestGate()

    public init() {}

    /// 浮层显示：立刻采用兜底值（不读 AX），并作废此前所有在途读取。
    public mutating func beginDisplay(fallback: String?) -> (token: Int, value: String?) {
        let token = gate.begin()
        displayed = fallback
        return (token, displayed)
    }

    /// 已显示浮层的刷新：保留当前 chip，只作废旧读取；新结果回来再更新。
    public mutating func beginRefresh(fallback: String?) -> Int {
        let token = gate.begin()
        if displayed == nil { displayed = fallback }
        return token
    }

    /// 读取完成：过期结果返回 `false` 且不改动 chip。
    @discardableResult
    public mutating func complete(token: Int, resolved: String?) -> Bool {
        guard gate.isCurrent(token) else { return false }
        if let resolved { displayed = resolved }
        return true
    }

    /// 浮层关闭 / 会话结束：作废在途读取。
    public mutating func invalidate() {
        _ = gate.begin()
    }
}
