import Foundation
import CoreGraphics

/// 横栏里 chip 的来源分组。顺序固定：当前目录 → FINDER SIDEBAR → 收藏 → 最近 → 当前 App。
public enum OverlayBarChipKind: String, Equatable, Sendable {
    case current
    case favorite
    case finderSidebar
    case recent
    case app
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

/// 横栏“…”溢出菜单；动作顺序由 `menuActions(context:)` 固定。
public enum OverlayBarMenuAction: String, CaseIterable, Equatable, Sendable {
    case settings
    case pinCurrentFolder
    case unpinCurrentFolder
    case setCurrentAsDefault
    case copyPath
    case closeOverlay

    public func title(language: AppLanguage) -> String {
        title(language: language, context: nil)
    }

    /// `Set as default for <App>` 需要 App 名；其余项忽略 context。
    public func title(language: AppLanguage, context: OverlayBarMenuContext?) -> String {
        switch self {
        case .settings: return L10n.t(.menuSettings, language: language)
        case .pinCurrentFolder: return L10n.t(.overlayBarPinCurrent, language: language)
        case .unpinCurrentFolder: return L10n.t(.overlayBarUnpinCurrent, language: language)
        case .setCurrentAsDefault:
            return L10n.format(.overlayBarSetDefaultFormat, language: language,
                               context?.appName ?? "GoToFinder")
        case .copyPath: return L10n.t(.overlayBarCopyPath, language: language)
        case .closeOverlay: return L10n.t(.overlayBarCloseOverlay, language: language)
        }
    }
}

/// 菜单项生成所需的上下文：有没有面板、当前目录是否已收藏、是否已是该 App 的默认目录。
public struct OverlayBarMenuContext: Equatable, Sendable {
    public var hasCurrentPath: Bool
    public var hasPanel: Bool
    public var appName: String?
    public var isFavorite: Bool
    public var isDefaultForApp: Bool

    public init(hasCurrentPath: Bool, hasPanel: Bool, appName: String?,
                isFavorite: Bool, isDefaultForApp: Bool) {
        self.hasCurrentPath = hasCurrentPath
        self.hasPanel = hasPanel
        self.appName = appName
        self.isFavorite = isFavorite
        self.isDefaultForApp = isDefaultForApp
    }
}

/// 横栏 chip 的可见集合：按优先级显示前 `limit` 个，其余进入 `+N` 溢出菜单。
public struct OverlayBarChipSet: Equatable, Sendable {
    public let visible: [OverlayBarChip]
    public let overflow: [OverlayBarChip]

    public init(visible: [OverlayBarChip], overflow: [OverlayBarChip]) {
        self.visible = visible
        self.overflow = overflow
    }

    public var overflowCount: Int { overflow.count }
}

/// chip 的三态 + 键盘焦点态。优先级：pressed > hovered > selected > normal。
public enum OverlayChipVisualState: String, Equatable, Sendable {
    case normal
    case hovered
    case pressed
    case selected
}

public struct OverlayChipTokens: Equatable, Sendable {
    public let backgroundOpacity: Double
    public let borderOpacity: Double
    public let shadowOpacity: Double
    public let usesPointingHand: Bool
    /// 键盘焦点用强调色边框；hover 只用中性色，两者层级可区分。
    public let accentBorder: Bool

    public init(backgroundOpacity: Double, borderOpacity: Double, shadowOpacity: Double,
                usesPointingHand: Bool, accentBorder: Bool) {
        self.backgroundOpacity = backgroundOpacity
        self.borderOpacity = borderOpacity
        self.shadowOpacity = shadowOpacity
        self.usesPointingHand = usesPointingHand
        self.accentBorder = accentBorder
    }
}

public struct OverlayBarCornerRadii: Equatable, Sendable {
    public let topLeading: CGFloat
    public let topTrailing: CGFloat
    public let bottomLeading: CGFloat
    public let bottomTrailing: CGFloat

    public init(topLeading: CGFloat, topTrailing: CGFloat,
                bottomLeading: CGFloat, bottomTrailing: CGFloat) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }
}

/// chip 视觉与几何的唯一来源；App 层只读 token 渲染，不在视图里另写一套颜色。
public enum OverlayChipStyle {
    public static let hoverFadeDuration: TimeInterval = 0.12
    /// HIG：macOS 默认控件 28pt，所有可点 chip 都不得低于它。
    public static let minHitHeight: CGFloat = OverlayMetrics.minimumHitTarget
    public static let horizontalPadding: CGFloat = 8
    public static let verticalPadding: CGFloat = 4
    public static let cornerRadius: CGFloat = 6
    public static let barCornerRadius: CGFloat = 10

    public static func state(isHovered: Bool, isPressed: Bool,
                             isSelected: Bool) -> OverlayChipVisualState {
        if isPressed { return .pressed }
        if isHovered { return .hovered }
        if isSelected { return .selected }
        return .normal
    }

    public static func tokens(for state: OverlayChipVisualState) -> OverlayChipTokens {
        switch state {
        case .normal:
            return OverlayChipTokens(backgroundOpacity: 0.07, borderOpacity: 0.0,
                                     shadowOpacity: 0.0, usesPointingHand: false,
                                     accentBorder: false)
        case .hovered:
            return OverlayChipTokens(backgroundOpacity: 0.12, borderOpacity: 0.18,
                                     shadowOpacity: 0.05, usesPointingHand: true,
                                     accentBorder: false)
        case .pressed:
            return OverlayChipTokens(backgroundOpacity: 0.18, borderOpacity: 0.12,
                                     shadowOpacity: 0.0, usesPointingHand: true,
                                     accentBorder: false)
        case .selected:
            return OverlayChipTokens(backgroundOpacity: 0.10, borderOpacity: 0.20,
                                     shadowOpacity: 0.0, usesPointingHand: false,
                                     accentBorder: true)
        }
    }

    public static func icon(for kind: OverlayBarChipKind) -> String {
        switch kind {
        case .current: return "folder.fill"
        case .favorite: return "star.fill"
        case .finderSidebar: return "sidebar.left"
        case .recent: return "clock"
        case .app: return "app.badge"
        }
    }

    /// 四角统一圆角：贴边侧不再切直角，视觉缝隙交给 1pt 描边。
    public static func barCornerRadii(mode: OverlayPlacementMode) -> OverlayBarCornerRadii {
        OverlayBarCornerRadii(topLeading: barCornerRadius, topTrailing: barCornerRadius,
                              bottomLeading: barCornerRadius, bottomTrailing: barCornerRadius)
    }
}

/// 快捷键 keycap 的纯布局：每个符号一个圆角方块，键间距固定 3pt，宽度不足时整体标记放不下，
/// 绝不把间距压到 0（由外层换行或截断）。
public struct OverlayKeycap: Equatable, Sendable {
    public let symbol: String
    public let width: CGFloat

    public init(symbol: String, width: CGFloat) {
        self.symbol = symbol
        self.width = width
    }
}

public struct OverlayKeycapLayout: Equatable, Sendable {
    public let keys: [OverlayKeycap]
    public let keySpacing: CGFloat
    public let gapToLabel: CGFloat
    public let fontSize: CGFloat
    public let totalWidth: CGFloat
    public let fits: Bool

    public init(keys: [OverlayKeycap], keySpacing: CGFloat, gapToLabel: CGFloat,
                fontSize: CGFloat, totalWidth: CGFloat, fits: Bool) {
        self.keys = keys
        self.keySpacing = keySpacing
        self.gapToLabel = gapToLabel
        self.fontSize = fontSize
        self.totalWidth = totalWidth
        self.fits = fits
    }
}

public enum OverlayShortcutKeycaps {
    public static let keySpacing: CGFloat = 3
    public static let gapToLabel: CGFloat = 8
    public static let fontSize: CGFloat = 11
    public static let keyHeight: CGFloat = 16
    public static let keyWidth: CGFloat = 16
    public static let horizontalPadding: CGFloat = 4
    public static let cornerRadius: CGFloat = 4
    private static let modifierSymbols: Set<Character> = ["⌘", "⇧", "⌥", "⌃"]

    public static func layout(for shortcut: String,
                              availableWidth: CGFloat = .infinity) -> OverlayKeycapLayout {
        let symbols = shortcut.map(String.init)
        let keys = symbols.map { symbol -> OverlayKeycap in
            let isModifier = symbol.count == 1 && modifierSymbols.contains(symbol.first!)
            return OverlayKeycap(symbol: symbol,
                                 width: keyWidth + (isModifier ? 0 : 0))
        }
        let width = keys.map(\.width).reduce(0, +)
            + keySpacing * CGFloat(max(keys.count - 1, 0))
        return OverlayKeycapLayout(keys: keys, keySpacing: keySpacing,
                                   gapToLabel: gapToLabel, fontSize: fontSize,
                                   totalWidth: width, fits: width <= availableWidth)
    }
}

/// 横栏内部布局的纯逻辑：chip 顺序/去重/过滤、菜单项、快捷键提示显隐。
/// 分组顺序固定：CURRENT → FINDER SIDEBAR → FAVORITES → RECENT → THIS APP。
public enum OverlayBarLayout {
    /// 浮层可见时真正接管 Return 的快捷键提示（Go to Folder）。
    public static let shortcutHint = "⌘⇧G"

    /// 侧栏模式不显示快捷键提示；横栏（bottom/top）显示。
    public static func showsShortcutHint(mode: OverlayPlacementMode) -> Bool {
        mode != .side
    }

    /// 按可用宽度估算能放几个 chip：App 徽标 / 搜索框 / 快捷键 / 两个按钮与间距先扣掉，
    /// 剩下的宽度按单个 chip 约 104pt 计算（13pt 正文 + 11pt“当前”徽标 + 图标与内边距）。
    /// 宽度不足时至少保留当前目录，其余进 `+N`。
    public static func chipLimit(availableWidth: CGFloat) -> Int {
        let reserved: CGFloat = 132 + 80 + 44 + 40 + 48
        let perChip: CGFloat = 104
        return max(1, Int((availableWidth - reserved) / perChip))
    }

    /// THIS APP 分组：有面板取面板 App，无面板取前台 App。
    public static func thisAppName(panelApp: String?, frontmostApp: String?) -> String? {
        panelApp ?? frontmostApp
    }

    /// 没有当前目录时不提供 Pin / Copy；`Set as default` 只在有面板且尚未设为默认时出现。
    public static func menuActions(context: OverlayBarMenuContext) -> [OverlayBarMenuAction] {
        menuGroups(context: context).flatMap { $0 }
    }

    /// 分组顺序：对象操作 → 路径工具 → 窗口命令（设置、关闭），组间插入分隔线。
    public static func menuGroups(context: OverlayBarMenuContext) -> [[OverlayBarMenuAction]] {
        var organize: [OverlayBarMenuAction] = []
        if context.hasCurrentPath {
            organize.append(context.isFavorite ? .unpinCurrentFolder : .pinCurrentFolder)
            if context.hasPanel, !context.isDefaultForApp {
                organize.append(.setCurrentAsDefault)
            }
        }
        let pathTools: [OverlayBarMenuAction] = context.hasCurrentPath ? [.copyPath] : []
        return [organize, pathTools, [.settings, .closeOverlay]].filter { !$0.isEmpty }
    }

    /// 按优先级生成完整 chip 列表；同路径只保留第一次出现，`query` 只过滤非当前 chip。
    public static func chipSet(currentPath: String?,
                               favorites: [FolderSuggestion],
                               finderSidebar: [FolderSuggestion],
                               recent: [FolderSuggestion],
                               app: [FolderSuggestion] = [],
                               query: String = "",
                               limit: Int = 8) -> OverlayBarChipSet {
        let all = chips(currentPath: currentPath, favorites: favorites,
                        finderSidebar: finderSidebar, recent: recent, app: app,
                        query: query, limit: Int.max)
        let maxVisible = max(limit, 1)
        return OverlayBarChipSet(visible: Array(all.prefix(maxVisible)),
                                 overflow: Array(all.dropFirst(maxVisible)))
    }

    /// 横栏只放固定快捷入口：当前目录 → FINDER SIDEBAR → 收藏。
    /// 最近访问与此 App 属于动态历史，统一交给展开面板，避免两个表面重复同一批内容。
    public static func shortcutChips(currentPath: String?,
                                     favorites: [FolderSuggestion],
                                     finderSidebar: [FolderSuggestion],
                                     query: String = "",
                                     limit: Int = 8) -> OverlayBarChipSet {
        chipSet(currentPath: currentPath, favorites: favorites,
                finderSidebar: finderSidebar, recent: [],
                query: query, limit: limit)
    }

    /// 第一项永远是 panel 当前目录（带“当前”标识），其后按 FINDER SIDEBAR → 收藏 →
    /// 最近 → THIS APP 追加；同路径只保留优先级更高的那一条。
    public static func chips(currentPath: String?,
                             favorites: [FolderSuggestion],
                             finderSidebar: [FolderSuggestion],
                             recent: [FolderSuggestion],
                             app: [FolderSuggestion] = [],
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
            (.finderSidebar, finderSidebar),
            (.favorite, favorites),
            (.recent, recent),
            (.app, app)
        ]
        for (kind, items) in groups {
            for item in items {
                append(item.path, item.displayName, kind, item.id, isCurrent: false)
            }
        }
        return Array(result.prefix(max(limit, 1)))
    }
}
