import Foundation
import ApplicationServices

/// 分栏视图里的一栏。
public struct PanelColumn: Equatable, Sendable {
    public let itemPaths: [String]
    public let selectedPaths: [String]

    public init(itemPaths: [String], selectedPaths: [String]) {
        self.itemPaths = itemPaths
        self.selectedPaths = selectedPaths
    }
}

/// 分栏视图的当前目录由“哪一栏选中了什么”决定。按列表项反推父目录在两种情况下会读错：
/// 选中的空文件夹没有任何项（读成上一级）；`/Applications` 里混着别处的应用（读成系统卷目录）。
public enum ColumnViewDirectory {
    /// `columns` 从左到右。只有最左栏的 `itemPaths` 会被用到。
    public static func resolve(columns: [PanelColumn], isFolder: (String) -> Bool) -> String? {
        let deepest = columns.lastIndex { !$0.selectedPaths.isEmpty }
        if let deepest, columns[deepest].selectedPaths.count == 1,
           isFolder(columns[deepest].selectedPaths[0]) {
            return columns[deepest].selectedPaths[0]
        }
        // 选中的是文件（或多选）：当前目录是这一栏所在的文件夹，即左边那栏选中的项。
        if let deepest, deepest > 0, let container = columns[deepest - 1].selectedPaths.first {
            return container
        }
        // 最左栏没有左邻：由它的项反推。合并进来的系统应用层级更深，所以取最浅的父目录。
        let parents = (columns.first?.itemPaths ?? []).map { ($0 as NSString).deletingLastPathComponent }
        return AXPathReader.orderedItemParents(parents, shallowestFirst: true).first
    }

    /// App 等包在面板里按文件对待；替身链接按它指向的目标判断。
    public static func isBrowsableFolder(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }
}

/// 从面板窗口里读出分栏视图各栏；不是分栏视图时返回 nil。
enum ColumnViewReader {
    /// 最左栏只抽样这么多项来确定它的目录，避免大目录逐项读取。
    private static let rootSampleSize = 40

    static func columns(in window: AXUIElement) -> [PanelColumn]? {
        var budget = 80
        guard let browser = browser(in: window, depth: 0, budget: &budget) else { return nil }
        var lists: [AXUIElement] = []
        var listBudget = 200
        collectLists(in: browser, depth: 0, budget: &listBudget, into: &lists)
        return lists.enumerated().map { index, list in
            let items = index == 0 ? AXSupport.children(list).prefix(rootSampleSize).compactMap(path(of:)) : []
            let selected = (AXSupport.copyValue(list, kAXSelectedChildrenAttribute as String)
                            as? [AXUIElement]) ?? []
            return PanelColumn(itemPaths: items, selectedPaths: selected.compactMap(path(of:)))
        }
    }

    private static func browser(in element: AXUIElement, depth: Int, budget: inout Int) -> AXUIElement? {
        guard depth <= 6, budget > 0 else { return nil }
        budget -= 1
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        if role == "AXBrowser" { return element }
        // 侧边栏和列表视图都是 AXOutline，里面不会有分栏浏览器，且行数很多。
        if role == "AXOutline" { return nil }
        for child in AXSupport.children(element) {
            if let found = browser(in: child, depth: depth + 1, budget: &budget) { return found }
        }
        return nil
    }

    private static func collectLists(in element: AXUIElement, depth: Int, budget: inout Int,
                                     into lists: inout [AXUIElement]) {
        guard depth <= 4, budget > 0 else { return }
        budget -= 1
        if AXSupport.string(element, kAXRoleAttribute as String) == "AXList" {
            lists.append(element)
            return
        }
        for child in AXSupport.children(element) {
            collectLists(in: child, depth: depth + 1, budget: &budget, into: &lists)
        }
    }

    private static func path(of item: AXUIElement) -> String? {
        if let path = AXSupport.urlString(item, kAXURLAttribute as String) { return path }
        return AXSupport.children(item).lazy
            .compactMap { AXSupport.urlString($0, kAXURLAttribute as String) }
            .first
    }
}
