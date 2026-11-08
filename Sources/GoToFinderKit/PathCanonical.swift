import Foundation

/// 路径比较口径：侧边栏行给出的路径可能来自 AXURL，
/// 也可能只是用户口头/输入的名称。比较前必须统一展开 `~`、补全裸卷名、
/// 解析符号链接（`/tmp` → `/private/tmp`）、去掉尾斜杠。
/// 大小写只在大小写不敏感的卷上忽略；敏感卷必须逐字符比较，
/// 否则 `panelDirAfter == target` 的复核会给出错误的“成功”。
public enum PathCanonical {
    public static func canonical(_ raw: String,
                                 caseSensitivity: PathCaseSensitivity = .volume) -> String {
        let result = canonicalPreservingCase(raw)
        guard !result.isEmpty else { return "" }
        return caseSensitivity.isCaseSensitive(at: result) ? result : result.lowercased()
    }

    public static func isSame(_ lhs: String, _ rhs: String,
                              caseSensitivity: PathCaseSensitivity = .volume) -> Bool {
        let a = canonicalPreservingCase(lhs)
        guard !a.isEmpty else { return false }
        let b = canonicalPreservingCase(rhs)
        guard !b.isEmpty else { return false }
        let sensitive = caseSensitivity.isCaseSensitive(at: a)
            || caseSensitivity.isCaseSensitive(at: b)
        return sensitive ? a == b : a.lowercased() == b.lowercased()
    }

    /// 归一化但不动大小写，供上层决定是否折叠。
    private static func canonicalPreservingCase(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var path = (trimmed as NSString).expandingTildeInPath
        // 裸卷名（如 `MacApps`）等价于 `/Volumes/MacApps`。
        if !path.hasPrefix("/") { path = "/Volumes/" + path }
        var result = resolvingSymlinksPreservingCase((path as NSString).standardizingPath)
        if result.count > 1 && result.hasSuffix("/") { result.removeLast() }
        return result
    }

    /// 逐段解析符号链接（`/tmp` → `/private/tmp`），但不让系统把大小写改成磁盘上的真实大小写。
    /// `URL.resolvingSymlinksInPath()` 在大小写不敏感的卷上会把路径折成实际大小写，
    /// 那样大小写敏感的注入分支就永远测不出来。
    private static func resolvingSymlinksPreservingCase(_ path: String) -> String {
        var resolved = "/"
        var pending = path.split(separator: "/").map(String.init)
        var hops = 0

        while !pending.isEmpty {
            let component = pending.removeFirst()
            if component == "." { continue }
            if component == ".." {
                resolved = (resolved as NSString).deletingLastPathComponent
                if resolved.isEmpty { resolved = "/" }
                continue
            }

            let candidate = resolved == "/" ? "/" + component : resolved + "/" + component
            if hops < 32,
               let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: candidate) {
                hops += 1
                let target = destination.hasPrefix("/")
                    ? destination
                    : (resolved as NSString).appendingPathComponent(destination)
                pending = (target as NSString).standardizingPath
                    .split(separator: "/").map(String.init) + pending
                resolved = "/"
            } else {
                resolved = candidate
            }
        }

        return resolved
    }
}
