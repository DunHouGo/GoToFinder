import Foundation

/// 横栏里 chip 的来源分组。顺序固定：当前目录 → 收藏 → FINDER SIDEBAR → 最近。
public enum OverlayBarChipKind: String, Equatable, Sendable {
    case current
    case favorite
    case finderSidebar
    case recent
}

public struct OverlayBarChip: Equatable, Identifiable, Sendable {
    public let id: Int64
    public let title: String
    public let path: String
    public let kind: OverlayBarChipKind
    public let isCurrent: Bool

    public init(id: Int64, title: String, path: String,
                kind: OverlayBarChipKind, isCurrent: Bool) {
        self.id = id
        self.title = title
        self.path = path
        self.kind = kind
        self.isCurrent = isCurrent
    }
}

/// 横栏右侧“…”溢出菜单；动作顺序由 `menuActions` 固定。
public enum OverlayBarMenuAction: String, CaseIterable, Equatable, Sendable {
    case settings
    case pinCurrentFolder
    case copyPath
    case closeOverlay

    public func title(language: AppLanguage) -> String {
        switch self {
        case .settings: return L10n.t(.menuSettings, language: language)
        case .pinCurrentFolder: return L10n.t(.overlayBarPinCurrent, language: language)
        case .copyPath: return L10n.t(.overlayBarCopyPath, language: language)
        case .closeOverlay: return L10n.t(.overlayBarCloseOverlay, language: language)
        }
    }
}

/// 横栏内部布局的纯逻辑：chip 顺序/去重/过滤、菜单项、快捷键提示显隐。
/// 只做“追加”：chip 不改变原有分组顺序语义，列表仍按 FINDER SIDEBAR → FAVORITES
/// → THIS APP → RECENT 渲染。
public enum OverlayBarLayout {
    /// 浮层可见时真正接管 Return 的快捷键提示（Go to Folder）。
    public static let shortcutHint = "⌘⇧G"

    /// 侧栏模式不显示快捷键提示；横栏（bottom/top）显示。
    public static func showsShortcutHint(mode: OverlayPlacementMode) -> Bool {
        mode != .side
    }

    /// 没有当前目录时不提供 Pin / Copy，避免菜单项点了没反应。
    public static func menuActions(hasCurrentPath: Bool) -> [OverlayBarMenuAction] {
        var actions: [OverlayBarMenuAction] = [.settings]
        if hasCurrentPath {
            actions.append(contentsOf: [.pinCurrentFolder, .copyPath])
        }
        actions.append(.closeOverlay)
        return actions
    }

    /// 第一个 chip 永远是 panel 当前目录（带“当前”标识），其后按收藏 → FINDER SIDEBAR
    /// → 最近追加；同路径只保留第一次出现，`query` 只过滤非当前 chip。
    public static func chips(currentPath: String?,
                             favorites: [FolderSuggestion],
                             finderSidebar: [FolderSuggestion],
                             recent: [FolderSuggestion],
                             query: String = "",
                             limit: Int = 8) -> [OverlayBarChip] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result: [OverlayBarChip] = []
        var seen = Set<String>()

        func append(_ path: String, _ name: String, _ kind: OverlayBarChipKind,
                    _ id: Int64, isCurrent: Bool) {
            let key = PathKey.normalize(path)
            guard !seen.contains(key) else { return }
            if !isCurrent, !needle.isEmpty {
                let title = name.lowercased()
                guard title.contains(needle) || path.lowercased().contains(needle) else { return }
            }
            seen.insert(key)
            result.append(OverlayBarChip(id: id, title: name, path: path,
                                         kind: kind, isCurrent: isCurrent))
        }

        if let currentPath, !currentPath.isEmpty {
            let name = PathKey.displayName(for: currentPath)
            append(currentPath, name, .current, -2, isCurrent: true)
        }
        let groups: [(OverlayBarChipKind, [FolderSuggestion])] = [
            (.favorite, favorites),
            (.finderSidebar, finderSidebar),
            (.recent, recent)
        ]
        for (kind, items) in groups {
            for item in items {
                append(item.path, item.displayName, kind, item.id, isCurrent: false)
            }
        }
        return Array(result.prefix(max(limit, 1)))
    }
}
