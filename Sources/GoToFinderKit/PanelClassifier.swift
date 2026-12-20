import Foundation

/// 只依赖属性的纯分类器，便于单元测试（不触碰 AX）。
public struct PanelAttributes: Sendable {
    public let identifier: String?
    public let title: String
    public let subrole: String?
    public let buttonTitles: [String]

    public init(identifier: String?, title: String, subrole: String?, buttonTitles: [String]) {
        self.identifier = identifier
        self.title = title
        self.subrole = subrole
        self.buttonTitles = buttonTitles
    }
}

public enum PanelClassifier {
    private static let openWords = ["open", "打开", "開啟", "选择", "選擇", "choose", "select"]
    private static let saveWords = ["save", "save as", "存储", "储存", "儲存", "另存为", "另存為", "导出", "匯出", "export"]
    private static let cancelWords = ["cancel", "取消"]

    /// 前置粗筛：词表与 `classify` 保持单一来源；无标题 `AXSheet` 也必须放行以走“取消+打开/存储”兜底。
    public static func maybePanel(identifier: String?, title: String, role: String) -> Bool {
        if let id = identifier?.lowercased(),
           id.contains("open-panel") || id.contains("save-panel") {
            return true
        }
        if role == "AXSheet" {
            return true
        }
        let lowerTitle = title.lowercased()
        if openWords.contains(where: { lowerTitle.contains($0) }) { return true }
        if saveWords.contains(where: { lowerTitle.contains($0) }) { return true }
        return false
    }

    /// 返回 nil 表示不是文件对话框。
    public static func classify(_ a: PanelAttributes) -> PanelKind? {
        if let id = a.identifier?.lowercased() {
            if id.contains("save-panel") { return .save }
            if id.contains("open-panel") {
                return a.buttonTitles.contains(where: isFolderOnly) ? .folderPicker : .open
            }
        }
        let title = a.title.lowercased()
        let hasCancel = a.buttonTitles.contains { t in
            cancelWords.contains { t.lowercased().contains($0) }
        }
        let hasOpen = a.buttonTitles.contains { t in
            openWords.contains { t.lowercased() == $0 || t.lowercased().contains($0) }
        }
        let hasSave = a.buttonTitles.contains { t in
            saveWords.contains { t.lowercased() == $0 || t.lowercased().contains($0) }
        }
        if title.contains("save") || saveWords.contains(where: { title == $0 || title.contains($0) }) {
            if hasCancel || hasSave { return .save }
        }
        if title.contains("open") || openWords.contains(where: { title == $0 || title.contains($0) }) {
            if hasCancel || hasOpen { return .open }
        }
        // Sheet 形态的面板即使标题不可读，也要求“取消 + 打开/存储”成对出现
        if a.subrole == "AXSheet", hasCancel, hasOpen || hasSave {
            return hasSave ? .save : .open
        }
        return nil
    }

    private static func isFolderOnly(_ button: String) -> Bool {
        let b = button.lowercased()
        return b.contains("choose") || b.contains("folder") || b.contains("选择文件夹")
    }
}

/// 用于在 `AXWindow` 与 `AXSheet`/`AXDialog` 候选列表中精确匹配目标文件对话框的纯值描述符。
public struct PanelWindowCandidate: Equatable, Sendable {
    public let role: String
    public let identifier: String
    public let title: String
    public let frame: CGRect?

    public init(role: String, identifier: String, title: String, frame: CGRect?) {
        self.role = role
        self.identifier = identifier
        self.title = title
        self.frame = frame
    }
}

public enum PanelWindowMatcher {
    /// 先按 identifier + title 精确匹配（优先 AXSheet），再按 frame 交集兜底；
    /// 找不到时返回 nil，绝不盲目回退到宿主文档主窗口。
    public static func matchIndex(in candidates: [PanelWindowCandidate],
                                  identifier: String?,
                                  title: String,
                                  frame: CGRect) -> Int? {
        let expectedID = identifier ?? ""
        if !expectedID.isEmpty,
           let exact = candidates.firstIndex(where: {
               $0.identifier == expectedID && ($0.title == title || title.isEmpty)
           }) {
            return exact
        }
        if let exactWithTitle = candidates.firstIndex(where: {
            $0.identifier == expectedID && !title.isEmpty && $0.title == title
        }) {
            return exactWithTitle
        }
        guard frame.width > 0, frame.height > 0 else { return nil }
        let targetArea = max(frame.width * frame.height, 1)
        var bestIndex: Int?
        var bestScore: CGFloat = 0.5
        for (index, candidate) in candidates.enumerated() {
            guard let candidateFrame = candidate.frame, candidateFrame.width > 0, candidateFrame.height > 0 else { continue }
            let intersection = candidateFrame.intersection(frame)
            guard !intersection.isNull else { continue }
            let interArea = intersection.width * intersection.height
            let unionArea = candidateFrame.width * candidateFrame.height + targetArea - interArea
            let iou = interArea / max(unionArea, 1)
            if iou > bestScore {
                bestScore = iou
                bestIndex = index
            }
        }
        return bestIndex
    }
}
