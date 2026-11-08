import Foundation

public enum PathKey {
    /// 用于去重的规范键：标准化的 POSIX 路径、去掉尾部斜杠。
    /// 大小写不敏感的卷上再折叠大小写；大小写敏感的卷上必须保留原始大小写，
    /// 否则 `/X/A` 与 `/X/a` 会被误判为同一目录。显示始终使用原始大小写。
    public static func normalize(_ path: String,
                                 caseSensitivity: PathCaseSensitivity = .volume) -> String {
        let p = standardized(path)
        return caseSensitivity.isCaseSensitive(at: p) ? p : p.lowercased()
    }

    public static func standardized(_ path: String) -> String {
        var p = (path as NSString).expandingTildeInPath
        p = URL(fileURLWithPath: p).standardizedFileURL.path
        if p.count > 1 && p.hasSuffix("/") {
            p.removeLast()
        }
        return p
    }

    public static func displayName(for path: String) -> String {
        let p = standardized(path)
        if p == "/" { return "/" }
        let name = (p as NSString).lastPathComponent
        return name.isEmpty ? p : name
    }

    /// §6.3 的排除项：系统目录、容器、回收站、临时目录。
    public static func isExcluded(_ path: String) -> Bool {
        let p = standardized(path)
        if p == "/" { return true }
        let home = NSHomeDirectory()
        let prefixes = [
            "/System", "/Library", "/private/var", "/tmp", "/private/tmp",
            home + "/Library", home + "/.Trash",
        ]
        if prefixes.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) {
            // ~/Library/Developer 等也排除；对话框里极少使用
            return true
        }
        if p.hasPrefix("/private/var/folders") { return true }
        return false
    }

    /// 目录所在卷的真实 UUID；读不到时返回空串。
    /// 用于区分“同一路径在不同卷上”的文件夹身份，必须真实写入，不能留空占位。
    public static func volumeUUID(for path: String) -> String {
        let url = URL(fileURLWithPath: standardized(path))
        guard let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey]),
              let uuid = values.volumeUUIDString else { return "" }
        return uuid
    }

    /// 路径是否仍存在（目录）。
    public static func isExistingDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: standardized(path), isDirectory: &isDir) && isDir.boolValue
    }

    /// 当前所有卷根 / 挂载点（规范化后的路径）。一次查询供整批候选复用。
    public static func mountPoints() -> Set<String> {
        var roots: Set<String> = [normalize("/"), normalize("/Volumes")]
        if let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: [.skipHiddenVolumes]) {
            for url in urls { roots.insert(normalize(url.path)) }
        }
        return roots
    }

    /// 卷根 / 挂载点 / 系统卷不是用户选择过的目录，不应出现在候选列表里。
    /// 注意：只排除挂载点本身（如 `/Volumes/MacApps`），不排除外置卷里的普通文件夹
    /// （如 `/Volumes/MacApps/App`），后者是用户真实访问过的目录。
    public static func isVolumeRoot(_ path: String, mountPoints: Set<String>) -> Bool {
        let p = standardized(path)
        if mountPoints.contains(normalize(p)) { return true }
        if p == "/System/Volumes" || p.hasPrefix("/System/Volumes/") { return true }
        let components = p.split(separator: "/").map(String.init)
        // /Volumes/<name> 是外置盘 / DMG 的挂载根
        if components.count == 2, components[0] == "Volumes" { return true }
        return false
    }
}
