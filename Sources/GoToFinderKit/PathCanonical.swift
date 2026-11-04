import Foundation

/// 路径比较口径：侧边栏行给出的路径可能来自 AXURL，
/// 也可能只是用户口头/输入的名称。比较前必须统一展开 `~`、补全裸卷名、
/// 解析符号链接（`/tmp` → `/private/tmp`）、去掉尾斜杠并忽略大小写。
public enum PathCanonical {
    public static func canonical(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var path = (trimmed as NSString).expandingTildeInPath
        // 裸卷名（如 `MacApps`）等价于 `/Volumes/MacApps`。
        if !path.hasPrefix("/") { path = "/Volumes/" + path }
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        var result = url.path
        if result.count > 1 && result.hasSuffix("/") { result.removeLast() }
        return result.lowercased()
    }

    public static func isSame(_ lhs: String, _ rhs: String) -> Bool {
        let a = canonical(lhs)
        return !a.isEmpty && a == canonical(rhs)
    }
}
