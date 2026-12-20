import Foundation
import CoreGraphics

/// 无面板时的全局浮层热键。键位固定为 G，三套预设只换修饰键；
/// 不复用 ⌘⇧G（那是跳转引擎自己合成的 Go to Folder 快捷键）。
public enum GlobalOverlayHotkey: String, CaseIterable, Identifiable, Sendable {
    case optionG = "optionG"
    case controlG = "controlG"
    case optionShiftG = "optionShiftG"

    public static let defaultValue: GlobalOverlayHotkey = .optionG

    public var id: String { rawValue }

    public var keyCode: UInt32 { 5 }

    /// 事件监听兜底与 Carbon 共用同一套修饰键。
    public var requiredModifiers: HotkeyModifierSet {
        switch self {
        case .optionG: return .option
        case .controlG: return .control
        case .optionShiftG: return [.option, .shift]
        }
    }

    public var carbonModifiers: UInt32 { requiredModifiers.carbonValue }

    public var displayName: String {
        switch self {
        case .optionG: return "⌥G"
        case .controlG: return "⌃G"
        case .optionShiftG: return "⌥⇧G"
        }
    }

    /// 被别的 App 占用时，按预设顺序给出下一个建议。
    public var alternative: GlobalOverlayHotkey {
        let all = GlobalOverlayHotkey.allCases
        guard let index = all.firstIndex(of: self) else { return .optionG }
        return all[(index + 1) % all.count]
    }
}

/// Carbon 注册的真实返回值。`register != 0` 就是“被占用 / 注册失败”。
public struct HotKeyRegistrationStatus: Equatable, Sendable {
    public let handlerStatus: Int32
    public let registerStatus: Int32

    public init(handlerStatus: Int32 = -1, registerStatus: Int32 = -1) {
        self.handlerStatus = handlerStatus
        self.registerStatus = registerStatus
    }

    public var isRegistered: Bool { registerStatus == 0 }

    public var summary: String { "handler=\(handlerStatus) register=\(registerStatus)" }
}

public enum GlobalOverlayHotkeyAdvice {
    public static func suggestion(for preset: GlobalOverlayHotkey) -> GlobalOverlayHotkey {
        preset.alternative
    }
}

/// 浮层会话模式：有面板时跳转面板，无面板时用 Finder 打开。
public enum OverlaySessionMode: String, Equatable, Sendable {
    case panel
    case global

    public enum ActivationTarget: String, Equatable, Sendable {
        case panel
        case finder
    }

    public var activationTarget: ActivationTarget {
        switch self {
        case .panel: return .panel
        case .global: return .finder
        }
    }
}

/// 页脚视觉提示：`keys` 只放快捷键符号（`↑↓` / `↩` / `⎋`），
/// 完整解释放进 `accessibilityText`（悬停 tooltip + VoiceOver 朗读）。
public struct OverlayFooterHint: Equatable, Sendable {
    public let keys: [String]
    public let accessibilityText: String

    public init(keys: [String], accessibilityText: String) {
        self.keys = keys
        self.accessibilityText = accessibilityText
    }

    public var isVisible: Bool { !keys.isEmpty }
}

/// 底部提示的唯一来源：无面板时明确写出“在 Finder 中打开”。
public enum OverlayHint {
    public static func footer(mode: OverlaySessionMode, clickMode: OverlayClickMode,
                              language: AppLanguage? = nil) -> String {
        switch mode {
        case .global:
            switch clickMode {
            case .singleJump: return L10n.t(.overlayFooterGlobalSingle, language: language)
            case .doubleJump: return L10n.t(.overlayFooterGlobalDouble, language: language)
            case .off: return ""
            }
        case .panel:
            switch clickMode {
            case .singleJump: return L10n.t(.overlayFooterPanelSingle, language: language)
            case .doubleJump: return L10n.t(.overlayFooterPanelDouble, language: language)
            case .off: return ""
            }
        }
    }

    /// 视觉提示只给当前真正可用的快捷键符号；解释文字保留在无障碍 label / tooltip。
    /// - `hasItems == false`：空态没有可选/可打开的条目，只留 Esc。
    /// - `readOnly == true`：权限被撤销后 Return 被拦截，只留选择与 Esc。
    /// - 双击模式：单击只选中、不打开，因此不显示 Return。
    public static func footerKeys(mode: OverlaySessionMode, clickMode: OverlayClickMode,
                                  hasItems: Bool = true, readOnly: Bool = false,
                                  language: AppLanguage? = nil) -> OverlayFooterHint {
        let text = footer(mode: mode, clickMode: clickMode, language: language)
        guard clickMode != .off else {
            return OverlayFooterHint(keys: [], accessibilityText: text)
        }
        var keys: [String] = []
        if hasItems {
            keys.append("↑↓")
            if !readOnly, mode == .global || clickMode == .singleJump {
                keys.append("↩")
            }
        }
        keys.append("⎋")
        return OverlayFooterHint(keys: keys, accessibilityText: text)
    }

    /// 横栏的“前往 ⌘⇧G”：视觉只留快捷键，文字（前往 / Go to）进 tooltip。
    public static func barShortcut(language: AppLanguage? = nil) -> OverlayFooterHint {
        OverlayFooterHint(
            keys: [OverlayBarLayout.shortcutHint],
            accessibilityText: "\(L10n.t(.overlayBarShortcutLabel, language: language)) "
                + OverlayBarLayout.shortcutHint)
    }
}

/// 同一时刻只允许一个浮层会话。面板优先：面板出现会顶掉无面板浮层；
/// 面板关闭只结束面板会话，不会误伤无面板浮层。
public struct OverlaySessionState: Equatable, Sendable {
    public enum Session: String, Equatable, Sendable {
        case panel
        case global
    }

    public private(set) var active: Session?

    public init(active: Session? = nil) {
        self.active = active
    }

    public var isGlobal: Bool { active == .global }

    /// 面板出现：无条件接管。返回被顶掉的会话（global 时调用方要收起浮层）。
    @discardableResult
    public mutating func beginPanel() -> Session? {
        let previous = active
        active = .panel
        return previous == .global ? .global : nil
    }

    /// 无面板浮层：已有任意浮层时拒绝（互斥）。
    @discardableResult
    public mutating func beginGlobal() -> Bool {
        guard active == nil else { return false }
        active = .global
        return true
    }

    /// 只结束当前会话；别的会话的关闭通知不会误伤。
    @discardableResult
    public mutating func end(_ session: Session) -> Bool {
        guard active == session else { return false }
        active = nil
        return true
    }
}

/// 浮层内的可点击控件。撤销/操作按钮最优先（否则会触发新跳转），齿轮与菜单次之，最后才是输入区与行。
public enum OverlayChromeHit: Equatable, Sendable {
    case undo
    case retry
    case copyPath
    case dismissFeedback
    case clearQuery
    case gear
    case menu
    case overflow
    case input
    case row(Int64)
    case none
}

public enum OverlayChromeHitTesting {
    public static let gearTolerance: CGFloat = 2
    public static let menuTolerance: CGFloat = 2

    /// 查询文本或输入法组词文本任一非空时，清除按钮必须可点击。
    public static func shouldEnableClearQuery(query: String, markedText: String) -> Bool {
        !query.isEmpty || !markedText.isEmpty
    }

    /// 优先级：撤销 > 重试 > 复制路径 > 关闭提示 > 清空过滤 > 齿轮/只读去设置 > 次级按钮 > `+N` 溢出按钮 > 输入区 > 行（chip 也是行）。
    /// 按钮与输入区都不得落到行命中上；标题栏内的清空过滤按钮必须先于整个标题栏输入区命中。
    public static func hit(point: CGPoint, rows: [OverlayRowRect], gear: CGRect?,
                           menu: CGRect? = nil, undo: CGRect? = nil,
                           input: CGRect? = nil, retry: CGRect? = nil,
                           copyPath: CGRect? = nil, dismissFeedback: CGRect? = nil,
                           clearQuery: CGRect? = nil, openSettings: CGRect? = nil,
                           overflow: CGRect? = nil) -> OverlayChromeHit {
        if let undo, undo.width > 0, undo.height > 0, undo.contains(point) {
            return .undo
        }
        if let retry, retry.width > 0, retry.height > 0, retry.contains(point) {
            return .retry
        }
        if let copyPath, copyPath.width > 0, copyPath.height > 0, copyPath.contains(point) {
            return .copyPath
        }
        if let dismissFeedback, dismissFeedback.width > 0, dismissFeedback.height > 0,
           dismissFeedback.contains(point) {
            return .dismissFeedback
        }
        if let clearQuery, clearQuery.width > 0, clearQuery.height > 0,
           clearQuery.insetBy(dx: -2, dy: -2).contains(point) {
            return .clearQuery
        }
        if let openSettings, openSettings.width > 0, openSettings.height > 0,
           openSettings.contains(point) {
            return .gear
        }
        if let gear, gear.width > 0, gear.height > 0,
           gear.insetBy(dx: -gearTolerance, dy: -gearTolerance).contains(point) {
            return .gear
        }
        if let menu, menu.width > 0, menu.height > 0,
           menu.insetBy(dx: -menuTolerance, dy: -menuTolerance).contains(point) {
            return .menu
        }
        if let overflow, overflow.width > 0, overflow.height > 0,
           overflow.contains(point) {
            return .overflow
        }
        if let input, input.width > 0, input.height > 0, input.contains(point) {
            return .input
        }
        if let id = OverlayRowHitTesting.hit(point: point, rows: rows) {
            return .row(id)
        }
        return .none
    }
}

/// 无面板浮层的一条候选来源（收藏 / 当前 App 记忆 / 最近）。
public struct GlobalOverlayEntry: Equatable, Sendable {
    public let path: String
    public let visits: Int
    public let lastVisited: Date?

    public init(path: String, visits: Int = 0, lastVisited: Date? = nil) {
        self.path = path
        self.visits = visits
        self.lastVisited = lastVisited
    }
}

/// 把收藏 / 当前 App 记忆 / 最近合并成浮层行（同一路径只保留一条）。
/// 排除规则同样生效：无面板浮层不能显示被排除的目录。
public enum GlobalOverlayContent {
    public static func suggestions(favorites: [GlobalOverlayEntry],
                                   appMemory: [GlobalOverlayEntry],
                                   recent: [GlobalOverlayEntry],
                                   exclusions: ExclusionRules = ExclusionRules()) -> [FolderSuggestion] {
        struct Merged {
            var path: String
            var visits: Int
            var lastVisited: Date?
            var isFavorite: Bool
            var isAppMemory: Bool
        }

        var order: [String] = []
        var byKey: [String: Merged] = [:]

        func add(_ entry: GlobalOverlayEntry, favorite: Bool, app: Bool) {
            let expanded = (entry.path as NSString).expandingTildeInPath
            let path = (expanded as NSString).standardizingPath
            guard !exclusions.isExcluded(path: path, isDirectory: true) else { return }
            let key = PathKey.normalize(path)
            if var existing = byKey[key] {
                existing.visits = max(existing.visits, entry.visits)
                if let last = entry.lastVisited,
                   last > (existing.lastVisited ?? .distantPast) {
                    existing.lastVisited = last
                }
                existing.isFavorite = existing.isFavorite || favorite
                existing.isAppMemory = existing.isAppMemory || app
                byKey[key] = existing
            } else {
                byKey[key] = Merged(path: path, visits: entry.visits,
                                    lastVisited: entry.lastVisited,
                                    isFavorite: favorite, isAppMemory: app)
                order.append(key)
            }
        }

        favorites.forEach { add($0, favorite: true, app: false) }
        appMemory.forEach { add($0, favorite: false, app: true) }
        recent.forEach { add($0, favorite: false, app: false) }

        return order.enumerated().compactMap { index, key in
            guard let merged = byKey[key] else { return nil }
            return FolderSuggestion(
                id: Int64(-1 - index),
                path: merged.path,
                displayName: (merged.path as NSString).lastPathComponent,
                score: Double(merged.visits),
                visitCount: merged.visits,
                lastVisited: merged.lastVisited,
                isFavorite: merged.isFavorite,
                isAppMemory: merged.isAppMemory && !merged.isFavorite,
                isMissing: false,
                appVisitCount: merged.isAppMemory ? merged.visits : 0
            )
        }
    }
}
