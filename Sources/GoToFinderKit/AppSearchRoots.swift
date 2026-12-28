import Foundation

/// 快速搜索 App 模式的扫描来源条目：系统内置目录不可删，用户目录可增删。
/// `isMissing` 用来在设置页标出“外置盘已拔掉”的用户目录，扫描时跳过、列表里可见。
public struct AppSearchRootEntry: Equatable, Sendable {
    public let path: String
    public let isUserRoot: Bool
    public let isMissing: Bool

    public init(path: String, isUserRoot: Bool, isMissing: Bool) {
        self.path = path
        self.isUserRoot = isUserRoot
        self.isMissing = isMissing
    }

    /// 重新列出目录时沿用已知的失效标记，等后台复查结果回来再更新。
    public static func keepingMissing(_ listed: [AppSearchRootEntry],
                                      from previous: [AppSearchRootEntry]) -> [AppSearchRootEntry] {
        let missing = Set(previous.filter(\.isMissing).map(\.path))
        return listed.map {
            AppSearchRootEntry(path: $0.path, isUserRoot: $0.isUserRoot,
                               isMissing: $0.isMissing || missing.contains($0.path))
        }
    }
}

/// App 启动目录（用户可加的外置盘 App 目录）。
///
/// 存储沿用 ExclusionStore 的口径：这是用户配置而不是历史数据，
/// UserDefaults 存标准化后的路径数组，改完立即生效；系统位置（/Applications 等）
/// 不落盘、不可删除，只在合并扫描 roots 时注入。
public final class AppSearchRootsStore {
    public static let userRootsKey = "quickSearchAppDirectories.v1"
    /// 设置页写入后的合成键名：走 SettingsChangePlan 触发 catalog 重扫。
    public static let settingsKey = "quickSearchAppDirectories"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 归一化一条用户输入的目录：展开 `~`、裸卷名补 `/Volumes/`、去尾斜杠。
    /// 与跳转路径的口径一致（`PathCanonical` 的卷别名规则），保证同一路径只存一份。
    public static func standardize(_ raw: String, home: String = NSHomeDirectory()) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value == "~" {
            value = home
        } else if value.hasPrefix("~/") {
            let trimmedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
            value = trimmedHome + String(value.dropFirst())
        }
        if !value.hasPrefix("/") {
            // 无前导斜杠：裸卷名（`MacApps/Apps`）按挂载点理解；
            // 用户从列表里复制出来的 `Volumes/…` 同样是卷路径，补斜杠即可。
            value = value.hasPrefix("Volumes/") ? "/" + value : "/Volumes/" + value
        }
        let standardized = PathKey.standardized(value)
        guard !standardized.isEmpty, standardized != "/" else { return nil }
        return standardized
    }

    /// 用户目录（按添加顺序、已归一化去重）。系统 roots 不在其中。
    public var userRoots: [String] {
        get {
            let stored = defaults.stringArray(forKey: Self.userRootsKey) ?? []
            // 系统目录本来就会扫描，旧数据里混进来的不算用户目录。
            var seen = Self.systemPaths
            var roots: [String] = []
            for raw in stored {
                guard let standardized = Self.standardize(raw) else { continue }
                guard seen.insert(standardized).inserted else { continue }
                roots.append(standardized)
            }
            return roots
        }
        set {
            var seen = Self.systemPaths
            var roots: [String] = []
            for raw in newValue {
                guard let standardized = Self.standardize(raw) else { continue }
                guard seen.insert(standardized).inserted else { continue }
                roots.append(standardized)
            }
            defaults.set(roots, forKey: Self.userRootsKey)
        }
    }

    private static var systemPaths: Set<String> {
        Set(QuickApplicationCatalog.systemRoots().map { PathKey.standardized($0.path) })
    }

    /// 只列目录、不查磁盘：外置盘或网络卷的存在性检查可能卡住，交给后台的 `entries()`。
    public func listedEntries() -> [AppSearchRootEntry] {
        entries(pathExists: { _ in true })
    }

    /// 追加一个用户目录；重复路径（含卷别名/尾斜杠差异）不会产生第二条。
    public func add(_ raw: String) {
        guard let standardized = Self.standardize(raw) else { return }
        var roots = userRoots
        guard !roots.contains(standardized) else { return }
        roots.append(standardized)
        userRoots = roots
    }

    /// 按归一化路径删除；匹配支持卷别名写法。
    public func remove(_ raw: String) {
        guard let standardized = Self.standardize(raw) else { return }
        userRoots = userRoots.filter { $0 != standardized }
    }

    /// 恢复默认：只清用户目录，系统位置仍由 catalog 内置注入。
    public func resetUserRoots() {
        defaults.removeObject(forKey: Self.userRootsKey)
    }

    /// 设置页列表：系统目录在前（isUserRoot=false），用户目录在后并带失效标记。
    public func entries(pathExists: (String) -> Bool = PathKey.isExistingDirectory)
        -> [AppSearchRootEntry] {
        var result = QuickApplicationCatalog.systemRoots().map {
            AppSearchRootEntry(path: $0.path, isUserRoot: false, isMissing: !pathExists($0.path))
        }
        for root in userRoots {
            result.append(AppSearchRootEntry(path: root, isUserRoot: true, isMissing: !pathExists(root)))
        }
        return result
    }
}
