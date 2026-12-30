import Foundation
import ApplicationServices
import AppKit

public enum AXSupport {
    /// 单次 AX 请求最多等 0.25s。系统默认是无限等：目标窗口不响应时会把调用线程
    /// （通常就是主线程）一起冻住，表现成整个浮层卡死。
    public static let messagingTimeoutSeconds: Float = 0.25

    /// 进程级 AX 超时。官方头文件说明：把 system-wide 元素传给
    /// `AXUIElementSetMessagingTimeout` 即对当前进程全局生效，所以只在这里设一次，
    /// 各调用点不要零散重复设置。
    @discardableResult
    public static func enableGlobalMessagingTimeout() -> AXError {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), messagingTimeoutSeconds)
    }

    public static func copyValue(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let rc = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return rc == .success ? value : nil
    }

    public static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copyValue(element, attribute) as? String
    }

    /// AXURL 有时返回 CFURL（Finder 文件列表常见 `file:///.file/id=...` 文件引用 URL）。
    /// 文件 URL 统一转成真实路径，调用方只需按 "/" 开头的 POSIX 路径处理。
    public static func urlString(_ element: AXUIElement, _ attribute: String) -> String? {
        guard let raw = copyValue(element, attribute) else { return nil }
        if let url = raw as? URL {
            return url.isFileURL ? url.path : url.absoluteString
        }
        return raw as? String
    }

    /// `AXUIElementCopyAttributeValue` 返回 CFTypeRef；这里做一次带类型检查的转换。
    public static func element(_ raw: CFTypeRef?) -> AXUIElement? {
        guard let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    public static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        return element(copyValue(app, kAXFocusedWindowAttribute as String))
    }

    public static func children(_ element: AXUIElement) -> [AXUIElement] {
        (copyValue(element, kAXChildrenAttribute as String) as? [AXUIElement]) ?? []
    }

    public static func windows(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        return (copyValue(app, kAXWindowsAttribute as String) as? [AXUIElement]) ?? []
    }

    public static func frame(of element: AXUIElement) -> CGRect? {
        guard let posRef = copyValue(element, kAXPositionAttribute as String),
              let sizeRef = copyValue(element, kAXSizeAttribute as String) else { return nil }
        return rect(position: posRef, size: sizeRef)
    }

    private static func rect(position posRef: CFTypeRef, size sizeRef: CFTypeRef) -> CGRect? {
        guard CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posRef as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    /// 递归收集按钮标题（只向下 3 层，避免过大开销）。
    public static func buttonTitles(in element: AXUIElement, depth: Int = 0) -> [String] {
        guard depth < 3 else { return [] }
        var titles: [String] = []
        for child in children(element) {
            if string(child, kAXRoleAttribute as String) == "AXButton",
               let title = string(child, kAXTitleAttribute as String) {
                titles.append(title)
            }
            titles.append(contentsOf: buttonTitles(in: child, depth: depth + 1))
        }
        return titles
    }

    /// 带错误码的存活探测：区分“读超时”和“元素没了”。
    public static func probePanel(_ element: AXUIElement) -> PanelProbe {
        var role: CFTypeRef?
        let roleCode = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        return PanelProbe.evaluate(role: roleCode) {
            var position: CFTypeRef?
            var size: CFTypeRef?
            var code = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position)
            if code == .success {
                code = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size)
            }
            guard code == .success, let position, let size else { return (code, nil) }
            return (code, rect(position: position, size: size))
        }
    }

    public static func isAlive(_ element: AXUIElement) -> Bool {
        var role: CFTypeRef?
        let rc = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        return rc == .success
    }

    public static func parent(of child: AXUIElement) -> AXUIElement? {
        Self.element(copyValue(child, kAXParentAttribute as String))
    }

    public static func attributeNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success,
              let list = names as? [String] else { return [] }
        return list
    }

    public static func isSettable(_ attribute: String, _ element: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success else {
            return false
        }
        return settable.boolValue
    }

    /// 元素支持的动作名（AXConfirm / AXCancel / AXPress…）。
    public static func actionNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
              let list = names as? [String] else { return [] }
        return list
    }

    /// 在子树里查找指定 role 的节点（深度与节点数都受限，用于快速判断表单是否还在）。
    public static func containsRole(_ role: String, in root: AXUIElement,
                                    depth: Int = 0, budget: inout Int) -> Bool {
        guard depth <= 3, budget > 0 else { return false }
        budget -= 1
        if string(root, kAXRoleAttribute as String) == role { return true }
        for child in children(root) {
            if containsRole(role, in: child, depth: depth + 1, budget: &budget) { return true }
        }
        return false
    }
}

public enum Permissions {
    public static var accessibilityTrusted: Bool { AXIsProcessTrusted() }

    public static var postEventTrusted: Bool { CGPreflightPostEventAccess() }

    public static func requestAccessibilityPrompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    public static func requestPostEventPrompt() -> Bool { CGRequestPostEventAccess() }

    public static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    public static func openInputMonitoringSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    private static func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}
