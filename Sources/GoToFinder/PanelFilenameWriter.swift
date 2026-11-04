import Foundation
import AppKit
import ApplicationServices
import GoToFinderKit

/// 把文件名写进 Open/Save 面板的文件名输入框，并用读回值确认是否生效。
/// 面板结构不稳定，找不到可写字段时如实返回 written=false，由调用方降级为“已跳到所在文件夹”。
enum PanelFilenameWriter {
    struct Outcome {
        let written: Bool
        let readback: String?
        let selected: Bool
    }

    static func write(_ filename: String, panel: PanelInfo) -> Outcome {
        guard let window = panelWindow(for: panel) else {
            return Outcome(written: false, readback: nil, selected: false)
        }
        guard let field = filenameField(in: window, depth: 0, budget: 120) else {
            return Outcome(written: false, readback: nil, selected: false)
        }
        let rc = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString,
                                              filename as CFTypeRef).rawValue
        let readback = AXSupport.string(field, kAXValueAttribute as String)
        let written = rc == 0
        let selected = written && readback == filename
        return Outcome(written: written, readback: readback, selected: selected)
    }

    /// Open 面板是独立窗口；Save 面板是挂在文档窗口上的 sheet，要先在窗口子树里找 AXSheet。
    private static func panelWindow(for panel: PanelInfo) -> AXUIElement? {
        let windows = AXSupport.windows(of: panel.pid)
        if let match = windows.first(where: { frameMatches($0, panel.frame) }) {
            return match
        }
        for window in windows {
            if let sheet = sheet(matching: panel.frame, in: window, depth: 0, budget: 80) {
                return sheet
            }
        }
        return windows.first
    }

    private static func frameMatches(_ element: AXUIElement, _ frame: CGRect) -> Bool {
        guard let other = AXSupport.frame(of: element) else { return false }
        return abs(other.width - frame.width) < 4 && abs(other.height - frame.height) < 4
    }

    private static func sheet(matching frame: CGRect, in element: AXUIElement,
                              depth: Int, budget: Int) -> AXUIElement? {
        guard depth <= 6, budget > 0 else { return nil }
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXSheet",
           frameMatches(element, frame) {
            return element
        }
        var remaining = budget - 1
        for child in AXSupport.children(element) {
            if remaining <= 0 { break }
            if let found = sheet(matching: frame, in: child, depth: depth + 1, budget: remaining) {
                return found
            }
            remaining -= 1
        }
        return nil
    }

    /// 优先 identifier/description 带 name/save 的可写文本框；搜索框与路径框会被降权，
    /// 避免把文件名写进搜索框后“读回一致”造成假成功。
    private static func filenameField(in element: AXUIElement, depth: Int,
                                      budget: Int) -> AXUIElement? {
        var candidates: [(score: Int, element: AXUIElement)] = []
        collectFields(in: element, depth: depth, budget: budget, into: &candidates)
        return candidates.max { $0.score < $1.score }?.element
    }

    private static func collectFields(in element: AXUIElement, depth: Int, budget: Int,
                                      into candidates: inout [(score: Int, element: AXUIElement)]) {
        guard depth <= 8, budget > 0 else { return }
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXTextField",
           AXSupport.isSettable(kAXValueAttribute as String, element) {
            let identifier = (AXSupport.string(element, "AXIdentifier") ?? "").lowercased()
            let description = (AXSupport.string(element, kAXDescriptionAttribute as String) ?? "").lowercased()
            let title = (AXSupport.string(element, kAXTitleAttribute as String) ?? "").lowercased()
            let subrole = (AXSupport.string(element, kAXSubroleAttribute as String) ?? "").lowercased()
            let value = AXSupport.string(element, kAXValueAttribute as String) ?? ""
            let looksLikePath = value.hasPrefix("/") || value.hasPrefix("~")
            let looksLikeName = identifier.contains("name") || identifier.contains("save")
                || description.contains("name") || description.contains("save")
                || title.contains("name") || title.contains("save")
                || description.contains("文件名")
            let isSearch = subrole.contains("search") || identifier.contains("search")
                || description.contains("search") || description.contains("搜索")
            var score = 0
            if looksLikeName { score += 3 }
            if isSearch { score -= 5 }
            if looksLikePath { score -= 2 }
            candidates.append((score, element))
        }
        var remaining = budget - 1
        for child in AXSupport.children(element) {
            if remaining <= 0 { break }
            collectFields(in: child, depth: depth + 1, budget: remaining, into: &candidates)
            remaining -= 1
        }
    }
}
