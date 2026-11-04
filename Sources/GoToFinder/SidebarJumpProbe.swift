import AppKit
import GoToFinderKit

/// `--probe-sidebar-jump <path>`：对“侧边栏里确实存在的目录”跑一遍真实跳转，
/// 打印每一行的 label / AXSelected 可写 / AXURL 解析结果，以及零表单决策与 panelDir 复核。
@MainActor
enum SidebarJumpProbe {
    /// 探针也可能通过 `open -a` 启动（为了拿到 App 自己的 TCC 授权），
    /// 这时 stdout 看不到，所以同步写一份到 /tmp 供外层读取。
    private static let logURL = URL(fileURLWithPath: "/tmp/gotofinder-probe.log")

    private static func beginLog(_ title: String) {
        try? (title + "\n").write(to: logURL, atomically: true, encoding: .utf8)
    }

    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }

    /// 连续跳转 N 次：每次都先离开目标目录，再跳回 `path`，只统计目标目录这一跳的
    /// zeroForm / formFallback 与就绪等待耗时。用于回答“为什么有时零表单、有时弹地址栏”。
    static func runRepeat(path: String, iterations: Int) async -> Int32 {
        beginLog("probe sidebar jump loop path=\(path) iterations=\(iterations)")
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
        guard let window = findPanel(pid: app.processIdentifier) else {
            emit("RESULT: BLOCKED 没有等到 Open 面板")
            return 2
        }
        let panel = PanelInfo(pid: app.processIdentifier, bundleID: "com.apple.TextEdit",
                              appName: "TextEdit", kind: .open,
                              frame: AXSupport.frame(of: window) ?? .zero,
                              identifier: AXSupport.string(window, kAXIdentifierAttribute as String),
                              title: AXSupport.string(window, kAXTitleAttribute as String) ?? "")
        let alternate = path + "/Desktop"
        var buffer: [String] = []
        let jumper = DialogJumper(trace: { line in
            buffer.append(line)
            print("    \(line)")
            fflush(stdout)
        })

        var zeroForm = 0, formFallback = 0, learned = 0
        var waits: [Int] = []
        var reasons: [String: Int] = [:]
        for index in 1...iterations {
            if PathCanonical.isSame(readDirectory(from: window), path) {
                _ = await jumper.jump(to: alternate, panel: panel)
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            buffer.removeAll()
            let result = await jumper.jump(to: path, panel: panel)
            let after = readDirectory(from: window)
            let reached = PathCanonical.isSame(after, path)
            let usedForm = buffer.contains { $0.contains("fallback to ⌘⇧G") }
            let learnedHit = buffer.contains { $0.contains("zeroForm/learned") }
            if let waitLine = buffer.first(where: { $0.contains("sidebar ready wait=") }),
               let waitRange = waitLine.range(of: "wait="),
               let msRange = waitLine[waitRange.upperBound...].range(of: "ms"),
               let ms = Int(waitLine[waitRange.upperBound..<msRange.lowerBound]) {
                waits.append(ms)
            }
            let ok: Bool
            if case .success = result { ok = reached } else { ok = false }
            if ok && !usedForm {
                zeroForm += 1
                if learnedHit { learned += 1 }
            } else {
                formFallback += 1
                let reason = buffer.first { $0.contains("formFallback/") }
                    .flatMap { line -> String? in
                        guard let range = line.range(of: "formFallback/") else { return nil }
                        return String(line[range.lowerBound...].split(separator: " ").first ?? "")
                    } ?? (usedForm ? "formFallback/selectNoEffect" : "formFallback/unknown")
                reasons[reason, default: 0] += 1
            }
            emit("run[\(index)] reached=\(reached) usedForm=\(usedForm) learned=\(learnedHit) "
                + "panelDir=\"\(after)\"")
        }

        let avgWait = waits.isEmpty ? 0 : waits.reduce(0, +) / waits.count
        emit("SUMMARY zeroForm=\(zeroForm)/\(iterations) formFallback=\(formFallback)/\(iterations) "
            + "learned=\(learned) avgWaitMs=\(avgWait) waits=\(waits)")
        emit("REASONS \(reasons)")
        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = CGEventPoster().pressEsc()
        emit("RESULT: DONE")
        return 0
    }

    /// 文件点击的真机结论：跳到父目录 → 写文件名 → 读回 → 是否选中。
    static func runFilenameWrite() async -> Int32 {
        beginLog("probe filename write")
        guard Permissions.accessibilityTrusted else {
            emit("RESULT: BLOCKED ax=false")
            return 3
        }
        guard let app = activateTextEdit() else {
            emit("RESULT: BLOCKED 无法启动 TextEdit")
            return 2
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
        // 空白未修改的文档 Save 是禁用的，先通过 AX 写脏文档，否则 ⌘S 什么也不会发生。
        if let window = documentWindow(pid: app.processIdentifier) {
            _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            _ = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
            if let area = firstTextArea(in: window, depth: 0, budget: 60) {
                _ = AXUIElementSetAttributeValue(area, kAXValueAttribute as CFString,
                                                 "gtf filename probe" as CFString)
                emit("dirty document via AX textArea")
            } else {
                emit("no AXTextArea found, document may already be dirty")
            }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard postCommandS() else {
            emit("RESULT: BLOCKED ⌘S 发送失败")
            return 2
        }
        // 合成键在部分 App/输入法状态下会被吞；再试一次菜单栏的 Save 项。
        try? await Task.sleep(nanoseconds: 700_000_000)
        if findPanel(pid: app.processIdentifier) == nil {
            emit("menu save pressed=\(pressSaveMenuItem(pid: app.processIdentifier))")
        }
        var found: AXUIElement?
        for attempt in 0..<6 {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if let window = findSavePanel(pid: app.processIdentifier) { found = window; break }
            emit("waiting save panel attempt=\(attempt + 1)")
            _ = postCommandS()
        }
        guard let window = found else {
            emit("RESULT: BLOCKED 没有等到 Save 面板")
            emit("active=\(app.isActive) windows=\(AXSupport.windows(of: app.processIdentifier).count)")
            for candidate in AXSupport.windows(of: app.processIdentifier) {
                emit("window role=\(AXSupport.string(candidate, kAXRoleAttribute as String) ?? "-") "
                    + "subrole=\(AXSupport.string(candidate, kAXSubroleAttribute as String) ?? "-") "
                    + "id=\(AXSupport.string(candidate, kAXIdentifierAttribute as String) ?? "-") "
                    + "title=\(AXSupport.string(candidate, kAXTitleAttribute as String) ?? "-")")
            }
            return 2
        }
        let panel = PanelInfo(pid: app.processIdentifier, bundleID: "com.apple.TextEdit",
                              appName: "TextEdit", kind: .save,
                              frame: AXSupport.frame(of: window) ?? .zero,
                              identifier: AXSupport.string(window, kAXIdentifierAttribute as String),
                              title: AXSupport.string(window, kAXTitleAttribute as String) ?? "")
        emit("save panel dir=\"\(readDirectory(from: window))\"")
        let filename = "gtf-filename-probe.txt"
        let outcome = PanelFilenameWriter.write(filename, panel: panel)
        emit("filename write: wanted=\"\(filename)\" written=\(outcome.written) "
            + "readback=\"\(outcome.readback ?? "<nil>")\" selected=\(outcome.selected)")
        emit("RESULT: \(outcome.selected ? "PASS 文件名写入并读回一致" : "DEGRADED 降级为跳到父目录")")
        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = CGEventPoster().pressEsc()
        return outcome.selected ? 0 : 4
    }

    private static func postCommandS() -> Bool {
        CGEventPoster().pressCommandS()
    }

    /// 通过菜单栏触发“存储 / Save”，绕开可能被输入法吞掉的合成快捷键。
    private static func pressSaveMenuItem(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        let titles = ["Save", "Save…", "Save As…", "存储", "存储…", "存储为…", "保存", "另存为…"]
        guard let menuBar = AXSupport.children(app).first(where: {
            AXSupport.string($0, kAXRoleAttribute as String) == "AXMenuBar"
        }) else { return false }
        for barItem in AXSupport.children(menuBar) {
            for menu in AXSupport.children(barItem) {
                for item in AXSupport.children(menu) {
                    let title = AXSupport.string(item, kAXTitleAttribute as String) ?? ""
                    if titles.contains(title) {
                        return AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue == 0
                    }
                }
            }
        }
        return false
    }

    static func run(path: String) async -> Int32 {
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
        guard let window = findPanel(pid: app.processIdentifier) else {
            emit("RESULT: BLOCKED 没有等到 Open 面板")
            return 2
        }
        let panel = PanelInfo(pid: app.processIdentifier, bundleID: "com.apple.TextEdit",
                              appName: "TextEdit", kind: .open,
                              frame: AXSupport.frame(of: window) ?? .zero,
                              identifier: AXSupport.string(window, kAXIdentifierAttribute as String),
                              title: AXSupport.string(window, kAXTitleAttribute as String) ?? "")
        emit("panel dir=\"\(readDirectory(from: window))\" frame=\(panel.frame)")
        emitCandidates(from: window, label: "initial")
        emit("target=\"\(path)\" canonical=\"\(PathCanonical.canonical(path))\"")
        emit("names=\(SidebarSelector.displayNames(for: path))")

        var budget = 400
        var rows: [AXUIElement] = []
        walk(window, depth: 0, budget: &budget) { element in
            if AXSupport.string(element, kAXRoleAttribute as String) == "AXRow" {
                rows.append(element)
            }
        }
        for (index, row) in rows.enumerated() {
            let label = firstStaticTextValue(in: row) ?? "-"
            let settable = AXSupport.isSettable("AXSelected", row)
            var nodes: [(String, AXUIElement)] = [("row", row)]
            for child in AXSupport.children(row) {
                nodes.append(("row>\(AXSupport.string(child, kAXRoleAttribute as String) ?? "-")", child))
                for grand in AXSupport.children(child).prefix(4) {
                    nodes.append(("row>child>\(AXSupport.string(grand, kAXRoleAttribute as String) ?? "-")",
                                  grand))
                }
            }
            let urls = nodes.compactMap { name, node -> String? in
                guard let url = AXSupport.urlString(node, kAXURLAttribute as String) else { return nil }
                return "\(name)=\(url)"
            }
            emit("row[\(index)] label=\"\(label)\" selectedSettable=\(settable) "
                + "AXURL{\(urls.joined(separator: " | "))}")
        }

        let names = SidebarSelector.displayNames(for: path)
        let selection = SidebarSelector.selectRow(matching: names, panel: panel, target: path)
        emit("decision: selected=\(selection.selected) label=\"\(selection.label ?? "-")\" "
            + "reason=\(selection.reason)")
        try? await Task.sleep(nanoseconds: 450_000_000)
        let afterSelect = readDirectory(from: window)
        emit("after select: panelDir=\"\(afterSelect)\" matchesTarget="
            + "\(PathCanonical.isSame(afterSelect, path))")
        emitCandidates(from: window, label: "after-select")

        emit("--- full DialogJumper.jump (decision chain) ---")
        let jumper = DialogJumper(trace: { line in
            print("    \(line)")
            fflush(stdout)
        })
        let result = await jumper.jump(to: path, panel: panel)
        let afterJump = readDirectory(from: window)
        emit("jump result=\(result) panelDir=\"\(afterJump)\" matchesTarget="
            + "\(PathCanonical.isSame(afterJump, path))")

        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = CGEventPoster().pressEsc()
        emit("RESULT: DONE")
        return 0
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

    /// Save 是挂在文档窗口上的 sheet，AXWindows 里看不到；需要从窗口子树里找 AXSheet。
    private static func findSavePanel(pid: pid_t) -> AXUIElement? {
        if let panel = findPanel(pid: pid) { return panel }
        for window in AXSupport.windows(of: pid) {
            if let sheet = firstSheet(in: window, depth: 0, budget: 60) { return sheet }
        }
        return nil
    }

    /// TextEdit 的普通文档窗口（排除面板/自定义窗口）。
    private static func documentWindow(pid: pid_t) -> AXUIElement? {
        AXSupport.windows(of: pid).first {
            AXSupport.string($0, kAXSubroleAttribute as String) == "AXStandardWindow"
        }
    }

    private static func firstTextArea(in element: AXUIElement, depth: Int,
                                      budget: Int) -> AXUIElement? {
        guard depth <= 6, budget > 0 else { return nil }
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXTextArea" {
            return element
        }
        var remaining = budget - 1
        for child in AXSupport.children(element) {
            if remaining <= 0 { break }
            if let found = firstTextArea(in: child, depth: depth + 1, budget: remaining) {
                return found
            }
            remaining -= 1
        }
        return nil
    }

    private static func firstSheet(in element: AXUIElement, depth: Int, budget: Int) -> AXUIElement? {
        guard depth <= 6, budget > 0 else { return nil }
        let role = AXSupport.string(element, kAXRoleAttribute as String)
        let identifier = AXSupport.string(element, kAXIdentifierAttribute as String) ?? ""
        if role == "AXSheet" || identifier.contains("save-panel") { return element }
        var remaining = budget - 1
        for child in AXSupport.children(element) {
            if remaining <= 0 { break }
            if let found = firstSheet(in: child, depth: depth + 1, budget: remaining) { return found }
            remaining -= 1
        }
        return nil
    }

    private static func readDirectory(from window: AXUIElement) -> String {
        AXPathResolver.resolve(AXPathReader.candidates(in: window))?.path ?? "<unreadable>"
    }

    /// 打印候选来源与解析结果，用来解释“两次读数为什么不同”。
    private static func emitCandidates(from window: AXUIElement, label: String) {
        let candidates = AXPathReader.candidates(in: window)
        emit("candidates[\(label)] count=\(candidates.count)")
        for (index, candidate) in candidates.prefix(12).enumerated() {
            let resolved = AXPathResolver.resolve([candidate])?.path ?? "-"
            emit("  [\(index)] kind=\(candidate.kind.rawValue) source=\(candidate.source) "
                + "raw=\"\(candidate.raw)\" resolved=\"\(resolved)\"")
        }
    }

    private static func walk(_ element: AXUIElement, depth: Int, budget: inout Int,
                             visit: (AXUIElement) -> Void) {
        guard depth <= 8, budget > 0 else { return }
        budget -= 1
        visit(element)
        for child in AXSupport.children(element) {
            walk(child, depth: depth + 1, budget: &budget, visit: visit)
        }
    }

    private static func firstStaticTextValue(in element: AXUIElement, depth: Int = 0) -> String? {
        guard depth <= 4 else { return nil }
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXStaticText" {
            let value = AXSupport.string(element, kAXValueAttribute as String)
                ?? AXSupport.string(element, kAXTitleAttribute as String)
            if let value, !value.isEmpty { return value }
        }
        for child in AXSupport.children(element) {
            if let found = firstStaticTextValue(in: child, depth: depth + 1) { return found }
        }
        return nil
    }
}
