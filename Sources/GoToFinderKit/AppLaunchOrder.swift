import Foundation

/// App 模式的排序记忆：置顶在前（按置顶先后），然后是从搜索框启动过的 App（最近的在前）。
public struct AppLaunchOrder: Equatable, Sendable {
    public let pinned: [String]
    public let recent: [String]
    private let positions: [String: Int]

    public init(pinned: [String] = [], recent: [String] = []) {
        self.pinned = pinned
        self.recent = recent
        var positions: [String: Int] = [:]
        for (index, path) in (pinned + recent).enumerated() where positions[path] == nil {
            positions[path] = index
        }
        self.positions = positions
    }

    /// 越小越靠前；没有记录的排在最后，彼此按名称。
    public func position(of path: String) -> Int { positions[path] ?? Int.max }

    public func isPinned(_ path: String) -> Bool { pinned.contains(path) }

    /// ⌘P：置顶 / 取消置顶。
    public static func isPinShortcut(keyCode: UInt16, modifiers: HotkeyModifierSet) -> Bool {
        keyCode == 35 && modifiers == .command
    }
}

/// 置顶与启动记录的持久化。置顶是用户配置；启动记录随“清空本地历史”一起删除。
public final class AppLaunchStore {
    public static let pinnedKey = "quickSearchPinnedApps.v1"
    public static let recentKey = "quickSearchRecentApps.v1"
    public static let recentLimit = 50

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var order: AppLaunchOrder {
        AppLaunchOrder(pinned: defaults.stringArray(forKey: Self.pinnedKey) ?? [],
                       recent: defaults.stringArray(forKey: Self.recentKey) ?? [])
    }

    public func recordLaunch(_ path: String) {
        let key = (path as NSString).standardizingPath
        let others = order.recent.filter { $0 != key }
        defaults.set(Array(([key] + others).prefix(Self.recentLimit)), forKey: Self.recentKey)
    }

    public func togglePin(_ path: String) {
        let key = (path as NSString).standardizingPath
        var pinned = order.pinned
        if let index = pinned.firstIndex(of: key) {
            pinned.remove(at: index)
        } else {
            pinned.append(key)
        }
        defaults.set(pinned, forKey: Self.pinnedKey)
    }

    public func clearRecent() {
        defaults.removeObject(forKey: Self.recentKey)
    }
}
