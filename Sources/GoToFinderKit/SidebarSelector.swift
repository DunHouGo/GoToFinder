import Foundation
import ApplicationServices
import AppKit

/// 是否尝试侧边栏零表单。
///
/// 只要面板没有自己的地址栏，任何目录都先试侧边栏——用户自己加进 Finder 侧边栏的
/// 目录（例如 `boghma hub`、`M4D`、`询价`）不在标准位置表里，按旧的白名单会直接
/// 漏到 ⌘⇧G 表单，这正是“侧边栏有的地址还走浮窗”的原因。
public enum SidebarAttemptPolicy {
    public static func shouldTrySidebar(jumpShowsAddressBar: Bool) -> Bool {
        !jumpShowsAddressBar
    }
}

/// 零表单跳转：Open/Save 面板的侧边栏是 `AXOutline`，把目标位置对应的行设为
/// `AXSelected=true` 就能直接切换面板目录（实测 rc=0 且目录随即改变），不需要 ⌘⇧G 表单。
public enum SidebarSelector {
    /// 同名多行时的候选：名称 + 已解析出的路径（可能为 nil）。
    public struct Candidate: Equatable, Sendable {
        public let label: String
        public let path: String?

        public init(label: String, path: String?) {
            self.label = label
            self.path = path
        }
    }

    public struct Selection: Equatable {
        public let selected: Bool
        public let label: String?
        public let reason: String
        /// 同名多行时由调用方逐行试探；命中即停，全部失败才回退表单。
        public let candidates: [Candidate]

        public init(selected: Bool, label: String?, reason: String,
                    candidates: [Candidate] = []) {
            self.selected = selected
            self.label = label
            self.reason = reason
            self.candidates = candidates
        }
    }

    /// 只探查侧边栏是否就绪（不选行）：面板窗口/outline 未建好时返回 `.notReady`，
    /// outline 存在但没有行时返回 `.noRows`。用于跳转前的短轮询，避免误回退表单。
    public static func rowsProbe(panel: PanelInfo) -> SidebarProbe {
        guard let window = panelWindow(for: panel) else { return .notReady }
        guard let outline = findOutline(in: window, depth: 0, budget: 60) else { return .notReady }
        let rows = rowElements(in: outline)
        guard !rows.isEmpty else { return .noRows }
        return .rows(rows.map { row in
            PanelSidebarEntry(name: firstStaticTextValue(in: row) ?? "",
                              path: nil,
                              selectable: AXSupport.isSettable(kAXSelectedAttribute as String, row))
        })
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

    /// 在面板侧边栏里选中目标行。
    ///
    /// 行的真实目录优先从 `AXURL` / `AXHelp` / 描述解析；解析不到时才退回名称匹配，
    /// 且必须由调用方用 `panelDirAfter` 复核。`AXSelected` 不可写的行一律跳过。
    public static func selectRow(matching names: [String],
                                 panel: PanelInfo,
                                 target: String?) -> Selection {
        guard let window = panelWindow(for: panel) else {
            return Selection(selected: false, label: nil, reason: "formFallback/noPanelWindow")
        }
        guard let outline = findOutline(in: window, depth: 0, budget: 60) else {
            return Selection(selected: false, label: nil, reason: "formFallback/noSidebar")
        }
        let rows = rowElements(in: outline).compactMap { row -> SidebarRow? in
            guard AXSupport.string(row, kAXRoleAttribute as String) == "AXRow",
                  let label = firstStaticTextValue(in: row) else { return nil }
            return SidebarRow(element: row, label: label,
                              selectable: AXSupport.isSettable(kAXSelectedAttribute as String, row))
        }
        guard !rows.isEmpty else {
            return Selection(selected: false, label: nil, reason: "formFallback/notListed")
        }

        let foldedNames = Set(names.map { $0.lowercased() })
        let nameMatches = rows.filter { foldedNames.contains($0.label.lowercased()) }
        // 只给名称命中的行解析路径，避免为整棵树做 AX 读取。
        let resolvedRows = nameMatches.map { row in
            (row: row, path: resolvePath(of: row.element))
        }
        // 可逐行试探的候选：路径已知的排前面，名称匹配行全部纳入。
        let candidates = resolvedRows.filter(\.row.selectable).map { hit in
            Candidate(label: hit.row.label, path: hit.path)
        }

        if let target {
            let entries = resolvedRows.map { hit in
                PanelSidebarEntry(name: hit.row.label, path: hit.path, selectable: hit.row.selectable)
            }
            let decision = ZeroFormCoverage.decide(entries: entries, target: target,
                                                   candidateNames: names)
            if decision.usesZeroForm {
                if let hit = resolvedRows.first(where: { hit in
                    hit.row.selectable && (hit.path.map { PathCanonical.isSame($0, target) } ?? false)
                }) {
                    return select(hit.row, reason: decision.reasonText, candidates: candidates)
                }
                // 只有名称可依据：选唯一的那个可写行，结果仍由调用方复核 panelDir。
                if nameMatches.count == 1, let only = nameMatches.first, only.selectable {
                    return select(only, reason: decision.reasonText, candidates: candidates)
                }
                // 同名多行：先选第一行，调用方按 candidates 逐行试探。
                if let first = nameMatches.first(where: \.selectable) {
                    return select(first, reason: decision.reasonText, candidates: candidates)
                }
                return Selection(selected: false, label: nil, reason: "formFallback/ambiguousName")
            }
            // 名称没命中（本地化名、label 与路径末段不同）：整棵树按 AXURL 找真实目录。
            // 按 SidebarScanBudget 收口：AX 读取按行计费。
            let started = CFAbsoluteTimeGetCurrent()
            for (index, row) in rows.enumerated() {
                let withinBudget = {
                    SidebarScanBudget.allows(row: index,
                                             elapsedMs: (CFAbsoluteTimeGetCurrent() - started) * 1000)
                }
                guard withinBudget() else {
                    return Selection(selected: false, label: nil, reason: "formFallback/scanBudget")
                }
                guard row.selectable, let path = resolvePath(of: row.element, allows: withinBudget),
                      PathCanonical.isSame(path, target) else { continue }
                return select(row, reason: "zeroForm/pathMatch(AXURL)",
                              candidates: [Candidate(label: row.label, path: target)])
            }
            return Selection(selected: false, label: nil, reason: decision.reasonText)
        }

        guard nameMatches.count == 1, let only = nameMatches.first, only.selectable else {
            return Selection(selected: false, label: nil,
                             reason: nameMatches.isEmpty ? "formFallback/notListed"
                                 : "formFallback/ambiguousName")
        }
        return select(only, reason: "zeroForm/uniqueNameUnverified", candidates: candidates)
    }

    /// 按候选（名称 + 可选路径）重新定位并选中一行；用于同名多行逐行试探。
    public static func selectCandidate(_ candidate: Candidate, panel: PanelInfo) -> Selection {
        guard let window = panelWindow(for: panel) else {
            return Selection(selected: false, label: nil, reason: "formFallback/noPanelWindow")
        }
        guard let outline = findOutline(in: window, depth: 0, budget: 60) else {
            return Selection(selected: false, label: nil, reason: "formFallback/noSidebar")
        }
        let rows = rowElements(in: outline).compactMap { row -> SidebarRow? in
            guard AXSupport.string(row, kAXRoleAttribute as String) == "AXRow",
                  let label = firstStaticTextValue(in: row),
                  label.lowercased() == candidate.label.lowercased() else { return nil }
            return SidebarRow(element: row, label: label,
                              selectable: AXSupport.isSettable(kAXSelectedAttribute as String, row))
        }
        let matches = candidate.path.map { path in
            rows.filter { row in
                row.selectable && (resolvePath(of: row.element).map { PathCanonical.isSame($0, path) } ?? false)
            }
        } ?? rows
        guard let chosen = matches.first(where: \.selectable) else {
            return Selection(selected: false, label: candidate.label, reason: "formFallback/notSelectable")
        }
        return select(chosen, reason: "zeroForm/uniqueNameUnverified", candidates: [candidate])
    }

    private static func rowElements(in outline: AXUIElement) -> [AXUIElement] {
        AXSupport.children(outline).filter {
            AXSupport.string($0, kAXRoleAttribute as String) == "AXRow"
        }
    }

    private struct SidebarRow {
        let element: AXUIElement
        let label: String
        let selectable: Bool
    }

    private static func select(_ row: SidebarRow, reason: String,
                               candidates: [Candidate] = []) -> Selection {
        guard row.selectable else {
            return Selection(selected: false, label: row.label, reason: "formFallback/notSelectable")
        }
        let rc = AXUIElementSetAttributeValue(row.element, kAXSelectedAttribute as CFString,
                                              kCFBooleanTrue).rawValue
        return Selection(selected: rc == 0, label: row.label, reason: reason,
                         candidates: candidates)
    }


    private static func resolvePath(of row: AXUIElement,
                                    allows: () -> Bool = { true }) -> String? {
        var nodes: [AXUIElement] = [row]
        for child in AXSupport.children(row) {
            nodes.append(child)
            nodes.append(contentsOf: AXSupport.children(child).prefix(6))
        }
        return SidebarScanBudget.firstPath(in: nodes, allows: allows) { node in
            if let url = AXSupport.urlString(node, kAXURLAttribute as String),
               !url.contains(".file/id="), url.hasPrefix("/") {
                return url
            }
            for attribute in [kAXDescriptionAttribute as String, kAXHelpAttribute as String] {
                if let text = AXSupport.string(node, attribute), text.hasPrefix("/") {
                    return text
                }
            }
            return nil
        }
    }

    private static func panelWindow(for panel: PanelInfo) -> AXUIElement? {
        // 统一复用 PanelPathReader.window(for:)：兼容 AXSheet Save 面板且不会盲目回退到宿主主窗口。
        PanelPathReader.window(for: panel)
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
