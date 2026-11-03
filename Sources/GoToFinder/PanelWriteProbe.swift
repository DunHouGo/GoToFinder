import AppKit
import GoToFinderKit

/// `--probe-panel-writes <目标目录>`：实测“不弹 Go to Folder 表单、直接改面板当前目录”是否可行。
/// 逐条尝试公开 AX 属性写入并回读面板真实目录，只报实测结果，不做可行性猜测。
@MainActor
enum PanelWriteProbe {
    private static func emit(_ line: String) {
        print(line)
        fflush(stdout)
        Diagnostics.shared.log("probe panel writes: \(line)")
    }

    static func run(target: String) async -> Int32 {
        guard Permissions.accessibilityTrusted else {
            emit("RESULT: BLOCKED ax=false")
            return 3
        }
        guard let app = activateTextEdit() else {
            emit("RESULT: BLOCKED 无法启动 TextEdit")
            return 2
        }
        let poster = CGEventPoster()
        guard poster.pressCommandO() else {
            emit("RESULT: BLOCKED ⌘O 发送失败（postEvent=false）")
            return 2
        }
        try? await Task.sleep(nanoseconds: 900_000_000)

        guard let window = findPanel(pid: app.processIdentifier) else {
            emit("RESULT: BLOCKED 没有等到 Open 面板")
            return 2
        }
        let current = readDirectory(from: window)
        emit("panel window id=\(AXSupport.string(window, kAXIdentifierAttribute as String) ?? "-") "
            + "title=\(AXSupport.string(window, kAXTitleAttribute as String) ?? "-") "
            + "dir=\(current)")

        var candidates: [(element: AXUIElement, label: String)] = []
        var walkBudget = 160
        walk(window, depth: 0, budget: &walkBudget) { element in
            let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
            let identifier = AXSupport.string(element, kAXIdentifierAttribute as String) ?? ""
            let description = AXSupport.string(element, kAXDescriptionAttribute as String) ?? ""
            var settable: [String] = []
            for attribute in ["AXValue", "AXDocument", "AXURL", "AXFilename"] {
                guard AXSupport.attributeNames(element).contains(attribute) else { continue }
                if AXSupport.isSettable(attribute, element) { settable.append(attribute) }
            }
            guard !settable.isEmpty else { return }
            emit("candidate role=\(role) id=\(identifier) desc=\(description) "
                + "settable=\(settable.joined(separator: ","))")
            candidates.append((element, "\(role)/\(identifier.isEmpty ? description : identifier)"))
        }
        guard !candidates.isEmpty else {
            emit("RESULT: 面板内没有任何可写 AXValue/AXDocument/AXURL/AXFilename 元素")
            await closePanel()
            return 4
        }

        var changed = false
        for candidate in candidates {
            for attribute in ["AXValue", "AXDocument", "AXURL", "AXFilename"] {
                guard AXSupport.isSettable(attribute, candidate.element) else { continue }
                let before = readDirectory(from: window)
                let code = AXUIElementSetAttributeValue(
                    candidate.element, attribute as CFString, target as CFString).rawValue
                let readback = AXSupport.string(candidate.element, attribute)
                    ?? AXSupport.urlString(candidate.element, attribute) ?? "<none>"
                try? await Task.sleep(nanoseconds: 350_000_000)
                let after = readDirectory(from: window)
                let navigated = before != after
                changed = changed || navigated
                emit("attempt \(candidate.label) \(attribute) code=\(code) "
                    + "readback=\(readback) panelDir \(before) -> \(after) navigated=\(navigated)")
            }
        }

        // 顺带记录 Go to Folder 表单能接受哪些动作（判断是否需要 AXConfirm 而不是 Return）。
        _ = poster.pressCommandShiftG()
        try? await Task.sleep(nanoseconds: 700_000_000)
        var budget = 120
        if let sheet = firstSheet(in: window, budget: &budget) {
            emit("sheet role=AXSheet actions=\(AXSupport.actionNames(sheet).joined(separator: ","))")
        } else {
            emit("sheet: 没有观察到 AXSheet（表单可能不是以 AXSheet 暴露）")
        }
        _ = poster.pressReturn()          // 关表单（如果真的生效）
        try? await Task.sleep(nanoseconds: 400_000_000)
        await closePanel()
        emit("RESULT: \(changed ? "可以" : "不可以")在不显示表单的情况下用公开 AX 属性改面板目录"
            + "（依据上面的 attempt navigated=）")
        return changed ? 0 : 4
    }

    private static func activateTextEdit() -> NSRunningApplication? {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit")
        if let app = running.first {
            app.activate(options: [.activateAllWindows])
            return app
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            return nil
        }
        let app = NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if let found = NSRunningApplication.runningApplications(
                withBundleIdentifier: "com.apple.TextEdit").first {
                found.activate(options: [.activateAllWindows])
                return found
            }
            usleep(100_000)
        }
        _ = app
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
        guard depth <= 6, budget > 0 else { return }
        budget -= 1
        visit(element)
        for child in AXSupport.children(element) {
            walk(child, depth: depth + 1, budget: &budget, visit: visit)
        }
    }

    private static func firstSheet(in root: AXUIElement, budget: inout Int) -> AXUIElement? {
        guard budget > 0 else { return nil }
        budget -= 1
        if AXSupport.string(root, kAXRoleAttribute as String) == "AXSheet" { return root }
        for child in AXSupport.children(root) {
            if let sheet = firstSheet(in: child, budget: &budget) { return sheet }
        }
        return nil
    }

    private static func closePanel() async {
        let poster = CGEventPoster()
        _ = poster.pressEsc()
        try? await Task.sleep(nanoseconds: 400_000_000)
        _ = poster.pressEsc()
    }
}
