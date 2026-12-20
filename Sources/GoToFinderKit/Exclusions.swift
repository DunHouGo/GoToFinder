import Foundation

/// 排除规则：目录前缀（支持 `~`）+ 文件后缀（大小写不敏感、只对文件生效）。
///
/// 存储用 UserDefaults（JSON 两行）：它们是用户配置而不是历史数据，
/// 体积小、要求“改完立即生效”，放在 SQLite 反而要迁表并处理连接刷新。
public struct ExclusionRules: Equatable, Sendable {
    public var folderEntries: [String]
    public var extensionEntries: [String]

    public static let defaultFolderEntries = ["node_modules", ".git", "~/Library"]
    public static let defaultExtensionEntries = [".app", ".dmg", ".zip", ".pkg"]

    public init(folderEntries: [String] = ExclusionRules.defaultFolderEntries,
                extensionEntries: [String] = ExclusionRules.defaultExtensionEntries) {
        self.folderEntries = folderEntries
        self.extensionEntries = extensionEntries
    }

    /// 目录项：以 `/` 或 `~` 开头按绝对前缀；否则按任意层级的路径分量名匹配。
    public static func normalizedFolderEntry(_ raw: String,
                                             home: String = NSHomeDirectory()) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value == "~" {
            value = home
        } else if value.hasPrefix("~/") {
            let trimmedHome = home.hasSuffix("/") ? String(home.dropLast()) : home
            value = trimmedHome + String(value.dropFirst())
        }
        if value.hasPrefix("/") {
            value = (value as NSString).standardizingPath
            while value.count > 1 && value.hasSuffix("/") { value.removeLast() }
        }
        return value
    }

    public static func normalizedExtension(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty, value != "." else { return nil }
        if !value.hasPrefix(".") { value = "." + value }
        return value
    }

    public var normalizedFolders: [String] {
        folderEntries.compactMap { Self.normalizedFolderEntry($0) }
    }

    public var normalizedExtensions: [String] {
        extensionEntries.compactMap { Self.normalizedExtension($0) }
    }

    /// `isDirectory` 必须由调用方给出：后缀规则只对文件生效，不能误伤同名目录。
    public func isExcluded(path rawPath: String, isDirectory: Bool) -> Bool {
        let path = (rawPath as NSString).standardizingPath
        if matchesFolder(path) { return true }
        guard !isDirectory else { return false }
        return matchesExtension((path as NSString).lastPathComponent)
    }

    public func matchesFolder(_ rawPath: String) -> Bool {
        let path = (rawPath as NSString).standardizingPath
        for entry in normalizedFolders {
            if entry.hasPrefix("/") {
                if path == entry { return true }
                if path.hasPrefix(entry + "/") { return true }
            } else {
                // 裸名字：只匹配完整路径分量（大小写不敏感，与后缀匹配一致），避免 node_modules-old 之类的误伤。
                let target = entry.lowercased()
                if path.split(separator: "/").contains(where: { $0.lowercased() == target }) { return true }
            }
        }
        return false
    }

    public func matchesExtension(_ filename: String) -> Bool {
        let name = filename.lowercased()
        return normalizedExtensions.contains { name.hasSuffix($0) }
    }
}

/// 可增删、可恢复默认；每次读取都取最新值，因此设置页改完立即生效。
public final class ExclusionStore {
    public static let foldersKey = "excludedFolders.v1"
    public static let extensionsKey = "excludedExtensions.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var folders: [String] {
        get {
            guard let stored = defaults.stringArray(forKey: Self.foldersKey) else {
                return ExclusionRules.defaultFolderEntries
            }
            return stored
        }
        set {
            defaults.set(newValue.compactMap { ExclusionRules.normalizedFolderEntry($0) },
                         forKey: Self.foldersKey)
        }
    }

    public var extensions: [String] {
        get {
            guard let stored = defaults.stringArray(forKey: Self.extensionsKey) else {
                return ExclusionRules.defaultExtensionEntries
            }
            return stored
        }
        set {
            defaults.set(newValue.compactMap { ExclusionRules.normalizedExtension($0) },
                         forKey: Self.extensionsKey)
        }
    }

    public var rules: ExclusionRules {
        ExclusionRules(folderEntries: folders, extensionEntries: extensions)
    }

    public func resetToDefaults() {
        defaults.removeObject(forKey: Self.foldersKey)
        defaults.removeObject(forKey: Self.extensionsKey)
    }
}
