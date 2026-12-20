import Foundation

/// 从剪贴板文本/文件 URL 中识别可跳转的绝对路径。
/// 只做纯文本解析；路径是否存在、是文件还是目录由 App 层用 FileManager 判断。
public enum ClipboardPath {
    /// 解析剪贴板文本：逐行取第一个有效路径。
    /// 支持绝对路径、`~/` 展开、`file://` URL（含百分号编码）、首尾引号与空白。
    public static func parse(text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            if let path = parseLine(String(line)) { return path }
        }
        return nil
    }

    /// 文件 → 所在文件夹；文件夹 → 自身。URL 标准化会去掉多余的 `//` 与末尾 `/`。
    public static func directory(for path: String, isDirectory: Bool) -> String {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        return isDirectory ? url.path : url.deletingLastPathComponent().path
    }

    private static func parseLine(_ raw: String) -> String? {
        let quotes: Set<Character> = ["\"", "'", "`"]
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = line.first, quotes.contains(first) { line.removeFirst() }
        while let last = line.last, quotes.contains(last) { line.removeLast() }
        line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }

        if line.lowercased().hasPrefix("file:") {
            guard let url = URL(string: line),
                  url.isFileURL,
                  url.host?.isEmpty ?? true,
                  url.path.hasPrefix("/") else { return nil }
            return url.path
        }
        // 其它 scheme（http/https/mailto…）不是本地路径。
        if let scheme = URL(string: line)?.scheme, !scheme.isEmpty { return nil }

        if line == "~" || line.hasPrefix("~/") {
            line = (line as NSString).expandingTildeInPath
        }
        return line.hasPrefix("/") ? line : nil
    }
}

/// “同一份剪贴板内容只询问一次”的状态机：弹窗期间不重入，
/// 询问结束后（无论跳转还是取消）记住 changeCount，直到剪贴板再次变化。
public struct ClipboardPathPromptPolicy {
    private var handledChangeCount: Int?
    private var prompting = false

    public init() {}

    public mutating func shouldPrompt(changeCount: Int) -> Bool {
        !prompting && handledChangeCount != changeCount
    }

    public mutating func beginPrompt() {
        prompting = true
    }

    public mutating func endPrompt(changeCount: Int) {
        prompting = false
        handledChangeCount = changeCount
    }
}
