import AppKit
import GoToFinderKit

/// `--probe-overlay-zorder bottom|top|side|all`
///
/// 用真实的 TextEdit Open 面板取证：
/// 1. 面板窗口号/level、浮层窗口号/level；
/// 2. 跨进程 `order(.above, relativeTo: panelNumber)` 是否真的把浮层排到面板上方；
/// 3. 另一个 App 的窗口盖住面板时，浮层是“被盖住”还是“被隐藏”；
/// 4. 切回面板后，浮层是否无需重新触发就回到面板上方。
///
/// 输出同时写到 `~/Library/Logs/GoToFinder/zorder-<mode>.log`，
/// 方便用 `open -a GoToFinder.app --args ...` 启动（该方式没有 stdout）。
@MainActor
enum OverlayZOrderProbe {
    private static var logHandle: FileHandle?
    private static var logPath = ""

    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
        logHandle?.write(Data((line + "\n").utf8))
    }

    static func run(mode: OverlayPlacementMode) async -> Int32 {
        openLog(mode: mode)
        emit("RESULT: BEGIN mode=\(mode.rawValue) ax=\(Permissions.accessibilityTrusted) "
            + "postEvent=\(Permissions.postEventTrusted) pid=\(getpid()) log=\(logPath)")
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
        try? await Task.sleep(nanoseconds: 1_300_000_000)
        guard let panelElement = findPanel(pid: app.processIdentifier),
              let panelFrame = AXSupport.frame(of: panelElement) else {
            emit("RESULT: BLOCKED 没有等到 Open 面板")
            return 2
        }
        let panelPID = app.processIdentifier
        // AXWindowNumber 在 TextEdit 的 Open 面板上读不到，退回按 pid + frame 在窗口列表里找。
        let panelNumber = windowNumber(of: panelElement)
            ?? OverlayZOrderPolicy.locatePanel(panelFrame: panelFrame, panelPID: panelPID,
                                               windows: OverlayZOrderMonitor.windowSnapshots())?
                .windowNumber ?? 0
        guard panelNumber > 0 else {
            emit("RESULT: BLOCKED 找不到面板窗口编号")
            return 2
        }
        emit("panel pid=\(panelPID) windowNumber=\(panelNumber) axFrame=\(panelFrame)")

        let previousMode = AppSettings().overlayPlacementMode
        AppSettings().overlayPlacementMode = mode
        defer { AppSettings().overlayPlacementMode = previousMode }

        let controller = OverlayController()
        let info = PanelInfo(pid: panelPID, bundleID: app.bundleIdentifier ?? "com.apple.TextEdit",
                             appName: app.localizedName ?? "TextEdit", kind: .open,
                             frame: panelFrame, identifier: "open-panel", title: "Open")
        controller.show(panelInfo: info, items: [], reason: "probe-overlay-zorder")
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard let overlay = controller.overlayWindow else {
            emit("RESULT: BLOCKED 浮层窗口不存在")
            return 2
        }
        emit("placement requested=\(mode.rawValue) "
            + "resolved=\(controller.model.resolvedPlacement.rawValue) "
            + "overlayNumber=\(overlay.windowNumber) overlayLevel=\(overlay.level.rawValue) "
            + "overlayFrame=\(overlay.frame)")

        // 1) 先把浮层对齐到面板层级，并压到面板后面，才测得出跨进程 relativeTo 是否有效。
        let panelLevel = layer(ofWindowNumber: panelNumber)
        controller.setOverlayLevel(panelLevel)
        overlay.orderBack(nil)
        app.activate(options: [.activateAllWindows])
        try? await Task.sleep(nanoseconds: 600_000_000)
        dump("panelFront-before", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: nil)

        let beforeRelative = indices(overlay: overlay, panelNumber: panelNumber)
        overlay.order(.above, relativeTo: panelNumber)
        try? await Task.sleep(nanoseconds: 500_000_000)
        let afterRelative = indices(overlay: overlay, panelNumber: panelNumber)
        emit("relativeTo experiment call=order(.above, relativeTo: \(panelNumber)) "
            + "before=\(beforeRelative) after=\(afterRelative) "
            + "overlayAbovePanel=\(afterRelative.overlayAbovePanel)")
        dump("panelFront-after-relativeTo", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: nil)

        // 2) 正式实现：order(.above, relativeTo: 面板窗口号)（面板 App 在前台时）。
        controller.orderOverlayAbovePanel(relativeTo: panelNumber)
        try? await Task.sleep(nanoseconds: 400_000_000)
        dump("panelFront-after-restack", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: nil)

        // 3) 启动跟随器，之后全部交给正式实现。
        let monitor = OverlayZOrderMonitor()
        monitor.overlay = controller
        monitor.onHide = { reason in
            emit("monitor HID overlay reason=\(reason.text) // 不应在遮挡时出现")
        }
        monitor.start(panel: info)
        try? await Task.sleep(nanoseconds: 600_000_000)
        dump("monitor-panelFront", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: nil)

        // 4) 另一个 App（子进程）盖住面板并成为前台。
        let mainHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 900
        let coverAX = panelFrame.insetBy(dx: -80, dy: -80)
        let coverFrame = OverlayPlacement.cocoaFrame(fromAX: coverAX, mainScreenHeight: mainHeight)
        let coverLevel = layer(ofWindowNumber: panelNumber)
        let coverPID = spawnCover(frame: coverFrame, level: coverLevel, seconds: 8)
        if let coverPID {
            try? await Task.sleep(nanoseconds: 500_000_000)
            NSRunningApplication(processIdentifier: coverPID)?
                .activate(options: [.activateAllWindows])
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        dump("coveredByOtherApp", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: coverPID)
        let coveredIndices = indices(overlay: overlay, panelNumber: panelNumber,
                                     coverPID: coverPID)
        emit("covered check visible=\(overlay.isVisible) onscreen=\(coveredIndices.overlayIndex != nil) "
            + "overlayBehindCover=\(coveredIndices.overlayBehindCover) "
            + "coverAbovePanel=\(coveredIndices.coverAbovePanel) "
            + "// 期望 visible=true 且 overlayBehindCover=true（被盖住，不是隐藏）")

        // 5) 覆盖窗口退场 + 切回面板：浮层应自动回到面板上方。
        terminateCover(coverPID)
        try? await Task.sleep(nanoseconds: 500_000_000)
        app.activate(options: [.activateAllWindows])
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        dump("panelBackInFront", overlay: overlay, panelNumber: panelNumber,
             panelPID: panelPID, coverPID: nil)
        let restored = indices(overlay: overlay, panelNumber: panelNumber)
        emit("restored check visible=\(overlay.isVisible) onscreen=\(restored.overlayIndex != nil) "
            + "overlayAbovePanel=\(restored.overlayAbovePanel) "
            + "// 期望 visible=true 且 overlayAbovePanel=true")

        monitor.stop()
        controller.hide(reason: "probe done")
        try? await Task.sleep(nanoseconds: 300_000_000)
        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 300_000_000)
        _ = CGEventPoster().pressEsc()
        emit("RESULT: DONE mode=\(mode.rawValue)")
        return 0
    }

    /// 子进程：在指定区域铺一个与面板同层的窗口，并把自己激活成前台 App。
    static func coverWindow(frame: CGRect, level: Int, seconds: Double) -> Never {
        coverWindow(frame: frame, level: level, seconds: seconds, above: nil, activate: true)
    }

    /// `above` 非空时把窗口排到该窗口正上方（不激活自己），用来模拟“同一个 App 的文档窗”。
    static func coverWindow(frame: CGRect, level: Int, seconds: Double,
                            above: Int?, activate: Bool) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: level)
        window.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.9)
        window.isOpaque = false
        window.hasShadow = false
        if let above, above > 0 {
            // 只插进窗口栈，不抢 front，避免把“面板 App 在前台”的判定改成别的 App。
            window.order(.above, relativeTo: above)
        } else {
            window.orderFrontRegardless()
        }
        if activate {
            NSApp.activate(ignoringOtherApps: true)
        }
        print("cover window pid=\(getpid()) number=\(window.windowNumber) "
            + "frame=\(frame) level=\(level) above=\(above.map(String.init) ?? "-") "
            + "activate=\(activate) "
            + "frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exit(0) }
        app.run()
        exit(0)
    }

    // MARK: - 取证辅助

    private struct Indices {
        let overlayIndex: Int?
        let panelIndex: Int?
        let coverIndex: Int?

        var overlayAbovePanel: Bool {
            guard let overlayIndex, let panelIndex else { return false }
            return overlayIndex < panelIndex
        }

        var overlayBehindCover: Bool {
            guard let overlayIndex, let coverIndex else { return false }
            return coverIndex < overlayIndex
        }

        var coverAbovePanel: Bool {
            guard let coverIndex, let panelIndex else { return false }
            return coverIndex < panelIndex
        }

        var text: String {
            "overlayIndex=\(overlayIndex.map(String.init) ?? "-") "
                + "panelIndex=\(panelIndex.map(String.init) ?? "-") "
                + "coverIndex=\(coverIndex.map(String.init) ?? "-")"
        }
    }

    private static func indices(overlay: NSWindow, panelNumber: Int,
                                coverPID: pid_t? = nil) -> Indices {
        let windows = OverlayZOrderMonitor.windowSnapshots()
        return Indices(
            overlayIndex: windows.firstIndex { $0.windowNumber == overlay.windowNumber },
            panelIndex: windows.firstIndex { $0.windowNumber == panelNumber },
            coverIndex: coverPID.flatMap { pid in
                windows.firstIndex { $0.pid == pid }
            })
    }

    private static func dump(_ label: String, overlay: NSWindow, panelNumber: Int,
                             panelPID: pid_t, coverPID: pid_t?) {
        let windows = OverlayZOrderMonitor.windowSnapshots()
        let idx = indices(overlay: overlay, panelNumber: panelNumber, coverPID: coverPID)
        let panelLayer = windows.first { $0.windowNumber == panelNumber }?.layer ?? -1
        let frontmost = NSWorkspace.shared.frontmostApplication
        emit("dump[\(label)] frontmost=\(frontmost?.localizedName ?? "-")"
            + "(pid=\(frontmost?.processIdentifier ?? 0)) "
            + "overlayNumber=\(overlay.windowNumber) overlayLevel=\(overlay.level.rawValue) "
            + "visible=\(overlay.isVisible) onscreen=\(idx.overlayIndex != nil) "
            + "panelNumber=\(panelNumber) panelLevel=\(panelLayer) "
            + "coverPID=\(coverPID.map(String.init) ?? "-") \(idx.text) "
            + "overlayAbovePanel=\(idx.overlayAbovePanel) "
            + "overlayBehindCover=\(idx.overlayBehindCover)")
        for (index, window) in windows.prefix(12).enumerated() {
            emit("  window[\(index)] pid=\(window.pid) owner=\(window.ownerName) "
                + "number=\(window.windowNumber) layer=\(window.layer) "
                + "alpha=\(window.alpha) frame=\(window.frame)")
        }
    }

    private static func layer(ofWindowNumber number: Int) -> Int {
        OverlayZOrderMonitor.windowSnapshots().first { $0.windowNumber == number }?.layer ?? 0
    }

    private static func windowNumber(of element: AXUIElement) -> Int? {
        guard let value = AXSupport.copyValue(element, "AXWindowNumber") else { return nil }
        if let number = value as? NSNumber { return number.intValue }
        if let number = value as? Int { return number }
        return nil
    }

    private static func openLog(mode: OverlayPlacementMode) {
        let directory = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("zorder-\(mode.rawValue).log")
        logPath = url.path
        FileManager.default.createFile(atPath: logPath, contents: nil)
        logHandle = FileHandle(forWritingAtPath: logPath)
    }

    private static func terminateCover(_ pid: pid_t?) {
        guard let pid else { return }
        kill(pid, SIGTERM)
        emit("cover terminated pid=\(pid)")
    }

    private static func spawnCover(frame: CGRect, level: Int, seconds: Double) -> pid_t? {
        guard let executable = Bundle.main.executableURL else {
            emit("cover spawn error: no executableURL")
            return nil
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--zorder-cover-window",
                             "\(Int(frame.minX)),\(Int(frame.minY)),"
                             + "\(Int(frame.width)),\(Int(frame.height)),\(level),\(Int(seconds))"]
        do {
            try process.run()
            return process.processIdentifier
        } catch {
            emit("cover spawn error: \(error.localizedDescription)")
            return nil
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
