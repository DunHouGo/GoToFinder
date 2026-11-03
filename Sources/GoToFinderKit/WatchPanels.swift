import Foundation
import AppKit
import ApplicationServices

/// `--watch-panels` 用的浮层驱动：让诊断入口走和正式版一样的浮层代码路径，
/// 这样 `--watch-panels` 打印的 OVERLAY 行就是生产行为的证据。
@MainActor
public protocol OverlayDriver: AnyObject {
    func showOverlay(for panel: PanelInfo) -> String
    func updateOverlay(for panel: PanelInfo) -> String
    func hideOverlay(pid: pid_t) -> String
}

/// `--watch-panels`：持续打印面板识别事件与浮层 show/hide，可选自动触发某个 App 的 ⌘O 来做自证。
/// 输出同时写到 `~/Library/Logs/GoToFinder/watch-panels-<timestamp>.txt`，方便 `open -n` 后读取。
public enum WatchPanels {
    public static let duration: TimeInterval = 20

    @MainActor
    public static func run(triggerBundleID: String?, saveAs: Bool = false,
                           hideAfterAppear: Bool = false,
                           overlay: OverlayDriver? = nil) -> Int32 {
        guard Permissions.accessibilityTrusted else {
            print("缺少辅助功能权限：ax=false。")
            return 3
        }

        var lines: [String] = []
        let lock = NSLock()
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("watch-panels-\(formatter.string(from: Date())).txt")

        func record(_ text: String) {
            print(text)
            lock.lock()
            lines.append("\(Self.timestamp()) \(text)")
            let snapshot = lines.joined(separator: "\n") + "\n"
            try? snapshot.write(to: url, atomically: true, encoding: .utf8)
            lock.unlock()
        }

        record("watch-panels start ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted) trigger=\(triggerBundleID ?? "none") saveAs=\(saveAs)")
        record("log=\(url.path)")

        let monitor = PanelMonitor()
        var hideTriggered = false
        monitor.onAppear = { panel in
            record("APPEAR pid=\(panel.pid) app=\(panel.bundleID) kind=\(panel.kind.rawValue) frame=\(panel.frame)")
            if let overlay {
                let summary = MainActor.assumeIsolated { overlay.showOverlay(for: panel) }
                record("OVERLAY show reason=watch-panels \(summary)")
            }
            if hideAfterAppear, !hideTriggered,
               let target = triggerBundleID, panel.bundleID == target {
                hideTriggered = true
                // 验证 ⌘H：面板所属 App 隐藏时浮层必须消失（不留残留窗口）。
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    NSRunningApplication.runningApplications(withBundleIdentifier: target).first?
                        .activate(options: [.activateAllWindows])
                    Thread.sleep(forTimeInterval: 0.3)
                    record("trigger: posting Cmd+H to \(target) pid=\(panel.pid)")
                    postKey(keyCode: 4, flags: .maskCommand, label: "Cmd+H")
                }
            }
        }
        monitor.onUpdate = { panel in
            record("UPDATE pid=\(panel.pid) frame=\(panel.frame)")
            if let overlay {
                let summary = MainActor.assumeIsolated { overlay.updateOverlay(for: panel) }
                record("OVERLAY move \(summary)")
            }
        }
        monitor.onClose = { pid in
            record("CLOSE pid=\(pid)")
            if let overlay {
                let summary = MainActor.assumeIsolated { overlay.hideOverlay(pid: pid) }
                record("OVERLAY hide reason=panel closed \(summary)")
            }
        }
        monitor.start()

        if let bundle = triggerBundleID {
            activateOrLaunch(bundleID: bundle)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
                    .activate(options: [.activateAllWindows])
                if saveAs {
                    // 很多 App 的 ⌘⇧S 是 Duplicate 而不是 Save As；直接点 File 菜单里的
                    // “Save As / 另存为 / 导出”，确保触发的是真正的 NSSavePanel。
                    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
                        .processIdentifier ?? 0
                    record("trigger: clicking File → Save As in \(bundle) pid=\(pid)")
                    let clicked = clickMenuItem(pid: pid)
                    record("trigger: menu click saveAs=\(clicked)")
                } else {
                    record("trigger: posting Cmd+O to \(bundle)")
                    postKey(keyCode: 31, flags: .maskCommand, label: "Cmd+O")
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.6) {
                if let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier {
                    let dumpURL = AXTreeDumper.dump(pid: pid, appName: bundle, quiet: true)
                    record("dump=\(dumpURL?.path ?? "nil")")
                    record("windows=\(windowSummary(pid: pid))")
                }
            }
        }

        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }

        if let bundle = triggerBundleID {
            // 收尾：把目标 App 拉回前台，用 Esc 关闭可能还开着的面板。
            NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
                .activate(options: [.activateAllWindows])
            Thread.sleep(forTimeInterval: 0.4)
            record("cleanup: posting Esc to \(bundle)")
            postKey(keyCode: 53, flags: [], label: "Esc")
            Thread.sleep(forTimeInterval: 0.4)
        }

        record("watch-panels end")
        return 0
    }

    /// `--close-panels --app <bundle>`：用 GoToFinder 自己的辅助功能/事件权限，
    /// 激活目标 App 后连发两次 Esc，关闭遗留的文件面板。诊断和收尾都用它。
    @MainActor
    public static func closePanels(bundleID: String) -> Int32 {
        guard Permissions.accessibilityTrusted else {
            print("缺少辅助功能权限：ax=false。")
            return 3
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            print("\(bundleID) 未运行。")
            return 4
        }
        app.activate(options: [.activateAllWindows])
        Thread.sleep(forTimeInterval: 0.5)
        for index in 1...2 {
            print("posting Esc #\(index) to \(bundleID)")
            postKey(keyCode: 53, flags: [], label: "Esc")
            Thread.sleep(forTimeInterval: 0.4)
        }
        print("done")
        return 0
    }

    private static func activateOrLaunch(bundleID: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate(options: [.activateAllWindows])
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }

    /// 通过 AX 菜单（GoToFinder 自己的辅助功能权限）点 File → Save As/另存为/导出。
    private static func clickMenuItem(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let menuBarValue = AXSupport.copyValue(app, kAXMenuBarAttribute as String),
              CFGetTypeID(menuBarValue) == AXUIElementGetTypeID() else { return false }
        let menuBar = menuBarValue as! AXUIElement
        let fileTitles = ["file", "文件"]
        let saveTitles = ["save as", "另存为", "存储为", "导出", "export"]
        let barItems = AXSupport.children(menuBar)
        let fileItem = barItems.first { item in
            let title = (AXSupport.string(item, kAXTitleAttribute as String) ?? "").lowercased()
            return fileTitles.contains { title.contains($0) }
        }
        guard let fileItem else { return false }
        AXUIElementPerformAction(fileItem, kAXPressAction as CFString)
        Thread.sleep(forTimeInterval: 0.25)
        let menuItems = AXSupport.children(fileItem).flatMap { AXSupport.children($0) }
        let target = menuItems.first { item in
            let title = (AXSupport.string(item, kAXTitleAttribute as String) ?? "").lowercased()
            return saveTitles.contains { title.contains($0) }
        }
        guard let target else {
            AXUIElementPerformAction(fileItem, kAXPressAction as CFString)
            return false
        }
        AXUIElementPerformAction(target, kAXPressAction as CFString)
        return true
    }

    private static func postKey(keyCode: CGKeyCode, flags: CGEventFlags, label: String) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(20_000)
        up?.post(tap: .cghidEventTap)
        print("posted \(label)")
    }

    private static func windowSummary(pid: pid_t) -> String {
        let windows = AXSupport.windows(of: pid)
        let summary = windows.map { window -> String in
            let role = AXSupport.string(window, kAXRoleAttribute as String) ?? "?"
            let subrole = AXSupport.string(window, kAXSubroleAttribute as String) ?? ""
            let identifier = AXSupport.string(window, kAXIdentifierAttribute as String) ?? ""
            let title = AXSupport.string(window, kAXTitleAttribute as String) ?? ""
            let frame = AXSupport.frame(of: window).map { "\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
            let children = AXSupport.children(window).map { child in
                let crole = AXSupport.string(child, kAXRoleAttribute as String) ?? "?"
                let cid = AXSupport.string(child, kAXIdentifierAttribute as String) ?? ""
                let ctitle = AXSupport.string(child, kAXTitleAttribute as String) ?? ""
                return "\(crole)/\(cid)/\(ctitle)"
            }
            return "role=\(role) subrole=\(subrole) id=\(identifier) title=\(title) frame=\(frame) children=[\(children.joined(separator: ","))]"
        }
        return summary.isEmpty ? "no windows" : summary.joined(separator: " | ")
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }
}
