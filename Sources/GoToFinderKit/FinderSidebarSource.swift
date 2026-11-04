import Foundation

/// Finder 侧边栏里的一条收藏：Finder 里显示的名称 + 解析出的绝对路径。
public struct FinderSidebarEntry: Equatable, Sendable {
    public let name: String
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

/// sfl4 读不出来时区分“缺完全磁盘访问”和“文件损坏/其它 IO 错误”，
/// 前者是可操作的系统权限问题，后者只值得写日志。
public enum FinderSidebarFailure: Equatable, Sendable {
    case noFullDiskAccess(code: Int)
    case unreadable(code: Int)
    case malformed

    public var isPermissionDenied: Bool {
        if case .noFullDiskAccess = self { return true }
        return false
    }

    public var displayReason: String {
        switch self {
        case .noFullDiskAccess(let code): return "noFullDiskAccess(errno=\(code))"
        case .unreadable(let code): return "unreadable(code=\(code))"
        case .malformed: return "malformed"
        }
    }
}

public enum FinderSidebarReadResult: Equatable, Sendable {
    case loaded([FinderSidebarEntry])
    case failed(FinderSidebarFailure)
}

/// Finder 侧边栏收藏的实时读取。文件是 binary plist，`items[*].Bookmark` 是书签数据。
/// 默认位置受 TCC 保护：没有“完全磁盘访问”时 `Data(contentsOf:)` 抛 EACCES(257)，
/// 必须降级为空分组 + 权限提示，不能弹错误。
public enum FinderSidebarSource {
    /// 默认 sfl4 路径；`home` 只用于测试注入。
    public static func defaultURL(home: String = NSHomeDirectory()) -> URL {
        URL(fileURLWithPath: home)
            .appendingPathComponent("Library/Application Support/com.apple.sharedfilelist")
            .appendingPathComponent("com.apple.LSSharedFileList.FavoriteItems.sfl4")
    }

    public static func read(url: URL = defaultURL()) -> FinderSidebarReadResult {
        // 实测：TCC 保护目录时，列目录报 257（无权限），但直接读文件会被伪装成
        // 260（文件不存在）。先列父目录，才能把“缺 FDA”和“文件真不存在”分开。
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        } catch {
            return .failed(classify(error: error))
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .failed(classify(error: error))
        }
        return read(data: data)
    }

    public static func read(data: Data) -> FinderSidebarReadResult {
        do {
            return .loaded(try entries(from: data))
        } catch {
            return .failed(.malformed)
        }
    }

    /// `NSCocoaErrorDomain` 的 257/513 与 POSIX 的 EACCES/EPERM 都归为缺 FDA。
    public static func classify(error: Error) -> FinderSidebarFailure {
        let ns = error as NSError
        let permissionCodes = [257, 513]
        if ns.domain == NSCocoaErrorDomain, permissionCodes.contains(ns.code) {
            return .noFullDiskAccess(code: ns.code)
        }
        if ns.domain == NSPOSIXErrorDomain, ns.code == 13 || ns.code == 1 {
            return .noFullDiskAccess(code: ns.code)
        }
        return .unreadable(code: ns.code)
    }

    /// 解析条目；书签解析失败 / 目录不存在 / 重复路径都跳过，保留 Finder 里的显示名。
    public static func entries(from data: Data) throws -> [FinderSidebarEntry] {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let root = plist as? [String: Any] else {
            throw FinderSidebarImport.ImportError.unreadable
        }
        guard let items = root["items"] as? [[String: Any]] else { return [] }

        var result: [FinderSidebarEntry] = []
        var seen = Set<String>()
        for item in items {
            guard let bookmark = item["Bookmark"] as? Data else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            let resolved = PathKey.standardized(url.resolvingSymlinksInPath().path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            guard seen.insert(PathKey.normalize(resolved)).inserted else { continue }
            let name = (item["Name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (resolved as NSString).lastPathComponent
            result.append(FinderSidebarEntry(name: name, path: resolved))
        }
        return result
    }
}

/// 完全磁盘访问（Full Disk Access）状态。sfl4 可读即视为已授权；
/// 判定只依赖一次真实读取结果，不猜 TCC 数据库。
public enum FDAStatus: Equatable, Sendable {
    case granted
    case denied(code: Int)
    case unknown

    public var isGranted: Bool {
        if case .granted = self { return true }
        return false
    }

    public static func detect(_ result: FinderSidebarReadResult?) -> FDAStatus {
        switch result {
        case .loaded: return .granted
        case .failed(.noFullDiskAccess(let code)): return .denied(code: code)
        case .failed, nil: return .unknown
        }
    }

    public func text(language: AppLanguage) -> (status: String, detail: String) {
        switch self {
        case .granted:
            return (language == .en ? "Granted" : "已授权",
                    language == .en
                        ? "Finder sidebar favorites sync automatically."
                        : "Finder 侧边栏收藏会随 Finder 自动同步。")
        case .denied(let code):
            return (language == .en ? "Not granted · error \(code)" : "未授权 · 错误码 \(code)",
                    language == .en
                        ? "Without Full Disk Access the FINDER SIDEBAR group stays empty; "
                            + "grant it to read Finder sidebar favorites (sfl4)."
                        : "未授权时 FINDER SIDEBAR 分组为空；授予“完全磁盘访问”后可读取 "
                            + "Finder 侧边栏收藏（sfl4）。")
        case .unknown:
            return (language == .en ? "Unknown" : "状态未知",
                    language == .en
                        ? "The sidebar file could not be read; check Diagnostics."
                        : "读取 Finder 侧边栏文件失败，详见诊断日志。")
        }
    }
}

/// 分组合并、刷新节流、系统设置深链。全部纯逻辑，UI 与 App 层只做接线。
public enum FinderSidebarPolicy {
    public static let refreshInterval: TimeInterval = 300
    public static let openSettingsURL =
        "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"

    /// 隐藏开关关闭 → 空；与 GoToFinder 自己的收藏同路径不重复；侧边栏内部去重。
    public static func visibleEntries(sidebar: [FinderSidebarEntry],
                                      favorites: [String],
                                      enabled: Bool) -> [FinderSidebarEntry] {
        guard enabled else { return [] }
        let favoriteKeys = Set(favorites.map { PathKey.normalize($0) })
        var seen = Set<String>()
        return sidebar.filter { entry in
            let key = PathKey.normalize(entry.path)
            guard !favoriteKeys.contains(key), !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }
    }

    /// 启动后第一次必读；之后只在 Finder 目录变化且距上次读取满 5 分钟时重读，
    /// 避免用户频繁切目录导致反复读 plist。
    public static func shouldReload(lastLoaded: Date?, now: Date, finderChanged: Bool) -> Bool {
        guard let lastLoaded else { return true }
        return finderChanged && now.timeIntervalSince(lastLoaded) >= refreshInterval
    }
}
