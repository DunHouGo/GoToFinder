import Foundation
import GoToFinderKit

/// 记录“同时有几个 jump 在跑”的探针。
private final class ConcurrencyProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private var peak = 0
    private var finished = 0
    private var order: [Int] = []

    func enter(_ id: Int) {
        lock.lock()
        running += 1
        peak = max(peak, running)
        order.append(id)
        lock.unlock()
    }

    func leave() {
        lock.lock()
        running -= 1
        finished += 1
        lock.unlock()
    }

    var snapshot: (peak: Int, finished: Int, order: [Int]) {
        lock.lock()
        defer { lock.unlock() }
        return (peak, finished, order)
    }
}

enum SerialTaskQueueTests {
    static func register(_ suite: TestSuite) {
        suite.test("jump queue runs one body at a time in FIFO order") {
            let queue = SerialTaskQueue()
            let probe = ConcurrencyProbe()
            for id in 0..<5 {
                queue.enqueue {
                    probe.enter(id)
                    // 真实 jump 会在 AX 等待处挂起；没有串行化时这里必然交叠。
                    try? await Task.sleep(nanoseconds: 5_000_000)
                    probe.leave()
                }
            }
            await queue.waitUntilIdle()
            let result = probe.snapshot
            try expectEqual(result.finished, 5, "all queued jumps run")
            try expectEqual(result.peak, 1, "only one jump writes the form at a time")
            try expectEqual(result.order, [0, 1, 2, 3, 4], "FIFO order")
        }

        suite.test("a later jump waits for the previous one even when it was already superseded") {
            let queue = SerialTaskQueue()
            let probe = ConcurrencyProbe()
            queue.enqueue {
                probe.enter(1)
                try? await Task.sleep(nanoseconds: 10_000_000)
                probe.leave()
            }
            queue.enqueue {
                probe.enter(2)
                probe.leave()
            }
            await queue.waitUntilIdle()
            try expectEqual(probe.snapshot.order, [1, 2], "second body starts after the first finishes")
            try expectEqual(probe.snapshot.peak, 1, "never overlap")
        }
    }
}
