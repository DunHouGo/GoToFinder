import Foundation

/// 把 async 工作串成一条链：后入队的工作等前一个完成才开始。
///
/// 跳转有三个入口（撤销自动跳转、自动跳转、手动跳转），它们都会写面板的路径表单并
/// 发 Return。只要有两个交叠，就会出现“A 刚写完 B 覆盖、Return 落到别的目录”这种
/// 无法复核的竞态，所以三个入口共用同一个实例。
///
/// 选择用队列而不是把 `DialogJumper` 改成 actor：jumper 的 AX 桥接与事件发送协议都是
/// 同步的，且测试与诊断探针直接构造它；改成 actor 会把 async 传染到所有桥接与探针，
/// 改动面远大于收益。队列只约束“同时在跑”，不改变 jumper 本身。
///
/// 标记为 `@MainActor` 的工作闭包：跳转入口全在主线程（AppCoordinator），入队的工作也
/// 必须回到主线程执行——否则 UI 更新与 AX 调用会离开主线程。
public final class SerialTaskQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var tail: Task<Void, Never>?

    public init() {}

    /// 入队。返回的任务在轮到它时才开始执行。
    @discardableResult
    public func enqueue(_ work: @escaping @MainActor @Sendable () async -> Void) -> Task<Void, Never> {
        lock.lock()
        let previous = tail
        let task = Task { @MainActor [previous] in
            await previous?.value
            await work()
        }
        tail = task
        lock.unlock()
        return task
    }

    /// 等待当前已入队的全部工作完成。
    public func waitUntilIdle() async {
        lock.lock()
        let current = tail
        lock.unlock()
        await current?.value
    }
}
