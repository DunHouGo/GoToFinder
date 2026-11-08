import Foundation
import Darwin

/// 路径比较时的大小写策略。生产路径用 `.volume` 按所在卷探测；
/// 测试可显式传 `.caseSensitive` / `.caseInsensitive`，避免依赖本机卷类型。
public enum PathCaseSensitivity: Sendable, Equatable {
    case caseSensitive
    case caseInsensitive
    case volume

    public func isCaseSensitive(at path: String) -> Bool {
        switch self {
        case .caseSensitive: return true
        case .caseInsensitive: return false
        case .volume: return PathVolumeCaseSensitivity.isCaseSensitive(at: path)
        }
    }
}

/// 卷是否支持大小写敏感文件名。结果按挂载点缓存，避免在排序/去重循环里反复 statfs。
public enum PathVolumeCaseSensitivity {
    /// `sys/mount.h` 的 MNT_CASE_SENSITIVE；Swift 不导入该宏，只能写字面量。
    private static let caseSensitiveMountFlag: UInt32 = 0x0000_0040

    private static let lock = NSLock()
    private static var cache: [String: Bool] = [:]

    public static func isCaseSensitive(at path: String) -> Bool {
        let existing = nearestExistingAncestor(of: path)
        let mount = mountPoint(of: existing) ?? existing

        lock.lock()
        if let cached = cache[mount] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let sensitive = probe(at: existing)
        lock.lock()
        cache[mount] = sensitive
        lock.unlock()
        return sensitive
    }

    /// 测试用：清掉缓存，避免注入/挂载变化后读到旧值。
    public static func resetCache() {
        lock.lock()
        cache.removeAll()
        lock.unlock()
    }

    /// 路径可能已经被删除（例如数据库里的历史目录），探测必须回退到最近的已存在祖先。
    public static func nearestExistingAncestor(of path: String) -> String {
        var candidate = path.isEmpty ? "/" : path
        if !candidate.hasPrefix("/") {
            candidate = FileManager.default.currentDirectoryPath + "/" + candidate
        }
        candidate = (candidate as NSString).standardizingPath
        while candidate != "/" && !FileManager.default.fileExists(atPath: candidate) {
            candidate = (candidate as NSString).deletingLastPathComponent
        }
        return candidate
    }

    private static func probe(at path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]),
           let sensitive = values.volumeSupportsCaseSensitiveNames {
            return sensitive
        }

        var info = statfs()
        guard statfs(path, &info) == 0 else { return false }
        return (info.f_flags & caseSensitiveMountFlag) != 0
    }

    private static func mountPoint(of path: String) -> String? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let name = withUnsafePointer(to: &info.f_mntonname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) {
                String(cString: $0)
            }
        }
        return name.isEmpty ? nil : name
    }
}
