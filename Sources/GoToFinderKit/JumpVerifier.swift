import Foundation
import ApplicationServices
import AppKit

/// `--verify-jump <path>`：对当前前台/正在显示的 NSOpenPanel 做一次真实跳转，
/// 逐步打印每个 AX 调用的结果（错误码 + 元素属性），并把同样的内容写进日志。
public enum JumpVerifier {
    public static let usage = """
    用法: GoToFinder.app/Contents/MacOS/GoToFinder --verify-jump /绝对/路径

    需要：目标 App 的 Open/Save 对话框正在显示，且 GoToFinder 已获得
    辅助功能 + 输入模拟（PostEvent）权限。
    """

    @MainActor
    public static func run(path: String) async -> Int32 {
        print("[0] permissions: ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
        guard Permissions.accessibilityTrusted else {
            print("""
            ✗ 缺少辅助功能权限（AXIsProcessTrusted=false）。

            1. 打开 dist/GoToFinder.app，在弹窗里点 “Open System Settings”，
               在 隐私与安全性 → 辅助功能 中勾选 GoToFinder。
            2. 完全退出 GoToFinder（菜单栏图标 → Quit），重新打开。
            3. 打开任意 App 的 Open 对话框并保持显示，再执行本命令。

            注意：每次重新 build（ad-hoc 签名）都会换 cdhash，系统设置里的旧条目
            会失效；需要重新勾选（或先 “−” 删除旧条目再重新添加）。
            """)
            return 3
        }

        guard let panel = findPanel() else {
            print("✗ 没找到正在显示的 Open/Save 面板。")
            print("  请先打开目标 App 的 Open 或 Save 对话框并保持它显示，再执行本命令。")
            return 2
        }

        print("[1] permissions: ax=true postEvent=\(Permissions.postEventTrusted)")
        print("[2] panel: pid=\(panel.pid) app=\(panel.appName) bundle=\(panel.bundleID) "
              + "kind=\(panel.kind.rawValue) id=\(panel.identifier ?? "-") title=\"\(panel.title ?? "")\"")
        print("[3] 面板内可读路径候选: \(pathCandidates(in: panel.element).joined(separator: ", "))")

        if let app = NSRunningApplication(processIdentifier: panel.pid) {
            app.activate()
            // 从终端执行时，必须先把面板所属 App 切到前台，全局焦点查询才会指向它的字段
            for _ in 0..<15 {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == panel.pid { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
            print("[4] activate: frontmost=\(front) target=\(panel.pid) "
                  + "\(front == panel.pid ? "ok" : "WARN 未切到前台")")
        }

        let trace: @Sendable (String) -> Void = { line in
            print("    \(line)")
        }
        let jumper = DialogJumper(trace: trace)

        let info = PanelInfo(pid: panel.pid, bundleID: panel.bundleID, appName: panel.appName,
                             kind: panel.kind, frame: panel.frame,
                             identifier: panel.identifier, title: panel.title ?? "")

        print("[5] jump begin -> \(path)")
        let result = await jumper.jump(to: path, panel: info)

        switch result {
        case .success:
            print("[6] RESULT: success")
            Diagnostics.shared.log("verify-jump success path=\(path) app=\(panel.bundleID)")
            return 0
        case .failure(let error):
            print("[6] RESULT: failure \(error.diagnostics)")
            Diagnostics.shared.error("verify-jump failed path=\(path) app=\(panel.bundleID): \(error.diagnostics)")
            return 4
        }
    }

    // MARK: - 查找面板

    @MainActor
    private static func findPanel() -> (pid: pid_t, bundleID: String, appName: String,
                                        kind: PanelKind, frame: CGRect, identifier: String?,
                                        title: String?, element: AXUIElement)? {
        var apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        if let front = NSWorkspace.shared.frontmostApplication,
           let index = apps.firstIndex(where: { $0.processIdentifier == front.processIdentifier }) {
            apps.insert(apps.remove(at: index), at: 0)
        }
        for app in apps {
            let pid = app.processIdentifier
            for window in AXSupport.windows(of: pid) {
                let identifier = AXSupport.string(window, kAXIdentifierAttribute as String)
                let title = AXSupport.string(window, kAXTitleAttribute as String) ?? ""
                let subrole = AXSupport.string(window, kAXSubroleAttribute as String)
                let role = AXSupport.string(window, kAXRoleAttribute as String) ?? ""
                guard role == "AXWindow" || role == "AXSheet" else { continue }

                let looksLikePanel = (identifier?.contains("open-panel") == true)
                    || (identifier?.contains("save-panel") == true)
                    || title.lowercased().contains("open")
                    || title.lowercased().contains("save")
                    || title.contains("打开") || title.contains("存储") || title.contains("另存")
                guard looksLikePanel else { continue }

                let buttons = AXSupport.buttonTitles(in: window)
                let attrs = PanelAttributes(identifier: identifier, title: title,
                                            subrole: subrole, buttonTitles: buttons)
                guard let kind = PanelClassifier.classify(attrs),
                      let frame = AXSupport.frame(of: window),
                      frame.width > 240, frame.height > 120 else { continue }

                return (pid, app.bundleIdentifier ?? "pid.\(pid)", app.localizedName ?? "unknown",
                        kind, frame, identifier, title, window)
            }
        }
        return nil
    }

    /// 顺带验证 S2：面板窗口及其子元素里是否有可读的 POSIX 路径属性。
    public static func pathCandidates(in window: AXUIElement) -> [String] {
        var found: [String] = []
        var budget = 60
        func visit(_ element: AXUIElement, depth: Int) {
            guard depth <= 3, budget > 0 else { return }
            budget -= 1
            var namesRef: CFArray?
            if AXUIElementCopyAttributeNames(element, &namesRef) == .success,
               let names = namesRef as? [String] {
                for name in names where ["AXValue", "AXDocument", "AXURL", "AXFilename", "AXDescription"].contains(name) {
                    if let raw = AXSupport.copyValue(element, name), let s = raw as? String, s.hasPrefix("/") {
                        found.append("\(name)=\(s)")
                    }
                }
            }
            for child in AXSupport.children(element) {
                visit(child, depth: depth + 1)
            }
        }
        visit(window, depth: 0)
        return found.isEmpty ? ["none（S2 未读到面板当前目录）"] : found
    }
}
