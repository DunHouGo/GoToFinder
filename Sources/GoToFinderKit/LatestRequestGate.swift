/// 异步回调的“是否仍是最新请求”判定。
///
/// 延迟 hide、防抖搜索这类回调在真正落地前必须再确认一次：期间是否又开始了新一轮
/// 会话或发出了新请求。否则旧的延迟 hide 会关掉刚显示的浮层，旧查询的文件结果会
/// 覆盖新查询的结果。
public struct LatestRequestGate: Sendable {
    private var generation = 0

    public init() {}

    /// 开始一轮新会话/新请求，返回这轮的令牌；此前发出的令牌全部失效。
    public mutating func begin() -> Int {
        generation &+= 1
        return generation
    }

    public func isCurrent(_ token: Int) -> Bool {
        token == generation
    }
}
