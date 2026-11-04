import AppKit
import GoToFinderKit

/// `--probe-sidebar-jump <path>`：对“侧边栏里确实存在的目录”跑一遍真实跳转，
/// 打印每一行的 label / AXSelected 可写 / AXURL 解析结果，以及零表单决策与 panelDir 复核。
@MainActor
enum SidebarJumpProbe {
    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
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
