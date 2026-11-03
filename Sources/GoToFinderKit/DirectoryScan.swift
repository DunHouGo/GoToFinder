import Foundation

/// Finder 当前目录的有限深度扫描：只收目录，不索引文件内容，默认一级。
public enum DirectoryScan {
    public static func scan(root rawRoot: String, depth: Int, exclusions: ExclusionRules,
                            limit: Int = 500) -> [QuickResult] {
        let root = (rawRoot as NSString).expandingTildeInPath
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        var results: [QuickResult] = []
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

        func walk(_ directory: URL, remaining: Int) {
            guard remaining > 0, results.count < limit else { return }
            guard let entries = try? fm.contentsOfDirectory(at: directory,
                                                           includingPropertiesForKeys: keys,
                                                           options: []) else { return }
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard results.count < limit else { return }
                let values = try? entry.resourceValues(forKeys: Set(keys))
                // 跳过符号链接目录，避免扫描环。
                guard values?.isSymbolicLink != true else { continue }
                guard values?.isDirectory == true else {
                    // 后缀排除：只对文件生效，避免同名目录被误伤。
                    if exclusions.isExcluded(path: entry.path, isDirectory: false) { continue }
                    continue
                }
                guard !exclusions.isExcluded(path: entry.path, isDirectory: true) else { continue }
                results.append(QuickResult(path: entry.path, source: .finder))
                walk(entry, remaining: remaining - 1)
            }
        }

        walk(rootURL, remaining: max(1, depth))
        return results
    }
}
