import ApplicationServices
import GoToFinderKit

/// 把浮层的输入关键字写进前台文件面板自己的搜索框（Listary 的“输入即搜”）。
/// 任何失败都只写日志、返回 false：调用方继续用浮层自己的候选过滤，绝不弹错。
final class PanelSearchBridge {
    private var cachedPid: pid_t?
    private var cachedField: AXUIElement?

    /// `keyword` 为空串表示清空面板搜索框。
    @discardableResult
    func write(_ keyword: String, to pid: pid_t, panel: PanelInfo? = nil) -> Bool {
        guard Permissions.accessibilityTrusted else { return false }
        guard let field = searchField(for: pid, panel: panel) else { return false }
        guard AXSupport.isSettable(kAXValueAttribute as String, field) else {
            Diagnostics.shared.log("panel search: field not settable pid=\(pid)")
            return false
        }
        let rc = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, keyword as CFString)
        if rc != .success {
            // 面板可能换了窗口：下次重新找。
            cachedField = nil
            cachedPid = nil
        }
        return rc == .success
    }

    private func searchField(for pid: pid_t, panel: PanelInfo?) -> AXUIElement? {
        if let cachedField, cachedPid == pid, AXSupport.isAlive(cachedField) {
            return cachedField
        }
        cachedField = nil
        // 优先限定在目标文件面板窗口内查找，避免误写宿主文档窗口自带的 Search 输入框。
        let windows: [AXUIElement]
        if let panel, let target = PanelPathReader.window(for: panel) {
            windows = [target]
        } else {
            windows = AXSupport.windows(of: pid)
        }
        for window in windows {
            var budget = 400
            if let field = findSearchField(in: window, depth: 0, budget: &budget) {
                cachedPid = pid
                cachedField = field
                return field
            }
        }
        return nil
    }

    /// 面板的搜索框实测为 `AXTextField` 且 identifier 为 Search；同时兼容 ComboBox 形态。
    private func findSearchField(in element: AXUIElement, depth: Int, budget: inout Int) -> AXUIElement? {
        guard depth <= 8, budget > 0 else { return nil }
        budget -= 1
        let role = AXSupport.string(element, kAXRoleAttribute as String)
        if role == "AXTextField" || role == "AXComboBox",
           AXSupport.string(element, kAXIdentifierAttribute as String) == PanelSearchSync.fieldIdentifier {
            return element
        }
        for child in AXSupport.children(element) {
            if let found = findSearchField(in: child, depth: depth + 1, budget: &budget) {
                return found
            }
        }
        return nil
    }
}
