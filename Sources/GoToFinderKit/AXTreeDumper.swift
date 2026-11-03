import Foundation
import ApplicationServices
import AppKit

/// S1/S2 诊断：把前台 App 的 Open/Save 面板 AX 树完整落盘。
/// 授权辅助功能后运行 `GoToFinder --diagnose` 即可产出报告。
public enum AXTreeDumper {
    public static func dumpFrontmost() -> URL? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return dump(pid: app.processIdentifier, appName: app.localizedName ?? "unknown")
    }

    /// 在所有普通 App 里找正在显示 Open/Save 面板的那个，然后 dump。
    /// 这样即使用户在终端里执行诊断，也不依赖“终端是前台”。
    public static func dumpAnyPanel(explicitPID: pid_t? = nil) -> URL? {
        if let explicitPID {
            let name = NSRunningApplication(processIdentifier: explicitPID)?.localizedName ?? "pid \(explicitPID)"
            return dump(pid: explicitPID, appName: name)
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            let pid = app.processIdentifier
            guard pid != getpid() else { continue }
            for window in AXSupport.windows(of: pid) {
                let identifier = AXSupport.string(window, kAXIdentifierAttribute as String) ?? ""
                if identifier.contains("open-panel") || identifier.contains("save-panel") {
                    return dump(pid: pid, appName: app.localizedName ?? "unknown")
                }
            }
        }
        print("未找到正在显示的 Open/Save 面板。")
        print("请先打开目标 App 的 Open 或 Save 对话框，保持对话框开着，再运行本命令。")
        print("（如果仍找不到，可能是本进程未被授予辅助功能权限。）")
        return dumpFrontmost()
    }

    public static func dump(pid: pid_t, appName: String, quiet: Bool = false) -> URL? {
        guard Permissions.accessibilityTrusted else {
            print("缺少辅助功能权限。请先在 系统设置 > 隐私与安全性 > 辅助功能 中勾选 GoToFinder。")
            return nil
        }
        var out: [String] = []
        out.append("# GoToFinder AX 诊断")
        out.append("# date=\(ISO8601DateFormatter().string(from: Date()))")
        out.append("# pid=\(pid) app=\(appName) axTrusted=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
        out.append("# screen=\(NSScreen.main?.frame.debugDescription ?? "nil")")

        let windows = AXSupport.windows(of: pid)
        out.append("windows=\(windows.count)")
        var budget = maxNodes
        for (index, window) in windows.enumerated() {
            out.append("\n## window[\(index)]")
            dumpElement(window, depth: 0, into: &out, nodeBudget: &budget)
        }

        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("s2-\(formatter.string(from: Date())).txt")
        try? out.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        if !quiet {
            print(out.joined(separator: "\n"))
            print("\n报告已写入：\(url.path)")
        }
        return url
    }

    private static var maxNodes = 600

    private static func dumpElement(_ element: AXUIElement, depth: Int, into out: inout [String], nodeBudget: inout Int) {
        guard depth <= 10, nodeBudget > 0 else { return }
        nodeBudget -= 1
        let indent = String(repeating: "  ", count: depth)
        var namesRef: CFArray?
        var names: [String] = []
        if AXUIElementCopyAttributeNames(element, &namesRef) == .success,
           let list = namesRef as? [String] {
            names = list
        }
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? "?"
        let subrole = AXSupport.string(element, kAXSubroleAttribute as String) ?? ""
        let identifier = AXSupport.string(element, kAXIdentifierAttribute as String) ?? ""
        let title = AXSupport.string(element, kAXTitleAttribute as String) ?? ""
        let value = AXSupport.string(element, kAXValueAttribute as String) ?? ""
        let frame = AXSupport.frame(of: element).map { "\(Int($0.origin.x)),\(Int($0.origin.y)) \(Int($0.width))x\(Int($0.height))" } ?? "-"
        out.append("\(indent)- role=\(role) subrole=\(subrole) id=\(identifier) title=\(title) value=\(value.prefix(160)) frame=\(frame)")
        if let doc = AXSupport.copyValue(element, kAXDocumentAttribute as String) {
            out.append("\(indent)  AXDocument=\(doc)")
        }
        // 记录疑似 POSIX 路径的值，便于判断 S2 是否可读
        for name in names where ["AXValue", "AXDocument", "AXURL", "AXFilename"].contains(name) {
            if let raw = AXSupport.copyValue(element, name), let s = raw as? String, s.hasPrefix("/") {
                out.append("\(indent)  candidate[\(name)]=\(s)")
            }
        }
        out.append("\(indent)  attrs=\(names.joined(separator: ","))")
        for child in AXSupport.children(element) {
            dumpElement(child, depth: depth + 1, into: &out, nodeBudget: &nodeBudget)
        }
    }
}
