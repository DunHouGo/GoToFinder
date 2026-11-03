import Foundation
import AppKit
import ApplicationServices

/// `--probe-finder`：打印 Finder 当前窗口的所有路径候选与最终解析结果，并落盘完整 AX 树。
/// 输出同时写入 `~/Library/Logs/GoToFinder/probe-finder-*.txt`，方便经 `open -n ... --args` 启动后回读。
public enum FinderProbe {
    public static func run() -> Int32 {
        var out: [String] = []
        func emit(_ line: String) {
            print(line)
            out.append(line)
        }

        emit("permissions: ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
        guard Permissions.accessibilityTrusted else {
            emit("缺少辅助功能权限，无法读取 Finder 的 AX 树。")
            emit("请用 open -n dist/GoToFinder.app --args --probe-finder 启动。")
            flush(out)
            return 3
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        else {
            emit("Finder 未运行。")
            flush(out)
            return 2
        }
        let pid = app.processIdentifier
        let focused = AXSupport.focusedWindow(of: pid)
        let windows = AXSupport.windows(of: pid)
        guard let window = focused ?? windows.first else {
            emit("Finder 没有可读窗口（先在 Finder 里打开一个目录）。")
            flush(out)
            return 2
        }

        let role = AXSupport.string(window, kAXRoleAttribute as String) ?? "?"
        let subrole = AXSupport.string(window, kAXSubroleAttribute as String) ?? ""
        let identifier = AXSupport.string(window, kAXIdentifierAttribute as String) ?? ""
        let title = AXSupport.string(window, kAXTitleAttribute as String) ?? ""
        emit("finder pid=\(pid) windows=\(windows.count) focusedWindow=\(focused != nil)")
        emit("window role=\(role) subrole=\(subrole) id=\(identifier) title=\"\(title)\"")

        // 关键取证：AXDocument 到底是“读不到”还是“读到了非字符串”。
        emit(rawAttribute(window, kAXDocumentAttribute as String, name: "AXDocument"))
        emit(rawAttribute(window, kAXURLAttribute as String, name: "AXURL"))
        for attribute in [kAXProxyAttribute as String, kAXTitleUIElementAttribute as String] {
            if let element = AXSupport.element(AXSupport.copyValue(window, attribute)) {
                emit("\(attribute) element role=\(AXSupport.string(element, kAXRoleAttribute as String) ?? "?") "
                    + "subrole=\(AXSupport.string(element, kAXSubroleAttribute as String) ?? "") "
                    + "id=\(AXSupport.string(element, kAXIdentifierAttribute as String) ?? "") "
                    + "title=\(AXSupport.string(element, kAXTitleAttribute as String) ?? "") "
                    + "value=\(AXSupport.string(element, kAXValueAttribute as String) ?? "")")
                emit("  " + rawAttribute(element, kAXURLAttribute as String, name: "AXURL"))
                emit("  " + rawAttribute(element, kAXDocumentAttribute as String, name: "AXDocument"))
                emit("  " + rawAttribute(element, "AXFilename", name: "AXFilename"))
            } else {
                emit("\(attribute) element: <none>")
            }
        }

        let candidates = AXPathReader.candidates(in: window)
        emit("candidates=\(candidates.count)")
        for candidate in candidates {
            emit("  source=\(candidate.source) kind=\(candidate.kind.rawValue) raw=\"\(candidate.raw)\"")
        }

        let resolved = AXPathResolver.resolve(candidates)
        if let resolved {
            emit("RESULT path=\(resolved.path) source=\(resolved.source)")
        } else {
            emit("RESULT unresolved")
        }

        emit("ITEM_URLS (用于判断是否可用“当前列任一子项取父目录”回退):")
        var urlCount = 0
        scanItemURLs(window, depth: 0, count: &urlCount) { line in emit(line) }
        emit("ITEM_URLS total=\(urlCount)")

        if let url = AXTreeDumper.dump(pid: pid, appName: "Finder", quiet: true) {
            emit("AX tree dump=\(url.path)")
        }
        if let url = flush(out) {
            emit("probe transcript=\(url.path)")
        }
        return resolved == nil ? 2 : 0
    }

    /// 扫描可读的 AXURL（Finder 文件列表项），用于验证“父目录”回退。
    private static func scanItemURLs(_ element: AXUIElement, depth: Int, count: inout Int,
                                     emit: (String) -> Void) {
        guard depth <= 8, count < 12 else { return }
        if let raw = AXSupport.copyValue(element, kAXURLAttribute as String) {
            let role = AXSupport.string(element, kAXRoleAttribute as String) ?? "?"
            let value = AXSupport.string(element, kAXValueAttribute as String) ?? ""
            emit("  role=\(role) AXURL(type=\(CFGetTypeID(raw))) \(raw) value=\"\(value)\"")
            count += 1
        }
        for child in AXSupport.children(element) {
            scanItemURLs(child, depth: depth + 1, count: &count, emit: emit)
        }
    }

    /// 打印一次原始读取的结果：错误码、CF 类型、描述。
    private static func rawAttribute(_ element: AXUIElement, _ attribute: String, name: String) -> String {
        var value: CFTypeRef?
        let rc = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard rc == .success else {
            return "\(name): rc=\(rc.rawValue) (\(errorName(rc)))"
        }
        guard let value else { return "\(name): rc=0 value=nil" }
        let typeID = CFGetTypeID(value)
        let typeName: String
        switch typeID {
        case CFStringGetTypeID(): typeName = "CFString"
        case CFURLGetTypeID(): typeName = "CFURL"
        case AXUIElementGetTypeID(): typeName = "AXUIElement"
        case CFArrayGetTypeID(): typeName = "CFArray"
        default: typeName = "CFType(\(typeID))"
        }
        return "\(name): rc=0 type=\(typeName) value=\(value)"
    }

    private static func errorName(_ rc: AXError) -> String {
        switch rc {
        case .success: return "success"
        case .failure: return "failure"
        case .illegalArgument: return "illegalArgument"
        case .invalidUIElement: return "invalidUIElement"
        case .invalidUIElementObserver: return "invalidUIElementObserver"
        case .cannotComplete: return "cannotComplete"
        case .attributeUnsupported: return "attributeUnsupported"
        case .actionUnsupported: return "actionUnsupported"
        case .notificationUnsupported: return "notificationUnsupported"
        case .notImplemented: return "notImplemented"
        case .notificationAlreadyRegistered: return "notificationAlreadyRegistered"
        case .notificationNotRegistered: return "notificationNotRegistered"
        case .apiDisabled: return "apiDisabled"
        case .noValue: return "noValue"
        case .parameterizedAttributeUnsupported: return "parameterizedAttributeUnsupported"
        case .notEnoughPrecision: return "notEnoughPrecision"
        @unknown default: return "unknown(\(rc.rawValue))"
        }
    }

    @discardableResult
    private static func flush(_ lines: [String]) -> URL? {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("probe-finder-\(formatter.string(from: Date())).txt")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
