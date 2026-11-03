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
    private static let openWords = ["open", "打开", "開啟", "选择", "choose", "select"]
    private static let saveWords = ["save", "save as", "存储", "储存", "另存为", "另存為", "导出", "匯出", "export"]
    private static let cancelWords = ["cancel", "取消"]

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
