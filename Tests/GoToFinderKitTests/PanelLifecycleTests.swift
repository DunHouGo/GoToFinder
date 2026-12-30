import Foundation
import ApplicationServices
import GoToFinderKit

enum PanelLifecycleTests {
    private static func panel(pid: pid_t = 4321,
                              identifier: String? = "open-panel",
                              title: String = "Open",
                              originX: CGFloat = 100) -> PanelInfo {
        PanelInfo(pid: pid, bundleID: "com.example.app", appName: "Example", kind: .open,
                  frame: CGRect(x: originX, y: 100, width: 600, height: 400),
                  identifier: identifier, title: title)
    }

    static func register(_ suite: TestSuite) {
        // 面板关闭 / 取消（Cancel、Esc 最终都会销毁面板窗口）→ 立即隐藏。
        suite.test("destroyed notification hides overlay") {
            try expectEqual(PanelNotificationRouter.action(for: kAXUIElementDestroyedNotification as String), .hide)
        }

        // 托盘 / 最小化 → 隐藏。
        suite.test("miniaturized notification hides overlay") {
            try expectEqual(PanelNotificationRouter.action(for: kAXWindowMiniaturizedNotification as String), .hide)
        }

        suite.test("application hidden hides overlay") {
            try expectEqual(PanelNotificationRouter.action(for: kAXApplicationHiddenNotification as String), .hide)
        }

        suite.test("application deactivated hides overlay") {
            try expectEqual(PanelNotificationRouter.action(for: kAXApplicationDeactivatedNotification as String), .hide)
        }

        // 移动 / 缩放 → 按新 frame 重算位置。
        suite.test("window moved refreshes frame") {
            try expectEqual(PanelNotificationRouter.action(for: kAXWindowMovedNotification as String), .refreshFrame)
        }

        suite.test("window resized refreshes frame") {
            try expectEqual(PanelNotificationRouter.action(for: kAXWindowResizedNotification as String), .refreshFrame)
        }

        // 新窗口 / Sheet / App 激活 → 重新评估是否有面板。
        suite.test("window created reevaluates") {
            try expectEqual(PanelNotificationRouter.action(for: kAXWindowCreatedNotification as String), .reevaluate)
        }

        suite.test("sheet created reevaluates") {
            try expectEqual(PanelNotificationRouter.action(for: kAXSheetCreatedNotification as String), .reevaluate)
        }

        suite.test("application activated reevaluates") {
            try expectEqual(PanelNotificationRouter.action(for: kAXApplicationActivatedNotification as String), .reevaluate)
        }

        // 切换目录时目标 App 忙着加载，AX 读取超时（cannotComplete）≠ 面板关闭。
        suite.test("a timed out role read keeps the panel") {
            let probe = PanelProbe.evaluate(role: .cannotComplete, frame: { (.success, .zero) })
            try expectEqual(probe, .busy)
        }
        suite.test("a timed out frame read keeps the panel") {
            let probe = PanelProbe.evaluate(role: .success, frame: { (.cannotComplete, nil) })
            try expectEqual(probe, .busy)
        }
        suite.test("a busy panel is not asked for its frame") {
            var frameReads = 0
            _ = PanelProbe.evaluate(role: .cannotComplete, frame: {
                frameReads += 1
                return (.cannotComplete, nil)
            })
            try expectEqual(frameReads, 0, "each extra read blocks the main thread for 250ms")
        }
        suite.test("a destroyed element is gone") {
            let probe = PanelProbe.evaluate(role: .invalidUIElement, frame: { (.success, .zero) })
            try expectEqual(probe, .gone)
        }
        suite.test("a collapsed frame is gone") {
            let probe = PanelProbe.evaluate(role: .success, frame: {
                (.success, CGRect(x: 0, y: 0, width: 0, height: 0))
            })
            try expectEqual(probe, .gone)
        }
        suite.test("a readable panel reports its frame") {
            let frame = CGRect(x: 100, y: 100, width: 600, height: 400)
            let probe = PanelProbe.evaluate(role: .success, frame: { (.success, frame) })
            try expectEqual(probe, .present(frame))
        }

        suite.test("unknown notification is ignored") {
            try expectNil(PanelNotificationRouter.action(for: "AXSomethingElse"))
        }

        suite.test("first panel shows overlay") {
            var tracker = ActivePanelTracker()
            try expectEqual(tracker.appeared(panel()), .show)
            _ = try expectNotNil(tracker.current, "current")
        }

        suite.test("frame change is an update, not a new panel") {
            var tracker = ActivePanelTracker()
            _ = tracker.appeared(panel(originX: 100))
            let moved = panel(originX: 400)
            try expectEqual(tracker.appeared(moved), .ignore, "same identity should not rebuild overlay")
            try expect(tracker.updated(moved), "update should be accepted")
            try expectEqual(tracker.current?.frame, moved.frame, "current frame")
        }

        suite.test("activating another panel destroys the old overlay") {
            var tracker = ActivePanelTracker()
            _ = tracker.appeared(panel(pid: 4321, title: "Open"))
            try expectEqual(tracker.appeared(panel(pid: 9999, title: "Save")), .replace)
            try expectEqual(tracker.current?.pid, 9999, "current pid")
        }

        suite.test("stale panel updates are ignored") {
            var tracker = ActivePanelTracker()
            _ = tracker.appeared(panel(pid: 4321))
            try expect(!tracker.updated(panel(pid: 9999)), "stale update should be rejected")
            try expectEqual(tracker.current?.pid, 4321, "current pid stays")
        }

        suite.test("only the current panel close hides overlay") {
            var tracker = ActivePanelTracker()
            _ = tracker.appeared(panel(pid: 4321))
            try expect(!tracker.closed(pid: 9999), "stale close should be ignored")
            try expect(tracker.current != nil, "current stays")
            try expect(tracker.closed(pid: 4321), "current close should be accepted")
            try expectNil(tracker.current, "current cleared")
        }

        // 回归防线：应用失活（applicationDeactivated）不代表面板消失。
        // 面板元素还在屏幕上时，浮层必须保持可见，不能被自己隐藏掉。
        suite.test("deactivated app keeps overlay while panel is on screen") {
            let close = PanelHidePolicy.shouldClose(
                notification: kAXApplicationDeactivatedNotification as String,
                sameElement: false, panelAlive: true, panelOnScreen: true)
            try expect(!close, "panel still on screen should keep overlay")
        }

        suite.test("deactivated app hides overlay once panel is gone") {
            try expect(PanelHidePolicy.shouldClose(
                notification: kAXApplicationDeactivatedNotification as String,
                sameElement: false, panelAlive: false, panelOnScreen: false), "gone panel should hide")
            try expect(PanelHidePolicy.shouldClose(
                notification: kAXApplicationDeactivatedNotification as String,
                sameElement: false, panelAlive: true, panelOnScreen: false), "off-screen panel should hide")
        }

        suite.test("hidden app still hides overlay") {
            try expect(PanelHidePolicy.shouldClose(
                notification: kAXApplicationHiddenNotification as String,
                sameElement: false, panelAlive: true, panelOnScreen: true), "cmd-H hides panel")
        }

        suite.test("destroyed panel element hides overlay") {
            try expect(PanelHidePolicy.shouldClose(
                notification: kAXUIElementDestroyedNotification as String,
                sameElement: true, panelAlive: true, panelOnScreen: true), "destroyed element hides")
        }

        suite.test("z-order hide clears active panel tracker and returns closed pid") {
            var tracker = ActivePanelTracker()
            _ = tracker.appeared(panel(pid: 4321))
            let closedPid = tracker.closedCurrent()
            try expectEqual(closedPid, 4321, "returns active pid for cleanup")
            try expectNil(tracker.current, "active panel cleared after z-order hide")
            try expectNil(tracker.closedCurrent(), "second close returns nil")
            try expectEqual(tracker.appeared(panel(pid: 4321)), .show, "reopening same panel shows again")
        }
    }
}
