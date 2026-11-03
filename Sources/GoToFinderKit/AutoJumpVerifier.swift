import Foundation
import AppKit
import ApplicationServices

/// `--verify-auto-jump`：一条命令复现“Finder A→B → 打开 TextEdit ⌘O → 自动跳到 B”，
/// 并把 APPEAR / 目标选择 / AXSetValue 码 / 回读 / Return / 跳转后目录复核全部落盘。
///
/// 反向场景使用 `--expect-no-jump`：Finder 停在 B，受控面板也打开在 B，
/// 策略应判定“已经在目标目录”，不跳。
public enum AutoJumpVerifier {
    public static let usage = """
    用法（用 open 启动，TCC 才会归因到 App 本身，ax=true）:
      open -n dist/GoToFinder.app --args --verify-auto-jump /绝对/目录B \\
        [--finder-a /绝对/目录A] [--app com.apple.TextEdit] [--panel-kind-save]

    `--panel-kind-save` 走 File → Save As，验证 NSSavePanel（与 Open 面板独立）。

    反向场景:
      open -n dist/GoToFinder.app --args --verify-auto-jump /绝对/目录B \\
        --expect-no-jump [--panel-dir /绝对/目录]

    全部证据落盘 ~/Library/Logs/GoToFinder/auto-jump-*.txt
    退出码：0 通过；2 面板未出现；3 缺权限；4 跳转失败；
            5 反向场景意外跳转；6 正向场景没有跳转。
    """

    @MainActor
    public static func run(finderB: String, finderA: String?, appBundle: String,
                           expectNoJump: Bool, panelDir: String?, savePanel: Bool = false) async -> Int32 {
        emit("[0] permissions: ax=\(Permissions.accessibilityTrusted) "
            + "postEvent=\(Permissions.postEventTrusted)")
        guard Permissions.accessibilityTrusted else {
            emit("✗ 缺少辅助功能权限，无法读取 Finder / 面板。")
            Permissions.requestAccessibilityPrompt()
            return 3
        }
        guard Permissions.postEventTrusted else {
            emit("✗ postEvent=false，无法发送 ⌘O / ⌘⇧G / Return。")
            _ = Permissions.requestPostEventPrompt()
            return 3
        }
        guard let store = try? SQLiteStore() else {
            emit("✗ 无法打开数据库")
            return 4
        }

        let tracker = FinderDirectoryTracker()
        tracker.onUpdate = { update in
            try? store.setFinderDirectory(path: update.path, source: update.source,
                                          at: update.capturedAt)
            emit("[finder] captured path=\(update.path) source=\(update.source)")
        }
        tracker.start()

        if let finderA {
            navigateFinder(to: finderA)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
        }
        navigateFinder(to: finderB)
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard await waitForFinder(path: finderB, tracker: tracker, store: store) else {
            emit("✗ Finder 目录未在 5s 内被识别为 \(finderB)")
            emit("  提示：先运行 --probe-finder 查看候选来源；Finder 目录必须真实存在。")
            tracker.stop()
            return 2
        }
        let captured = tracker.currentPath ?? "<unknown>"
        let state = try? store.finderDirectory()
        emit("[1] Finder ready path=\(captured) source=\(state?.source ?? "<unknown>") "
            + "updatedAt=\(state.map { "\($0.updatedAt)" } ?? "-")")

        if expectNoJump {
            return await runNoJumpCase(store: store, finderPath: finderB,
                                       panelDir: panelDir ?? finderB, tracker: tracker)
        }
        return await runJumpCase(store: store, finderPath: finderB,
                                 appBundle: appBundle, tracker: tracker, savePanel: savePanel)
    }

    // MARK: - 正向：TextEdit ⌘O → 自动跳转

    @MainActor
    private static func runJumpCase(store: SQLiteStore, finderPath: String,
                                    appBundle: String, tracker: FinderDirectoryTracker,
                                    savePanel: Bool) async -> Int32 {
        guard let target = await activateOrLaunch(bundleID: appBundle) else {
            emit("✗ 无法启动/激活 \(appBundle)")
            tracker.stop()
            return 2
        }
        let targetPID = target.processIdentifier

        // 清掉上次遗留的 Go to Folder sheet / 旧面板，避免把旧 PathTextField 当成新表单。
        postKey(keyCode: 53, flags: [])
        try? await Task.sleep(nanoseconds: 200_000_000)
        postKey(keyCode: 53, flags: [])
        try? await Task.sleep(nanoseconds: 500_000_000)

        var appeared: PanelInfo?
        let monitor = PanelMonitor()
        monitor.onAppear = { panel in
            if panel.pid == targetPID, appeared == nil { appeared = panel }
        }
        monitor.start()
        try? await Task.sleep(nanoseconds: 200_000_000)

        if savePanel {
            emit("[2] clicking File → Save As in \(appBundle) pid=\(targetPID)")
            _ = clickSaveAsMenuItem(pid: targetPID)
        } else {
            emit("[2] posting ⌘O to \(appBundle) pid=\(targetPID)")
            postKey(keyCode: 31, flags: .maskCommand)
        }

        var panel: PanelInfo?
        for _ in 0..<60 {
            if let appeared { panel = appeared; break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let panel else {
            emit("✗ 6s 内没有识别到 \(appBundle) 的 \(savePanel ? "Save" : "Open") 面板")
            monitor.stop()
            tracker.stop()
            return 2
        }
        emit("[3] APPEAR pid=\(panel.pid) app=\(panel.bundleID) kind=\(panel.kind.rawValue) "
            + "frame=\(panel.frame)")

        let panelDirectory = PanelPathReader.currentDirectory(for: panel)
        let finderState = try? store.finderDirectory()
        let appMemory = try? store.appMemory(for: panel.bundleID)
        let decision = AutoJumpPolicy.decide(AutoJumpInput(
            finderPath: finderState?.path,
            finderCapturedAt: finderState?.updatedAt,
            appMemoryPath: appMemory?.path,
            panelCurrentPath: panelDirectory?.path,
            now: Date(),
            freshness: TimeInterval(AppSettings().autoJumpFreshnessMinutes * 60),
            priority: AppSettings().autoJumpPriority
        ))
        emit("[4] decision \(decision.summary) panelDir=\(panelDirectory?.path ?? "<unreadable>") "
            + "priority=\(AppSettings().autoJumpPriority.rawValue)")

        guard case .jump(let jumpPath, let source, let reason) = decision else {
            emit("✗ 预期自动跳转，但策略选择 none")
            cleanup(monitor: monitor, tracker: tracker, pid: targetPID)
            return 6
        }
        guard PathKey.normalize(jumpPath) == PathKey.normalize(finderPath) else {
            emit("✗ 目标不是最近的 Finder 目录：target=\(jumpPath) finder=\(finderPath)")
            cleanup(monitor: monitor, tracker: tracker, pid: targetPID)
            return 4
        }

        let buffer = LineBuffer()
        let trace: @Sendable (String) -> Void = { line in
            buffer.append(line)
            emit("    \(line)")
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        let result = await DialogJumper(trace: trace).jump(to: jumpPath, panel: panel)
        let lines = buffer.lines

        switch result {
        case .success:
            _ = try? store.record(JumpRecord(path: jumpPath, bundleID: panel.bundleID,
                                             appName: panel.appName, source: .dialogOpen))
            let after = PanelPathReader.currentDirectory(for: panel)
            let saveWhere = PanelPathReader.directoryLabel(for: panel)
            // 成功路径本身已要求表单写入的值回读等于目标；Save 面板再用位置显示名作为第二证据，
            // 不允许出现“只看 saveWhere 标签”就判通过。
            let verification = JumpVerification.evaluate(
                target: jumpPath, panel: panel, panelDirAfter: after?.path,
                saveWhere: saveWhere, formReadbackVerified: true)
            let match = verification.passed
            // 行首带 `t=+Nms` 时间戳，不能用 hasPrefix 过滤，否则证据永远是 “<no write attempt>”。
            let writes = lines.filter {
                $0.contains("AXSetValue ->") || $0.contains("compareAXWrite")
                    || $0.contains("reported success")
            }
            let fallbacks = lines.filter {
                $0.contains("Unicode fallback typed") || $0.contains("compareTypedValue")
            }
            emit("[5] target=\(jumpPath) source=\(source.rawValue) reason=\(reason)")
            emit("[6] AXSetValue: \(writes.isEmpty ? "<no write attempt>" : writes.joined(separator: " | "))")
            if !fallbacks.isEmpty {
                emit("[7] Unicode fallback: \(fallbacks.joined(separator: " | "))")
            }
            emit("[8] compare target=\"\(jumpPath)\" panelDirAfter=\"\(after?.path ?? "<unreadable>")\" "
                + "saveWhere=\"\(saveWhere ?? "-")\" equal=\(match) evidence=\(verification.evidence)")
            guard match else {
                emit("[10] RESULT: FAIL 面板目录复核不通过（evidence=\(verification.evidence)）")
                cleanup(monitor: monitor, tracker: tracker, pid: targetPID)
                return 4
            }
            emit("[9] memory: visits+app_memory appended app=\(panel.bundleID) path=\(jumpPath)")
            emit("[10] RESULT: PASS 自动跳转链路完成")
        case .failure(let error):
            emit("[6] AXSetValue evidence: "
                + lines.filter { $0.contains("AXSetValue") }.joined(separator: " | "))
            emit("[10] RESULT: FAIL \(error.diagnostics)")
        }

        let s2 = AXTreeDumper.dump(pid: panel.pid, appName: panel.appName, quiet: true)
        emit("[11] panel AX tree: \(s2?.path ?? "<none>")")
        cleanup(monitor: monitor, tracker: tracker, pid: targetPID)
        emit("[12] transcript: \(flushTranscript()?.path ?? "<未写入>")")
        if case .failure = result { return 4 }
        return 0
    }

    // MARK: - 反向：面板与 Finder 同目录 → 不跳

    @MainActor
    private static func runNoJumpCase(store: SQLiteStore, finderPath: String,
                                      panelDir: String, tracker: FinderDirectoryTracker) async -> Int32 {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: panelDir)
        panel.message = "GoToFinder --verify-auto-jump --expect-no-jump"
        panel.prompt = "Open"
        NSApp.activate()
        panel.begin { _ in }
        panel.makeKeyAndOrderFront(nil)

        var windowElement: AXUIElement?
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard panel.isVisible else { continue }
            if let win = AXSupport.windows(of: getpid()).first(where: { win in
                let id = AXSupport.string(win, kAXIdentifierAttribute as String) ?? ""
                return id.contains("open-panel") || id.contains("save-panel")
            }) {
                windowElement = win
                break
            }
        }
        guard let windowElement else {
            emit("✗ 受控面板 4s 内未出现")
            panel.cancel(nil)
            tracker.stop()
            return 2
        }
        let identifier = AXSupport.string(windowElement, kAXIdentifierAttribute as String) ?? "open-panel"
        let title = AXSupport.string(windowElement, kAXTitleAttribute as String) ?? panel.title ?? ""
        let axFrame = AXSupport.frame(of: windowElement) ?? .zero
        let info = PanelInfo(pid: getpid(),
                             bundleID: Bundle.main.bundleIdentifier ?? "com.gotofinder.app",
                             appName: "GoToFinder", kind: .open, frame: axFrame,
                             identifier: identifier, title: title)
        let panelCurrent = PanelPathReader.currentDirectory(for: info)
        let finderState = try? store.finderDirectory()
        let decision = AutoJumpPolicy.decide(AutoJumpInput(
            finderPath: finderState?.path,
            finderCapturedAt: finderState?.updatedAt,
            appMemoryPath: try? store.appMemory(for: info.bundleID)?.path,
            panelCurrentPath: panelCurrent?.path,
            now: Date(),
            freshness: TimeInterval(AppSettings().autoJumpFreshnessMinutes * 60),
            priority: AppSettings().autoJumpPriority
        ))
        emit("[2] panelDir=\(panelCurrent?.path ?? "<unreadable>") finder=\(finderPath)")
        emit("[3] decision \(decision.summary)")

        let code: Int32
        switch decision {
        case .none(let reason):
            emit("[4] RESULT: PASS 反向场景不跳（\(reason)）")
            code = 0
        case .jump(let path, _, _):
            emit("[4] RESULT: FAIL 反向场景意外跳转 -> \(path)")
            code = 5
        }
        panel.cancel(nil)
        tracker.stop()
        emit("[5] transcript: \(flushTranscript()?.path ?? "<未写入>")")
        return code
    }

    // MARK: - Finder / App / 按键

    private static func navigateFinder(to path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.open(url)
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
            .first?.activate(options: [.activateAllWindows])
    }

    @MainActor
    private static func waitForFinder(path: String, tracker: FinderDirectoryTracker,
                                      store: SQLiteStore) async -> Bool {
        for _ in 0..<50 {
            if let current = tracker.currentPath,
               PathKey.normalize(current) == PathKey.normalize(path) {
                return true
            }
            if let row = try? store.finderDirectory(),
               PathKey.normalize(row.path) == PathKey.normalize(path) {
                return true
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    @MainActor
    private static func activateOrLaunch(bundleID: String) async -> NSRunningApplication? {
        var app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        if app == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
                if app != nil { break }
            }
        }
        app?.activate(options: [.activateAllWindows])
        for _ in 0..<20 {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return app
    }

    /// 点 File → Save As/另存为/导出，得到真正的 NSSavePanel（很多 App 的 ⌘⇧S 是 Duplicate）。
    private static func clickSaveAsMenuItem(pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        let app = AXUIElementCreateApplication(pid)
        guard let menuBarValue = AXSupport.copyValue(app, kAXMenuBarAttribute as String),
              CFGetTypeID(menuBarValue) == AXUIElementGetTypeID() else { return false }
        let menuBar = menuBarValue as! AXUIElement
        let fileTitles = ["file", "文件"]
        let saveTitles = ["save as", "另存为", "存储为", "导出", "export"]
        let fileItem = AXSupport.children(menuBar).first { item in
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

    private static func postKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }

    @MainActor
    private static func cleanup(monitor: PanelMonitor, tracker: FinderDirectoryTracker, pid: pid_t) {
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
        Thread.sleep(forTimeInterval: 0.3)
        postKey(keyCode: 53, flags: [])
        Thread.sleep(forTimeInterval: 0.3)
        postKey(keyCode: 53, flags: [])
        Thread.sleep(forTimeInterval: 0.2)
        monitor.stop()
        tracker.stop()
    }

    // MARK: - 输出与落盘

    private final class LineBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []
        func append(_ line: String) { lock.lock(); storage.append(line); lock.unlock() }
        var lines: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    }

    private final class Transcript: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
        func snapshot() -> [String] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    private static let transcript = Transcript()

    private static func emit(_ line: String) {
        print(line)
        transcript.add(line)
    }

    @discardableResult
    private static func flushTranscript() -> URL? {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("auto-jump-\(formatter.string(from: Date())).txt")
        let text = transcript.snapshot().joined(separator: "\n") + "\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
