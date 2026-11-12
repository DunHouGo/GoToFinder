import Foundation
import ApplicationServices
import GoToFinderKit

private final class StampCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

enum HardeningTests {
    static func register(_ suite: TestSuite) {
        suite.test("global AX messaging timeout is bounded and can be applied") {
            // 默认超时是无限等：目标窗口不响应就会把调用线程（常常是主线程）冻住。
            try expectGreaterThanOrEqual(AXSupport.messagingTimeoutSeconds, 0.05,
                                         "timeout must be long enough to be useful")
            try expectLessThanOrEqual(AXSupport.messagingTimeoutSeconds, 1.0,
                                      "timeout must stay under a second")
            let rc = AXSupport.enableGlobalMessagingTimeout()
            try expectEqual(rc, .success, "global AX timeout rc=\(rc.rawValue)")
        }

        suite.test("window notification registration retries until something is added") {
            let failed = WindowNotificationRegistration(added: 0, firstFailure: .cannotComplete)
            try expect(!failed.shouldRememberWindow,
                       "no notification added → must retry on the next scan")
            try expect(failed.describe.contains("25204"),
                       "log must carry the real AX error code, got \(failed.describe)")
            let partial = WindowNotificationRegistration(added: 2, firstFailure: .notificationUnsupported)
            try expect(partial.shouldRememberWindow,
                       "at least one notification registered → remember the window")
            try expect(partial.describe.contains("25207"),
                       "partial registration still records the failing code, got \(partial.describe)")
        }

        suite.test("diagnostics timestamp formatter is reused under concurrency") {
            let stamps = StampCollector()
            DispatchQueue.concurrentPerform(iterations: 8) { _ in
                for _ in 0..<200 {
                    stamps.append(Diagnostics.timestamp(Date()))
                }
            }
            let all = stamps.values
            try expectEqual(all.count, 1600, "every call returns a stamp")
            let pattern = try NSRegularExpression(pattern: "^\\d{2}:\\d{2}:\\d{2}\\.\\d{3}$")
            for stamp in all {
                let range = NSRange(stamp.startIndex..<stamp.endIndex, in: stamp)
                try expect(pattern.firstMatch(in: stamp, range: range) != nil,
                           "bad timestamp \"\(stamp)\"")
            }
        }
    }
}
