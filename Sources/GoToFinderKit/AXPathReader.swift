import Foundation
import ApplicationServices
import AppKit

/// 从 AX 元素里读到的一个“可能是当前目录”的候选值。
/// Finder 窗口、Open/Save 面板都用同一套读取逻辑。
public struct AXPathCandidate: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case document
        case url
        case pathField
        case pathBar
        case title
        /// 由“当前文件夹里某一项”的 URL 反推父目录（Finder 不暴露 AXDocument 时的主回退）。
        case itemParent
    }

    public let kind: Kind
    /// 来源标签，直接写进日志，方便判断哪条通路生效。
    public let source: String
    public let raw: String

    public init(kind: Kind, source: String, raw: String) {
        self.kind = kind
        self.source = source
        self.raw = raw
    }
}

/// 把候选值规范化成绝对路径，并按“先 AXDocument、再路径栏、最后标题”的顺序验证。
/// 纯函数，文件系统检查由调用方注入，便于单测。
public enum AXPathResolver {
    public static func resolve(_ candidates: [AXPathCandidate],
                               homeDirectory: String = NSHomeDirectory(),
                               isDirectory: (String) -> Bool = PathKey.isExistingDirectory)
        -> (path: String, source: String)? {
        for candidate in candidates {
            for path in variants(for: candidate, homeDirectory: homeDirectory) {
                if isDirectory(path) {
                    return (path, candidate.source)
                }
            }
        }
        return nil
    }

    public static func variants(for candidate: AXPathCandidate,
                                homeDirectory: String) -> [String] {
        var result: [String] = []

        switch candidate.kind {
        case .document, .url, .itemParent:
            if let path = absolute(candidate.raw, homeDirectory: homeDirectory) {
                result.append(path)
            }

        case .pathField:
            if let path = absolute(candidate.raw, homeDirectory: homeDirectory) {
                result.append(path)
            } else {
                // AXPathField 有时只给相对片段，例如 "Users/demo/Documents"。
                let raw = trimmed(candidate.raw)
                if raw.contains("/") {
                    result.append(PathKey.standardized("/" + raw))
                    result.append(PathKey.standardized("/Volumes/" + raw))
                }
            }

        case .pathBar:
            if let path = absolute(candidate.raw, homeDirectory: homeDirectory) {
                result.append(path)
            } else {
                // 路径栏按钮拼接后没有前导斜杠；第一段通常是卷名，第二个候选会去掉它。
                let raw = trimmed(candidate.raw)
                if !raw.isEmpty {
                    result.append(PathKey.standardized("/" + raw))
                    result.append(PathKey.standardized("/Volumes/" + raw))
                }
            }

        case .title:
            if let path = absolute(candidate.raw, homeDirectory: homeDirectory) {
                result.append(path)
            } else {
                // Finder 标题只给文件夹显示名时，先按 home 下的同名目录展开。
                let raw = trimmed(candidate.raw)
                if !raw.isEmpty {
                    result.append(PathKey.standardized(homeDirectory + "/" + raw))
                }
            }
        }

        var seen = Set<String>()
        return result.filter { seen.insert($0).inserted }
    }

    private static func absolute(_ raw: String, homeDirectory: String) -> String? {
        var value = trimmed(raw)
        guard !value.isEmpty else { return nil }

        if value.hasPrefix("file://") {
            guard let url = URL(string: value), url.isFileURL else { return nil }
            value = url.path
        }
        if value.hasPrefix("~") {
            value = homeDirectory + String(value.dropFirst())
        }
        guard value.hasPrefix("/") else { return nil }
        return PathKey.standardized(value)
    }

    private static func trimmed(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
}

/// 读取一个窗口（Finder 窗口或文件面板）里所有可用的路径候选。
public enum AXPathReader {
    /// Finder 的列视图把文件列表放在 window(0)→split→browser→scroll→list→group→textfield 的深层，
    /// 7 层会在读到列表项之前被截断，因此放宽到 14 层。
    public static let maxDepth = 14
    public static let nodeBudget = 1200

    /// `shallowestParentFirst`：文件面板的列表/图标视图只显示一个目录，更深的父目录来自
    /// 合并进来的应用或展开的子目录。访达窗口保持默认的“最深优先”。
    public static func candidates(in window: AXUIElement,
                                  shallowestParentFirst: Bool = false) -> [AXPathCandidate] {
        var result: [AXPathCandidate] = []
        var seen = Set<String>()
        var budget = nodeBudget

        func add(_ candidate: AXPathCandidate) {
            let raw = candidate.raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let key = "\(candidate.kind.rawValue)|\(raw)"
            guard seen.insert(key).inserted else { return }
            result.append(AXPathCandidate(kind: candidate.kind, source: candidate.source, raw: raw))
        }

        for (attribute, kind, source) in [
            (kAXDocumentAttribute as String, AXPathCandidate.Kind.document, "AXDocument"),
            (kAXURLAttribute as String, AXPathCandidate.Kind.url, "AXURL"),
        ] {
            let raw = attribute == kAXURLAttribute as String
                ? AXSupport.urlString(window, attribute)
                : AXSupport.string(window, attribute)
            if let raw {
                add(AXPathCandidate(kind: kind, source: source, raw: raw))
            }
        }

        // Finder 不暴露窗口级 AXDocument 时，用当前文件夹里任意一项的 URL 反推父目录。
        // 多栏视图下各栏会给出不同祖先目录，取层数最深的 3 个作为候选。
        var itemParents: [String] = []
        walk(window, depth: 0, budget: &budget, add: add, itemParents: &itemParents)
        for parent in orderedItemParents(itemParents,
                                         shallowestFirst: shallowestParentFirst).prefix(3) {
            add(AXPathCandidate(kind: .itemParent, source: "itemURL.parent", raw: parent))
        }

        // 标题放最后：它只能提供显示名，展开成绝对路径的可靠性最低。
        if let title = AXSupport.string(window, kAXTitleAttribute as String) {
            add(AXPathCandidate(kind: .title, source: "AXTitle", raw: title))
        }
        return result
    }

    /// 去重后按层级排序；同一层级里出现次数多的在前。
    public static func orderedItemParents(_ paths: [String], shallowestFirst: Bool) -> [String] {
        let counts = Dictionary(paths.map { ($0, 1) }, uniquingKeysWith: +)
        func depth(_ path: String) -> Int { path.split(separator: "/").count }
        return counts.keys.sorted { a, b in
            if depth(a) != depth(b) { return shallowestFirst == (depth(a) < depth(b)) }
            if counts[a] != counts[b] { return counts[a, default: 0] > counts[b, default: 0] }
            return a < b
        }
    }

    private static func walk(_ element: AXUIElement, depth: Int, budget: inout Int,
                             add: (AXPathCandidate) -> Void, itemParents: inout [String],
                             insideSheet: Bool = false) {
        guard depth <= maxDepth, budget > 0 else { return }
        budget -= 1

        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        let subrole = AXSupport.string(element, kAXSubroleAttribute as String) ?? ""
        let identifier = AXSupport.string(element, kAXIdentifierAttribute as String) ?? ""
        let title = AXSupport.string(element, kAXTitleAttribute as String) ?? ""
        // Go to Folder 表单里的 PathTextField 值是“用户输入的目标路径”，不是面板当前目录。
        // 若把它当候选，跳转失败时会把“输入框里的字”误读成面板目录（假成功）。
        // macOS 15.8 上表单并不以 AXSheet 暴露，所以必须按 identifier/title 单独排除。
        let inSheet = insideSheet || role == "AXSheet"
        let loweredIdentifier = identifier.lowercased()
        let loweredTitle = title.lowercased()
        let isGoToFolderField = loweredIdentifier.contains("pathtextfield")
            || loweredTitle.contains("go to folder") || loweredTitle.contains("前往")

        for (attribute, kind, source) in [
            (kAXDocumentAttribute as String, AXPathCandidate.Kind.document, "AXDocument.child"),
        ] {
            if let raw = AXSupport.string(element, attribute) {
                add(AXPathCandidate(kind: kind, source: source, raw: raw))
            }
        }

        // Finder 文件列表项的 AXURL 是 file:///.file/id=... 的“文件引用 URL”。
        // 带 AXFilename 的元素是列表项：不能用它当“当前目录”，只能反推父目录；
        // 其它元素上的 AXURL 仍然可以直接当目录候选。
        if let path = AXSupport.urlString(element, kAXURLAttribute as String) {
            if AXSupport.string(element, kAXFilenameAttribute as String) != nil {
                if let parent = itemParent(ofPath: path) {
                    itemParents.append(parent)
                }
            } else if path.hasPrefix("/") {
                add(AXPathCandidate(kind: .url, source: "AXURL.child", raw: path))
            }
        }

        let isPathField = subrole == "AXPathField"
            || loweredIdentifier.contains("pathfield")
            || (role == "AXTextField" && loweredIdentifier.contains("path"))
        if !inSheet, !isGoToFolderField, isPathField,
           let value = AXSupport.string(element, kAXValueAttribute as String) {
            add(AXPathCandidate(kind: .pathField, source: "AXPathField.value", raw: value))
        } else if !inSheet, !isGoToFolderField, role == "AXTextField",
                  let value = AXSupport.string(element, kAXValueAttribute as String),
                  value.hasPrefix("/") || value.hasPrefix("~") {
            add(AXPathCandidate(kind: .pathField, source: "AXTextField.value", raw: value))
        }

        // Finder 底部路径栏：元素本身没有可靠路径属性时，用分段按钮标题拼出候选。
        let isPathBar = role.lowercased().contains("pathbar")
            || identifier.lowercased().contains("pathbar")
        if isPathBar {
            let titles = AXSupport.buttonTitles(in: element)
            if titles.count >= 2 {
                add(AXPathCandidate(kind: .pathBar, source: "pathBar.full",
                                    raw: titles.joined(separator: "/")))
                add(AXPathCandidate(kind: .pathBar, source: "pathBar.dropVolume",
                                    raw: titles.dropFirst().joined(separator: "/")))
            }
        }

        for child in AXSupport.children(element) {
            walk(child, depth: depth + 1, budget: &budget, add: add, itemParents: &itemParents,
                 insideSheet: inSheet)
        }
    }

    private static func itemParent(ofPath path: String) -> String? {
        guard !path.isEmpty, path.hasPrefix("/"), !path.hasPrefix("/.file/") else { return nil }
        let parent = PathKey.standardized((path as NSString).deletingLastPathComponent)
        guard !parent.isEmpty, parent != path else { return nil }
        return parent
    }
}

/// 给定一个已识别面板的 pid / identifier，读它当前所在的目录。
public enum PanelPathReader {
    /// 面板窗口元素缓存：同一面板在“出现 → 读目录 → 跳转复核”之间不再重复遍历 AXWindows。
    private static let cacheLock = NSLock()
    private static var windowCache: [String: AXUIElement] = [:]

    private static func cacheKey(_ panel: PanelInfo) -> String {
        "\(panel.pid)-\(panel.identifier ?? panel.title)"
    }

    public static func invalidate(_ panel: PanelInfo) {
        cacheLock.lock()
        windowCache.removeValue(forKey: cacheKey(panel))
        cacheLock.unlock()
    }

    /// 面板识别时已经拿到了窗口元素：直接预热缓存，后续读目录不再遍历 AXWindows。
    public static func prime(_ panel: PanelInfo, window: AXUIElement) {
        cacheLock.lock()
        if windowCache.count >= 64 { windowCache.removeAll() }
        windowCache[cacheKey(panel)] = window
        cacheLock.unlock()
    }

    /// 面板窗口：先按 identifier/title 精确匹配，再按 frame 交集兜底。命中缓存时跳过 AXWindows 遍历。
    public static func window(for panel: PanelInfo) -> AXUIElement? {
        let key = cacheKey(panel)
        cacheLock.lock()
        let cached = windowCache[key]
        cacheLock.unlock()
        if let cached, AXSupport.isAlive(cached) { return cached }
        if cached != nil {
            cacheLock.lock(); windowCache.removeValue(forKey: key); cacheLock.unlock()
        }

        var elements = AXSupport.windows(of: panel.pid)
        // NSSavePanel 常以 AXSheet / AXDialog 挂在宿主窗口下，不会出现在 AXWindows 顶层列表。
        for window in elements {
            for child in AXSupport.children(window) {
                let role = AXSupport.string(child, kAXRoleAttribute as String) ?? ""
                if role == "AXSheet" || role == "AXDialog" {
                    elements.append(child)
                }
            }
        }
        let candidates = elements.map { element in
            PanelWindowCandidate(
                role: AXSupport.string(element, kAXRoleAttribute as String) ?? "",
                identifier: AXSupport.string(element, kAXIdentifierAttribute as String) ?? "",
                title: AXSupport.string(element, kAXTitleAttribute as String) ?? "",
                frame: AXSupport.frame(of: element)
            )
        }
        let found = PanelWindowMatcher.matchIndex(in: candidates,
                                                  identifier: panel.identifier,
                                                  title: panel.title,
                                                  frame: panel.frame)
            .map { elements[$0] }
        if let found {
            cacheLock.lock()
            if windowCache.count >= 64 { windowCache.removeAll() }
            windowCache[key] = found
            cacheLock.unlock()
        }
        return found
    }

    public static func currentDirectory(for panel: PanelInfo,
                                        isDirectory: (String) -> Bool = PathKey.isExistingDirectory)
        -> (path: String, source: String)? {
        guard let window = window(for: panel) else { return nil }
        // 分栏视图按各栏的选中项判定；通用遍历从列表项反推父目录，对它会读错。
        let columns = ColumnViewReader.columns(in: window)
        if let columns,
           let path = ColumnViewDirectory.resolve(columns: columns,
                                                  isFolder: ColumnViewDirectory.isBrowsableFolder),
           isDirectory(path) {
            return (path, "columnView")
        }
        let candidates = AXPathReader.candidates(in: window, shallowestParentFirst: columns == nil)
        return AXPathResolver.resolve(candidates, isDirectory: isDirectory)
    }

    /// 浮层“当前目录”的取值：面板真实目录优先；只有读不到（典型是 Save 面板只给位置显示名）
    /// 才退回调用方给的兜底目录。以前直接用 Finder 目录冒充面板目录，会显示成跳转目标。
    public static func currentDirectory(for panel: PanelInfo, fallback: String?) -> String? {
        currentDirectory(for: panel)?.path ?? fallback
    }

    /// NSSavePanel 的“位置:”下拉只暴露显示名（如 "B"），拿不到完整路径。
    /// 跳转后用它和目标的最后一段做同名比对，至少能证明目录确实变了。
    public static func directoryLabel(for panel: PanelInfo) -> String? {
        guard panel.kind == .save, let window = window(for: panel) else { return nil }
        var budget = 160
        return wherePopupValue(in: window, budget: &budget)
    }

    private static func wherePopupValue(in element: AXUIElement, budget: inout Int) -> String? {
        guard budget > 0 else { return nil }
        budget -= 1
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        if role == "AXPopUpButton" {
            let identifier = (AXSupport.string(element, kAXIdentifierAttribute as String) ?? "").lowercased()
            let title = (AXSupport.string(element, kAXTitleAttribute as String) ?? "").lowercased()
            if identifier.contains("where") || title.contains("位置") || title.contains("where") {
                return AXSupport.string(element, kAXValueAttribute as String)
            }
        }
        for child in AXSupport.children(element) {
            if let value = wherePopupValue(in: child, budget: &budget) { return value }
        }
        return nil
    }
}

/// Go to Folder 表单是否还挂在面板上。
public enum GoToFolderForm {
    public static func isPresent(in panel: PanelInfo) -> Bool {
        if let window = PanelPathReader.window(for: panel) {
            // 保存面板本身就是 AXSheet；不能把它自己当成“Go to Folder 表单”。
            let rootRole = AXSupport.string(window, kAXRoleAttribute as String) ?? ""
            if rootRole != "AXSheet" && rootRole != "AXDialog" {
                var budget = 120
                if AXSupport.containsRole("AXSheet", in: window, budget: &budget) { return true }
            }
        }
        // macOS 15.8 实测：Go to Folder 不以 AXSheet 暴露（`--probe-panel-writes` 打不出 sheet），
        // 但焦点会落在它的 PathTextField 上；面板自己的搜索框 identifier 是 Search，不冲突。
        guard let focused = AXSystemBridge().focusedField() else { return false }
        let identifier = (focused.identifier ?? "").lowercased()
        let title = (focused.title ?? "").lowercased()
        return identifier.contains("pathtextfield") || identifier.contains("pathfield")
            || title.contains("go to folder") || title.contains("前往")
    }
}
