import Foundation
import ApplicationServices
import AppKit

/// 零表单跳转：Open/Save 面板的侧边栏是 `AXOutline`，把目标位置对应的行设为
/// `AXSelected=true` 就能直接切换面板目录（实测 rc=0 且目录随即改变），不需要 ⌘⇧G 表单。
///
/// 只对“侧边栏几乎必然会列出”的标准位置尝试，避免为任意路径白扫一遍 AX 树。
public enum SidebarSelector {
    public static func isCandidate(_ path: String,
                                   home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> Bool {
        let target = PathKey.normalize(path)
        if target == PathKey.normalize(home) { return true }
        if target == PathKey.normalize("/Applications") || target == PathKey.normalize("/Users/Shared") {
            return true
        }
        let wellKnown: [FileManager.SearchPathDirectory] = [
            .desktopDirectory, .documentDirectory, .downloadsDirectory, .applicationDirectory,
        ]
        for directory in wellKnown {
            if let url = FileManager.default.urls(for: directory, in: .userDomainMask).first,
               PathKey.normalize(url.path) == target {
                return true
            }
        }
        if let url = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first,
           PathKey.normalize(url.path) == target {
            return true
        }
        return PathKey.isVolumeRoot(target, mountPoints: PathKey.mountPoints())
    }

    /// 目标在侧边栏可能显示的本地化名称（系统语言决定，例如 桌面 / 文稿 / 下载）。
    /// `displayName(atPath:)` 用的是本 App 的本地化（英文），所以再补一张常见系统语言的别名表。
    public static func displayNames(for path: String) -> [String] {
        var names: [String] = []
        let localized = FileManager.default.displayName(atPath: PathKey.standardized(path))
        if !localized.isEmpty { names.append(localized) }
        let last = (path as NSString).lastPathComponent
        if !last.isEmpty, !names.contains(last) { names.append(last) }
        for alias in standardAliases(for: path) where !names.contains(alias) {
            names.append(alias)
        }
        return names
    }

    private static func standardAliases(for path: String) -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let map: [String: [String]] = [
            home + "/Desktop": ["桌面", "Desktop"],
            home + "/Documents": ["文稿", "文件", "Documents"],
            home + "/Downloads": ["下载", "下載", "Downloads"],
            "/Applications": ["应用程序", "應用程式", "Applications"],
        ]
        return map[PathKey.standardized(path)] ?? []
    }

    /// 在面板侧边栏里选中与名称匹配的行。
    /// 返回值只代表“选中动作已发出”，目录是否真的变了必须由调用方复核。
    /// 传入 `target` 后先过 `ZeroFormCoverage`：同名多行（不同父目录）直接判不可用，
    /// 避免先选错行再回退表单。
    public static func selectRow(matching names: [String],
                                 panel: PanelInfo,
                                 target: String? = nil) -> (selected: Bool, label: String?) {
        guard let window = panelWindow(for: panel) else { return (false, nil) }
        guard let outline = findOutline(in: window, depth: 0, budget: 60) else { return (false, nil) }
        var matches: [(element: AXUIElement, label: String)] = []
        for row in AXSupport.children(outline) {
            guard AXSupport.string(row, kAXRoleAttribute as String) == "AXRow",
                  let label = firstStaticTextValue(in: row), names.contains(label) else { continue }
            matches.append((row, label))
        }
        if let target {
            let entries = matches.map { PanelSidebarEntry(name: $0.label, path: nil) }
            guard ZeroFormCoverage.decide(entries: entries, target: target,
                                          candidateNames: names).usesZeroForm else {
                return (false, nil)
            }
        }
        guard let match = matches.first else { return (false, nil) }
        let rc = AXUIElementSetAttributeValue(match.element, kAXSelectedAttribute as CFString,
                                              kCFBooleanTrue).rawValue
        return (rc == 0, match.label)
    }

    private static func panelWindow(for panel: PanelInfo) -> AXUIElement? {
        let windows = AXSupport.windows(of: panel.pid)
        return windows.first { window in
            guard let frame = AXSupport.frame(of: window) else { return false }
            return abs(frame.width - panel.frame.width) < 4 && abs(frame.height - panel.frame.height) < 4
        } ?? windows.first
    }

    private static func findOutline(in element: AXUIElement, depth: Int, budget: Int) -> AXUIElement? {
        guard depth <= 5, budget > 0 else { return nil }
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXOutline" { return element }
        for child in AXSupport.children(element) {
            if let found = findOutline(in: child, depth: depth + 1, budget: budget - 1) { return found }
        }
        return nil
    }

    private static func firstStaticTextValue(in row: AXUIElement, depth: Int = 0) -> String? {
        guard depth <= 3 else { return nil }
        if AXSupport.string(row, kAXRoleAttribute as String) == "AXStaticText" {
            let value = AXSupport.string(row, kAXValueAttribute as String)
                ?? AXSupport.string(row, kAXTitleAttribute as String)
            if let value, !value.isEmpty { return value }
        }
        for child in AXSupport.children(row) {
            if let found = firstStaticTextValue(in: child, depth: depth + 1) { return found }
        }
        return nil
    }
}
