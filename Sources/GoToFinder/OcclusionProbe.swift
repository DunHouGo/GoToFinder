import AppKit
import GoToFinderKit

/// `--probe-occlusion`：用真实 Open 面板验证可见性判定。
/// 依次打印（1）面板前台但未遮挡、（2）面板失活但未遮挡、（3）另一个进程的窗口盖住面板、（4）覆盖窗口退场。
@MainActor
enum OcclusionProbe {
    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
    }

    static func run() async -> Int32 {
        guard Permissions.accessibilityTrusted else {
            emit("RESULT: BLOCKED ax=false")
            return 3
        }
        guard let app = activateTextEdit() else {
            emit("RESULT: BLOCKED 无法启动 TextEdit")
            return 2
        }
        guard CGEventPoster().pressCommandO() else {
            emit("RESULT: BLOCKED ⌘O 发送失败")
            return 2
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard let window = findPanel(pid: app.processIdentifier),
              let frame = AXSupport.frame(of: window) else {
            emit("RESULT: BLOCKED 没有等到 Open 面板")
            return 2
        }
        let panelPID = app.processIdentifier
        emit("panel pid=\(panelPID) frame=\(frame)")

        let windows = OverlayZOrderMonitor.windowSnapshots()
        for (index, window) in windows.prefix(10).enumerated() {
            emit("window[\(index)] pid=\(window.pid) owner=\(window.ownerName) "
                + "layer=\(window.layer) alpha=\(window.alpha) frame=\(window.frame)")
        }

        let before = OverlayVisibilityPolicy.decide(panelFrame: frame, panelPID: panelPID,
                                                    overlayPID: getpid(), windows: windows)
        emit("case1 frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-") "
            + "decision=\(before.reasonText)")

        // 切到 Terminal（它的窗口不盖住面板中心），验证“面板 App 失活但无遮挡 → keep”。
        if let terminal = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.Terminal").first {
            terminal.activate()
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
        let deactivated = OverlayVisibilityPolicy.decide(
            panelFrame: frame, panelPID: panelPID, overlayPID: getpid(),
            windows: OverlayZOrderMonitor.windowSnapshots())
        emit("case2 frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-") "
            + "decision=\(deactivated.reasonText)  // 期望 keep")

        let cover = frame.insetBy(dx: -40, dy: -40)
        spawnCover(frame: cover)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        let covered = OverlayVisibilityPolicy.decide(
            panelFrame: frame, panelPID: panelPID, overlayPID: getpid(),
            windows: OverlayZOrderMonitor.windowSnapshots())
        // 语义已改为“遮挡不 hide”：浮层跟面板同层，被覆盖窗口一起盖住。
        emit("case3 cover=\(cover) decision=\(covered.reasonText)  // 期望 keep（遮挡不再 hide）")

        // 覆盖窗口进程 6 秒后自退，等它消失再判定。
        try? await Task.sleep(nanoseconds: 5_500_000_000)
        let restored = OverlayVisibilityPolicy.decide(
            panelFrame: frame, panelPID: panelPID, overlayPID: getpid(),
            windows: OverlayZOrderMonitor.windowSnapshots())
        emit("case4 cover gone decision=\(restored.reasonText)  // 期望 keep")

        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = CGEventPoster().pressEsc()
        emit("RESULT: DONE")
        return 0
    }

    /// 子进程：在指定区域铺一个普通层级窗口，证明“别的进程的窗口”会挡住面板。
    static func coverWindow(frame: CGRect, seconds: Double) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.level = .normal
        window.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.85)
        window.isOpaque = false
        window.orderFrontRegardless()
        print("cover window frame=\(frame) pid=\(getpid())")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        app.run()
        exit(0)
    }

    private static func spawnCover(frame: CGRect) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--cover-window",
                                   "\(Int(frame.minX)),\(Int(frame.minY)),"
                                   + "\(Int(frame.width)),\(Int(frame.height))"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                           configuration: configuration) { _, error in
            if let error { emit("cover spawn error: \(error.localizedDescription)") }
        }
    }

    private static func activateTextEdit() -> NSRunningApplication? {
        if let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.TextEdit").first {
            app.activate(options: [.activateAllWindows])
            return app
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            return nil
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if let found = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.TextEdit").first {
                found.activate(options: [.activateAllWindows])
                return found
            }
            usleep(100_000)
        }
        return nil
    }

    private static func findPanel(pid: pid_t) -> AXUIElement? {
        for window in AXSupport.windows(of: pid) {
            let identifier = AXSupport.string(window, kAXIdentifierAttribute as String) ?? ""
            if identifier.contains("open-panel") || identifier.contains("save-panel") {
                return window
            }
        }
        return nil
    }
}
