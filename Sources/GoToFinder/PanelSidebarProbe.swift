import AppKit
import GoToFinderKit

/// `--probe-panel-sidebar`：实测“Finder 侧边栏里的自定义目录是否也出现在 Open 面板侧边栏、
/// 以及面板侧边栏的行能否用 AXSelected 零表单切换目录”。
/// 只打印真实 AX 树与真实导航结果，不做推测。
@MainActor
enum PanelSidebarProbe {
    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
    }

    static func run() async -> Int32 {
        guard Permissions.accessibilityTrusted else {
            emit("RESULT: BLOCKED ax=false")
            return 3
        }
        dumpFinderSidebar()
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
        emit("panel dir=\(readDirectory(from: window))")

        var budget = 400
        var outlines: [AXUIElement] = []
        walk(window, depth: 0, budget: &budget) { element in
            let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
            if role == "AXOutline" || role == "AXList" { outlines.append(element) }
        }
        emit("containers AXOutline/AXList count=\(outlines.count)")

        var rows: [AXUIElement] = []
        for outline in outlines {
            emit("container role=\(AXSupport.string(outline, kAXRoleAttribute as String) ?? "-") "
                + "subrole=\(AXSupport.string(outline, kAXSubroleAttribute as String) ?? "-") "
                + "title=\(AXSupport.string(outline, kAXTitleAttribute as String) ?? "-") "
                + "desc=\(AXSupport.string(outline, kAXDescriptionAttribute as String) ?? "-") "
                + "rows=\(AXSupport.children(outline).count)")
            var rowBudget = 200
            walk(outline, depth: 0, budget: &rowBudget) { element in
                if AXSupport.string(element, kAXRoleAttribute as String) == "AXRow" {
                    rows.append(element)
                }
            }
        }
        emit("rows total=\(rows.count)")

        for (index, row) in rows.enumerated() {
            var settable = false
            if AXSupport.attributeNames(row).contains("AXSelected") {
                settable = AXSupport.isSettable("AXSelected", row)
            }
            emit("row[\(index)] role=\(AXSupport.string(row, kAXRoleAttribute as String) ?? "-") "
                + "subrole=\(AXSupport.string(row, kAXSubroleAttribute as String) ?? "-") "
                + "title=\(AXSupport.string(row, kAXTitleAttribute as String) ?? "-") "
                + "desc=\(AXSupport.string(row, kAXDescriptionAttribute as String) ?? "-") "
                + "selectedSettable=\(settable) label=\(firstStaticTextValue(in: row) ?? "-")")
            if let cell = firstChild(withRole: "AXCell", in: row) {
                emit("    cell role=\(AXSupport.string(cell, kAXRoleAttribute as String) ?? "-") "
                    + "title=\(AXSupport.string(cell, kAXTitleAttribute as String) ?? "-") "
                    + "desc=\(AXSupport.string(cell, kAXDescriptionAttribute as String) ?? "-")")
                for child in AXSupport.children(cell) {
                    emit("      child role=\(AXSupport.string(child, kAXRoleAttribute as String) ?? "-") "
                        + "subrole=\(AXSupport.string(child, kAXSubroleAttribute as String) ?? "-") "
                        + "title=\(AXSupport.string(child, kAXTitleAttribute as String) ?? "-") "
                        + "desc=\(AXSupport.string(child, kAXDescriptionAttribute as String) ?? "-")")
                }
            }
        }

        emit("--- select every row: AXSelected -> panel dir ---")
        for (index, row) in rows.enumerated() {
            let label = firstStaticTextValue(in: row) ?? "-"
            let role = AXSupport.string(row, kAXRoleAttribute as String) ?? "-"
            guard AXSupport.attributeNames(row).contains("AXSelected"),
                  AXSupport.isSettable("AXSelected", row) else {
                emit("select[\(index)] label=\(label) role=\(role) SKIP AXSelected not settable")
                continue
            }
            let before = readDirectory(from: window)
            let rc = AXUIElementSetAttributeValue(row, kAXSelectedAttribute as CFString,
                                                  kCFBooleanTrue).rawValue
            try? await Task.sleep(nanoseconds: 450_000_000)
            let after = readDirectory(from: window)
            emit("select[\(index)] label=\(label) role=\(role) rc=\(rc) "
                + "dir \(before) -> \(after) navigated=\(before != after)")
        }

        _ = CGEventPoster().pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = CGEventPoster().pressEsc()
        emit("RESULT: DONE")
        return 0
    }

    /// Finder 侧边栏的行（名称 + 是否能读出路径名），作为面板侧边栏的对照组。
    private static func dumpFinderSidebar() {
        guard let finder = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.finder").first else {
            emit("finder sidebar: Finder 未运行")
            return
        }
        var budget = 600
        var rows: [AXUIElement] = []
        for window in AXSupport.windows(of: finder.processIdentifier) {
            walk(window, depth: 0, budget: &budget) { element in
                if AXSupport.string(element, kAXRoleAttribute as String) == "AXRow" {
                    rows.append(element)
                }
            }
        }
        emit("finder sidebar rows=\(rows.count)")
        for (index, row) in rows.enumerated() {
            guard let label = firstStaticTextValue(in: row) else { continue }
            emit("finder[\(index)] label=\(label) "
                + "desc=\(AXSupport.string(row, kAXDescriptionAttribute as String) ?? "-")")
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
        _ = NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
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

    private static func walk(_ element: AXUIElement, depth: Int, budget: inout Int,
                             visit: (AXUIElement) -> Void) {
        guard depth <= 8, budget > 0 else { return }
        budget -= 1
        visit(element)
        for child in AXSupport.children(element) {
            walk(child, depth: depth + 1, budget: &budget, visit: visit)
        }
    }

    private static func firstChild(withRole role: String, in element: AXUIElement) -> AXUIElement? {
        for child in AXSupport.children(element)
            where AXSupport.string(child, kAXRoleAttribute as String) == role {
            return child
        }
        return nil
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
