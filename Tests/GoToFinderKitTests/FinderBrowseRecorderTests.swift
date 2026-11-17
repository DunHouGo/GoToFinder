import Foundation
import GoToFinderKit

/// Finder 浏览记录的停留判定：目录变化后驻留满 3 秒才记一次，
/// 连续相同目录去重，中途换目录撤掉旧目录的记录。
enum FinderBrowseRecorderTests {
    private static let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    static func register(_ suite: TestSuite) {
        suite.test("no record before the 3s dwell elapses") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            try expectNil(rec.evaluate(now: t0.addingTimeInterval(2.9)),
                          "停留不足 3 秒绝不能写入记录")
        }

        suite.test("records once the dwell reaches 3s") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            try expectEqual(rec.evaluate(now: t0.addingTimeInterval(3.0)), "/a")
        }

        suite.test("leaving before 3s cancels the old directory") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            rec.directoryChanged(to: "/b", at: t0.addingTimeInterval(1))
            try expectNil(rec.evaluate(now: t0.addingTimeInterval(3.0)),
                          "/a 只停留了 1 秒，不该记录")
            try expectEqual(rec.evaluate(now: t0.addingTimeInterval(4.0)), "/b",
                            "/b 从 1s 起停留满 3 秒，应记录")
        }

        suite.test("consecutive same directory records only once") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            try expectEqual(rec.evaluate(now: t0.addingTimeInterval(3.0)), "/a")
            try expectNil(rec.evaluate(now: t0.addingTimeInterval(10.0)),
                          "一直停在同一个目录不应反复追加记录")
        }

        suite.test("returning to a directory records again") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            _ = rec.evaluate(now: t0.addingTimeInterval(3))
            rec.directoryChanged(to: "/b", at: t0.addingTimeInterval(4))
            _ = rec.evaluate(now: t0.addingTimeInterval(7))
            rec.directoryChanged(to: "/a", at: t0.addingTimeInterval(8))
            try expectEqual(rec.evaluate(now: t0.addingTimeInterval(11.0)), "/a",
                            "离开后再次进入要重新记录")
        }

        suite.test("duplicate update for the same path keeps the original dwell start") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/a", at: t0)
            rec.directoryChanged(to: "/a", at: t0.addingTimeInterval(2))
            try expectEqual(rec.evaluate(now: t0.addingTimeInterval(3.0)), "/a",
                            "同一目录的重复事件不得重置计时起点")
        }

        suite.test("root path is never recorded") {
            var rec = FinderBrowseRecorder()
            rec.directoryChanged(to: "/", at: t0)
            try expectNil(rec.evaluate(now: t0.addingTimeInterval(5.0)),
                          "卷根不是用户浏览的目录")
        }
    }
}
