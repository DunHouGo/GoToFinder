import AppKit
import ApplicationServices
import GoToFinderKit

/// `--probe-sheet-hide`：真机上逐条验证「能不能把 Go to Folder 表单藏起来」。
///
/// 每一条实验都遵守同一个闭环：配置表单 → 写值 → Return → 校验
/// `panelDirAfter == target` 且表单已消失；任何一步不成立就打印 FAIL，不算通过。
@MainActor
enum SheetHideProbe {
    static func run(target: String, seconds: TimeInterval, triggerBundleID: String?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        print("PROBE ax=\(Permissions.accessibilityTrusted) "
            + "postEvent=\(Permissions.postEventTrusted) target=\(target) "
            + "trigger=\(triggerBundleID ?? "none")")

        let startedAt = CFAbsoluteTimeGetCurrent()
        var livePanel: PanelInfo?
        var scheduled = false

        func log(_ text: String) {
            let ms = Int(((CFAbsoluteTimeGetCurrent() - startedAt) * 1000).rounded())
            print("PROBE +\(ms)ms \(text)")
        }

        let monitor = PanelMonitor()
        monitor.onAppear = { panel in
            MainActor.assumeIsolated {
                guard livePanel == nil else { return }
                livePanel = panel
                log("panel appeared pid=\(panel.pid) app=\(panel.appName) "
                    + "kind=\(panel.kind) frame=\(panel.frame)")
                if !scheduled, let panel = livePanel {
                    scheduled = true
                    Task { @MainActor in
                        await runExperiments(panel: panel, target: target, log: log)
                        print("PROBE 结束")
                        app.terminate(nil)
                    }
                }
            }
        }
        monitor.onUpdate = { panel in
            MainActor.assumeIsolated { livePanel = panel }
        }
        monitor.start()

        if let bundle = triggerBundleID {
            log("trigger: activate \(bundle) and post Cmd+O")
            activateOrLaunch(bundleID: bundle)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
                    .activate(options: [.activateAllWindows])
                postKey(31, flags: [.maskCommand])   // ⌘O
            }
        }

        // 兜底：超时直接退出，避免探针挂住。
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            print("PROBE 超时退出（\(Int(seconds))s）")
            app.terminate(nil)
        }

        app.run()
    }

    // MARK: - 实验

    private static func runExperiments(panel: PanelInfo, target: String,
                                       log: @escaping (String) -> Void) async {
        activate(panel.bundleID)
        try? await Task.sleep(nanoseconds: 400_000_000)

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let desktop = home + "/Desktop"
        let documents = home + "/Documents"
        let downloads = home + "/Downloads"
        let applications = "/Applications"

        await experiment(name: "A-baseline", target: target, panel: panel,
                         configure: nil, log: log)
        await experiment(name: "C-minimized", target: documents, panel: panel, configure: { sheet in
            let rc = setBool(true, attribute: kAXMinimizedAttribute as String, of: sheet)
            let min = AXSupport.copyValue(sheet, kAXMinimizedAttribute as String) as? Bool
            log("C: set AXMinimized=true rc=\(rc) readback=\(min.map { "\($0)" } ?? "<nil>")")
            return .keepGoing
        }, log: log)
        await experiment(name: "D-fullscreen-readonly", target: downloads, panel: panel, configure: { sheet in
            let fs = AXSupport.copyValue(sheet, "AXFullScreen") as? Bool
            let settableFS = AXSupport.isSettable("AXFullScreen", sheet)
            let winNo = AXSupport.copyValue(sheet, "AXWindowNumber")
            let settablePos = AXSupport.isSettable(kAXPositionAttribute as String, sheet)
            let settableSize = AXSupport.isSettable(kAXSizeAttribute as String, sheet)
            let settableMin = AXSupport.isSettable(kAXMinimizedAttribute as String, sheet)
            log("D: AXFullScreen=\(fs.map { "\($0)" } ?? "<nil>") settable=\(settableFS) "
                + "AXWindowNumber=\(winNo.map { "\($0)" } ?? "<nil>") "
                + "settable pos=\(settablePos) size=\(settableSize) minimized=\(settableMin)")
            return .keepGoing
        }, log: log)
        await sidebarExperiment(panel: panel, target: desktop, log: log)
        await panelDocumentExperiment(panel: panel, target: applications, log: log)
        // B 放最后：改尺寸会破坏面板状态，不能污染前面的实验。
        await experiment(name: "B-position-offscreen", target: desktop, panel: panel, configure: { sheet in
            logAttr("sheet before", sheet, log)
            let rc1 = setPosition(CGPoint(x: -10000, y: -10000), of: sheet)
            let f1 = AXSupport.frame(of: sheet)
            log("B: set AXPosition=(-10000,-10000) rc=\(rc1) readback=\("\(String(describing: f1))")")
            let rc2 = setSize(CGSize(width: 1, height: 1), of: sheet)
            let f2 = AXSupport.frame(of: sheet)
            log("B: set AXSize=(1,1) rc=\(rc2) readback=\("\(String(describing: f2))")")
            return .keepGoing
        }, log: log)
        log("Z: 结论汇总见上面的 PASS/FAIL 行")
        activate(panel.bundleID)
    }

    private enum AfterConfigure { case keepGoing }

    private static func experiment(name: String, target: String, panel: PanelInfo,
                                   configure: ((AXUIElement) -> AfterConfigure)?,
                                   log: (String) -> Void) async {
        let tShortcut = CFAbsoluteTimeGetCurrent()
        guard formStepOpen(panel: panel, log: log) else {
            log("\(name): FAIL 没能打开 Go to Folder 表单")
            return
        }
        let field = await waitForField(panel: panel, timeout: 3.0)
        guard let field else {
            log("\(name): FAIL 表单字段一直没出现")
            return
        }
        let fieldMs = Int(((CFAbsoluteTimeGetCurrent() - tShortcut) * 1000).rounded())
        log("\(name): ⌘⇧G→字段=\(fieldMs)ms 字段 \(describe(field))")
        log("\(name): 祖先链 \(ancestorRoles(of: field).joined(separator: " > "))")
        if let sheet = sheetAncestor(of: field) {
            logAttr("\(name): sheet", sheet, log)
            _ = configure?(sheet)
        } else {
            log("\(name): FAIL 找不到 AXSheet 祖先")
        }

        let written = AXSystemBridge().setValue(target, token: field)
        let readback = AXSupport.string(field, kAXValueAttribute as String) ?? ""
        log("\(name): AXSetValue target=\"\(target)\" rc=\(written) readback=\"\(readback)\" "
            + "equal=\(readback == target)")
        guard written == 0, readback == target else {
            log("\(name): FAIL 写值失败，不按 Return")
            cancelForm()
            return
        }
        try? await Task.sleep(nanoseconds: 40_000_000)
        postKey(36)
        let tReturn = CFAbsoluteTimeGetCurrent()
        let visibleMs = Int(((tReturn - tShortcut) * 1000).rounded())

        var dirAfter: String?
        var formGone = false
        var elapsedMs = 0
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            dirAfter = PanelPathReader.currentDirectory(for: panel)?.path
            formGone = findPathField(pid: panel.pid) == nil
            elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - tReturn) * 1000).rounded())
            if let dirAfter, PathKey.normalize(dirAfter) == PathKey.normalize(target), formGone { break }
        }
        let ok = (dirAfter.map { PathKey.normalize($0) == PathKey.normalize(target) } ?? false) && formGone
        log("\(name): \(ok ? "PASS" : "FAIL") target=\"\(target)\" "
            + "panelDirAfter=\"\(dirAfter ?? "<unreadable>")\" formGone=\(formGone) "
            + "return→exit=\(elapsedMs)ms 表单可见≈\(visibleMs)ms")
        if !formGone { cancelForm() }
    }

    /// 侧边栏条目实验：先把整棵 AX 树 dump 出来，再对匹配目标路径的条目 AXPress。
    private static func sidebarExperiment(panel: PanelInfo, target: String, log: (String) -> Void) async {
        guard let window = panelWindow(panel) else {
            log("E-sidebar: FAIL 找不到面板窗口")
            return
        }
        var lines: [String] = []
        dumpTree(window, depth: 0, budget: 1500, into: &lines)
        log("E-sidebar: 树节点 \(lines.count) 行")
        for line in lines where line.contains("AXOutlineRow") { log("E-sidebar: \(line)") }

        let rows = collectSidebarRows(window)
        log("E-sidebar: 侧边栏行 \(rows.count) 条")
        for row in rows { log("E-sidebar: 行 label=\"\(row.label)\" url=\"\(row.url ?? "-")\"") }

        let raw = (target as NSString).lastPathComponent
        let localized: [String: String] = ["Desktop": "桌面", "Documents": "文稿",
                                           "Downloads": "下载", "Applications": "应用程序"]
        let wanted = [localized[raw], raw].compactMap { $0 }
        guard let match = rows.first(where: { row in
            wanted.contains(where: { row.label == $0 })
                || row.url.map { PathKey.normalize($0) == PathKey.normalize(target) } == true
        }) else {
            log("E-sidebar: 没有与 \"\(target)\" 匹配的侧边栏行（判不可用）")
            return
        }

        let before = PanelPathReader.currentDirectory(for: panel)?.path
        log("E-sidebar: 命中 label=\"\(match.label)\" panelDirBefore=\"\(before ?? "-")\"")
        let attempts: [(String, AXUIElement, String)] = [
            ("set AXSelected", match.element, kAXSelectedAttribute as String),
            ("AXPress row", match.element, kAXPressAction as String),
            ("AXPress cell", AXSupport.children(match.element).first ?? match.element, kAXPressAction as String),
            ("AXPress label", match.labelElement ?? match.element, kAXPressAction as String)
        ]
        var finalDir: String?
        for (name, element, attr) in attempts {
            let rc: Int32
            var after: String?
            if attr == kAXSelectedAttribute as String {
                rc = AXUIElementSetAttributeValue(element, kAXSelectedAttribute as CFString,
                                                  kCFBooleanTrue).rawValue
            } else {
                rc = AXUIElementPerformAction(element, kAXPressAction as CFString).rawValue
            }
            for _ in 0..<6 {
                try? await Task.sleep(nanoseconds: 120_000_000)
                after = PanelPathReader.currentDirectory(for: panel)?.path
                if let after, PathKey.normalize(after) == PathKey.normalize(target) { break }
            }
            finalDir = after
            let ok = after.map { PathKey.normalize($0) == PathKey.normalize(target) } ?? false
            log("E-sidebar: \(name) rc=\(rc) panelDirAfter=\"\(after ?? "-")\" \(ok ? "PASS" : "no-move")")
            if ok { break }
        }
        let ok = finalDir.map { PathKey.normalize($0) == PathKey.normalize(target) } ?? false
        log("E-sidebar: \(ok ? "PASS" : "FAIL") target=\"\(target)\" panelDirAfter=\"\(finalDir ?? "-")\"")
    }

    private static func collectSidebarRows(_ root: AXUIElement)
        -> [(label: String, url: String?, element: AXUIElement, labelElement: AXUIElement?)] {
        var rows: [(String, String?, AXUIElement, AXUIElement?)] = []
        walkSidebar(root, depth: 0, budget: 1500, into: &rows)
        return rows.map { (label: $0.0, url: $0.1, element: $0.2, labelElement: $0.3) }
    }

    private static func walkSidebar(_ node: AXUIElement, depth: Int, budget: Int,
                                    into rows: inout [(String, String?, AXUIElement, AXUIElement?)]) {
        guard depth <= 12, budget > 0, rows.count < 200 else { return }
        let role = AXSupport.string(node, kAXRoleAttribute as String) ?? ""
        let sub = AXSupport.string(node, kAXSubroleAttribute as String) ?? ""
        if role == "AXRow" && sub == "AXOutlineRow" {
            var labels: [String] = []
            var labelElement: AXUIElement?
            collectStaticText(node, depth: 0, labels: &labels, first: &labelElement)
            let url = AXSupport.urlString(node, kAXURLAttribute as String)
            if !labels.isEmpty || url != nil {
                rows.append((labels.joined(separator: " / "), url, node, labelElement))
            }
            return
        }
        for child in AXSupport.children(node) {
            walkSidebar(child, depth: depth + 1, budget: budget - 1, into: &rows)
        }
    }

    private static func collectStaticText(_ node: AXUIElement, depth: Int,
                                          labels: inout [String], first: inout AXUIElement?) {
        guard depth <= 3, labels.count < 3 else { return }
        let role = AXSupport.string(node, kAXRoleAttribute as String) ?? ""
        if role == "AXStaticText" {
            let value = AXSupport.string(node, kAXValueAttribute as String)
                ?? AXSupport.string(node, kAXTitleAttribute as String) ?? ""
            if !value.isEmpty {
                labels.append(value)
                if first == nil { first = node }
            }
        }
        for child in AXSupport.children(node) {
            collectStaticText(child, depth: depth + 1, labels: &labels, first: &first)
        }
    }

    /// 面板窗口自身的 AXDocument / AXURL 能不能直接写路径（零表单候选）。
    private static func panelDocumentExperiment(panel: PanelInfo, target: String, log: (String) -> Void) async {
        guard let window = panelWindow(panel) else {
            log("F-document: FAIL 找不到面板窗口")
            return
        }
        let before = PanelPathReader.currentDirectory(for: panel)?.path
        let doc = AXSupport.copyValue(window, "AXDocument")
        let docSettable = AXSupport.isSettable("AXDocument", window)
        let urlSettable = AXSupport.isSettable("AXURL", window)
        log("F-document: panelDirBefore=\"\(before ?? "-")\" AXDocument=\(doc.map { "\($0)" } ?? "<nil>") "
            + "settable=\(docSettable) AXURLsettable=\(urlSettable)")
        guard docSettable else {
            log("F-document: FAIL AXDocument 不可写（判不能）")
            return
        }
        let value = "file://" + target
        let rc = AXUIElementSetAttributeValue(window, "AXDocument" as CFString, value as CFString).rawValue
        log("F-document: set AXDocument=\"\(value)\" rc=\(rc)")
        var after: String?
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            after = PanelPathReader.currentDirectory(for: panel)?.path
            if let after, PathKey.normalize(after) == PathKey.normalize(target) { break }
        }
        let ok = after.map { PathKey.normalize($0) == PathKey.normalize(target) } ?? false
        log("F-document: \(ok ? "PASS" : "FAIL") target=\"\(target)\" panelDirAfter=\"\(after ?? "-")\"")
    }

    private static func dumpTree(_ root: AXUIElement, depth: Int, budget: Int, into lines: inout [String]) {
        guard depth <= 12, budget > 0, lines.count < 400 else { return }
        let role = AXSupport.string(root, kAXRoleAttribute as String) ?? "?"
        let sub = AXSupport.string(root, kAXSubroleAttribute as String) ?? "-"
        let title = AXSupport.string(root, kAXTitleAttribute as String)
        let desc = AXSupport.string(root, kAXDescriptionAttribute as String)
        let ident = AXSupport.string(root, kAXIdentifierAttribute as String)
        let value = AXSupport.string(root, kAXValueAttribute as String)
        let url = AXSupport.urlString(root, kAXURLAttribute as String)
        let indent = String(repeating: "  ", count: min(depth, 6))
        lines.append("\(indent)\(role)/\(sub) id=\(ident ?? "-") title=\"\(title ?? "-")\" "
            + "value=\"\(value ?? "-")\" desc=\"\(desc ?? "-")\" url=\"\(url ?? "-")\"")
        for child in AXSupport.children(root) {
            dumpTree(child, depth: depth + 1, budget: budget - 1, into: &lines)
        }
    }

    // MARK: - 表单 / AX

    private static func formStepOpen(panel: PanelInfo, log: (String) -> Void) -> Bool {
        activate(panel.bundleID)
        usleep(250_000)
        // 表单若已在，直接复用；Esc 会连面板一起关掉，绝不能先按。
        if findPathField(pid: panel.pid) != nil {
            log("form: 已有表单，直接复用")
            return true
        }
        guard AXSupport.windows(of: panel.pid).count > 0 else {
            log("form: 面板已消失，无法继续")
            return false
        }
        postKey(5, flags: [.maskCommand, .maskShift])   // ⌘⇧G
        return true
    }

    private static func waitForField(panel: PanelInfo, timeout: TimeInterval) async -> AXUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let field = findPathField(pid: panel.pid) { return field }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return nil
    }

    private static func findPathField(pid: pid_t) -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        if let focused = AXSupport.element(AXSupport.copyValue(system, kAXFocusedUIElementAttribute as String)),
           isPathField(focused) {
            return focused
        }
        for window in AXSupport.windows(of: pid) {
            if let found = searchPathField(window, depth: 0, budget: 300) { return found }
        }
        return nil
    }

    private static func isPathField(_ element: AXUIElement) -> Bool {
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        guard role == "AXTextField" || role == "AXComboBox" else { return false }
        let id = AXSupport.string(element, kAXIdentifierAttribute as String)
        if id == "PathTextField" { return true }
        let value = AXSupport.string(element, kAXValueAttribute as String) ?? ""
        return value.hasPrefix("/") && AXSupport.isSettable(kAXValueAttribute as String, element)
    }

    private static func searchPathField(_ root: AXUIElement, depth: Int, budget: Int) -> AXUIElement? {
        guard depth <= 5, budget > 0 else { return nil }
        if isPathField(root) { return root }
        for child in AXSupport.children(root) {
            if let found = searchPathField(child, depth: depth + 1, budget: budget - 1) { return found }
        }
        return nil
    }

    private static func sheetAncestor(of element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<10 {
            guard let parent = AXSupport.parent(of: current) else { return nil }
            current = parent
            if AXSupport.string(current, kAXRoleAttribute as String) == "AXSheet" { return current }
        }
        return nil
    }

    private static func ancestorRoles(of element: AXUIElement) -> [String] {
        var roles: [String] = []
        var current = element
        for _ in 0..<10 {
            guard let parent = AXSupport.parent(of: current) else { break }
            current = parent
            let role = AXSupport.string(current, kAXRoleAttribute as String) ?? "?"
            let sub = AXSupport.string(current, kAXSubroleAttribute as String)
            roles.append(sub.map { "\(role)/\($0)" } ?? role)
        }
        return roles
    }

    private static func describe(_ element: AXUIElement) -> String {
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? "-"
        let id = AXSupport.string(element, kAXIdentifierAttribute as String) ?? "-"
        let value = AXSupport.string(element, kAXValueAttribute as String) ?? "-"
        return "role=\(role) id=\(id) value=\"\(value)\""
    }

    private static func logAttr(_ prefix: String, _ sheet: AXUIElement, _ log: (String) -> Void) {
        let sub = AXSupport.string(sheet, kAXSubroleAttribute as String) ?? "-"
        let frame = AXSupport.frame(of: sheet)
        let minimized = AXSupport.copyValue(sheet, kAXMinimizedAttribute as String) as? Bool
        let windowNumber = AXSupport.copyValue(sheet, "AXWindowNumber")
        log("\(prefix): role=\(AXSupport.string(sheet, kAXRoleAttribute as String) ?? "-") "
            + "subrole=\(sub) frame=\(frame.map { "\($0)" } ?? "<nil>") "
            + "minimized=\(minimized.map { "\($0)" } ?? "<nil>") "
            + "windowNumber=\(windowNumber.map { "\($0)" } ?? "<nil>")")
        log("\(prefix): attrs=\(AXSupport.attributeNames(sheet).joined(separator: ","))")
    }

    private static func panelWindow(_ panel: PanelInfo) -> AXUIElement? {
        let windows = AXSupport.windows(of: panel.pid)
        return windows.first { AXSupport.frame(of: $0).map { abs($0.width - panel.frame.width) < 4
            && abs($0.height - panel.frame.height) < 4 } ?? false } ?? windows.first
    }

    // MARK: - 工具

    private static func setPosition(_ point: CGPoint, of element: AXUIElement) -> Int32 {
        var mutable = point
        guard let value = AXValueCreate(.cgPoint, &mutable) else { return -25201 }
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value).rawValue
    }

    private static func setSize(_ size: CGSize, of element: AXUIElement) -> Int32 {
        var mutable = size
        guard let value = AXValueCreate(.cgSize, &mutable) else { return -25201 }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value).rawValue
    }

    private static func setBool(_ flag: Bool, attribute: String, of element: AXUIElement) -> Int32 {
        AXUIElementSetAttributeValue(element, attribute as CFString,
                                     flag ? kCFBooleanTrue : kCFBooleanFalse).rawValue
    }

    private static func cancelForm() {
        postKey(53)   // Esc
    }

    private static func activate(_ bundleID: String) {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?
            .activate(options: [.activateAllWindows])
    }

    private static func postKey(_ code: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)
        let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }

    private static func activateOrLaunch(bundleID: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate(options: [.activateAllWindows])
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.open(url)
        }
    }
}
