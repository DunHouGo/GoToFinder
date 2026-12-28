import Foundation

/// 快速搜索的唤起方式：热键、双击 Ctrl，或两者都可以。
public enum QuickSearchInvocation: String, CaseIterable, Identifiable, Sendable {
    case hotkey
    case doubleControl
    case both

    public static let defaultValue: QuickSearchInvocation = .hotkey

    public var id: String { rawValue }
    public var usesHotkey: Bool { self != .doubleControl }
    public var usesDoubleControl: Bool { self != .hotkey }
}

public struct AppSettings {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 用户明确要求“正常开启”：未设置过时默认 true。
    public var autoJumpEnabled: Bool {
        get { defaults.object(forKey: "autoJumpEnabled") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "autoJumpEnabled") }
    }

    /// P0 Finder 目录的新鲜度阈值（分钟）。超过后视为过期，退回 P1 App 记忆。
    public var autoJumpFreshnessMinutes: Int {
        get {
            guard let value = defaults.object(forKey: "autoJumpFreshnessMinutes") as? Int else { return 30 }
            return min(max(value, 1), 1440)
        }
        nonmutating set { defaults.set(min(max(newValue, 1), 1440), forKey: "autoJumpFreshnessMinutes") }
    }

    public var autoJumpPriority: AutoJumpPriority {
        get {
            guard let raw = defaults.string(forKey: "autoJumpPriority"),
                  let value = AutoJumpPriority(rawValue: raw) else { return .finderFirst }
            return value
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "autoJumpPriority") }
    }

    /// 浮层交互模式。默认单击直接跳转；`off` 等价于关闭悬停预览。
    public var overlayClickMode: OverlayClickMode {
        get {
            guard let raw = defaults.string(forKey: "overlayClickMode"),
                  let value = OverlayClickMode(rawValue: raw) else {
                return .defaultValue
            }
            return value
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "overlayClickMode") }
    }

    /// 浮层位置：默认 `.auto`（空间够就贴对话框下方，否则上方，再不够退回旧侧栏）。
    public var overlayPlacementMode: OverlayPlacementMode {
        get {
            guard let raw = defaults.string(forKey: "overlayPlacementMode"),
                  let value = OverlayPlacementMode(rawValue: raw) else {
                return .defaultValue
            }
            return value
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "overlayPlacementMode") }
    }

    /// 浮层表面背景不透明度（百分比）。默认 100 = 当前观感；
    /// 外观相关的对比度下限由 `OverlaySurfaceOpacity.minimum` 在渲染/提交时再夹紧。
    public var overlaySurfaceOpacityPercent: Int {
        get {
            guard let value = defaults.object(forKey: "overlaySurfaceOpacityPercent") as? Int else {
                return 100
            }
            return min(max(value, OverlaySurfaceOpacity.allowedPercent.lowerBound),
                       OverlaySurfaceOpacity.allowedPercent.upperBound)
        }
        nonmutating set {
            defaults.set(min(max(newValue, OverlaySurfaceOpacity.allowedPercent.lowerBound),
                             OverlaySurfaceOpacity.allowedPercent.upperBound),
                         forKey: "overlaySurfaceOpacityPercent")
        }
    }

    /// 剪贴板路径询问：唤起浮层时读一次剪贴板并弹窗确认是否跳转。
    /// 读系统剪贴板属于隐私敏感行为，必须由用户显式开启（默认关）。
    public var clipboardPathPromptEnabled: Bool {
        get { defaults.object(forKey: "clipboardPathPromptEnabled") as? Bool ?? false }
        nonmutating set { defaults.set(newValue, forKey: "clipboardPathPromptEnabled") }
    }

    /// 每天向 GitHub 查一次有没有新版本。默认开启，可在设置里关闭。
    public var automaticUpdateCheck: Bool {
        get { defaults.object(forKey: "automaticUpdateCheck") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "automaticUpdateCheck") }
    }

    public var lastUpdateCheck: Date? {
        get { defaults.object(forKey: "lastUpdateCheck") as? Date }
        nonmutating set { defaults.set(newValue, forKey: "lastUpdateCheck") }
    }

    /// 跳转时是否显示 Go to Folder 地址栏（表单）。
    /// 关闭（默认）：标准位置先在面板侧边栏直接选中（零表单）；其余目录仍走表单，
    /// 并快速检测焦点、尽快提交。实测 macOS 不允许可靠地最小化或移走该系统表单。
    public var jumpShowsAddressBar: Bool {
        get { defaults.object(forKey: "jumpShowsAddressBar") as? Bool ?? false }
        nonmutating set { defaults.set(newValue, forKey: "jumpShowsAddressBar") }
    }

    public var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: "hasCompletedOnboarding") }
        nonmutating set { defaults.set(newValue, forKey: "hasCompletedOnboarding") }
    }

    /// 浮层里输入普通字符时，同时写入面板自身搜索框，让文件列表同步过滤（Listary 的“输入即搜”）。
    public var typeToFilterPanel: Bool {
        get { defaults.object(forKey: "typeToFilterPanel") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "typeToFilterPanel") }
    }

    /// 唯一的全局热键。用户可录制任意组合；旧预设值（`optionSpace` 等）仍可读，
    /// 第一次写入新值时升级为 v2 编码。
    public var quickSearchHotkeyBinding: HotkeyBinding {
        get { HotkeyBinding.decode(defaults.string(forKey: "quickSearchHotkey")) ?? .defaultValue }
        nonmutating set { defaults.set(newValue.encoded, forKey: "quickSearchHotkey") }
    }

    /// 快速搜索的唤起方式。旧版是「热键常开 + 可选双击 Ctrl」两个独立入口，
    /// 这里合并成一个单选；迁移时 `quickSearchDoubleControl=true` 映射为 `.both`，
    /// 保证原来的热键不会被静默关掉。
    public var quickSearchInvocation: QuickSearchInvocation {
        get {
            guard let raw = defaults.string(forKey: "quickSearchInvocation"),
                  let value = QuickSearchInvocation(rawValue: raw) else {
                return legacyQuickSearchInvocation()
            }
            return value
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "quickSearchInvocation") }
    }

    private func legacyQuickSearchInvocation() -> QuickSearchInvocation {
        (defaults.object(forKey: "quickSearchDoubleControl") as? Bool) == true ? .both : .hotkey
    }

    /// 一次性把旧键映射到新键并清掉旧键；重复执行不改变结果。
    /// 新键是脏数据（类型对不上/未知枚举值）时按旧键或默认值重写，避免设置页显示空选中。
    public func migrateLegacySettings() {
        let current = defaults.string(forKey: "quickSearchInvocation")
        if current == nil || QuickSearchInvocation(rawValue: current!) == nil {
            quickSearchInvocation = legacyQuickSearchInvocation()
        }
        defaults.removeObject(forKey: "quickSearchDoubleControl")

        // 两个热键合并：保留快速搜索热键。旧的无面板浮层热键只在快速搜索热键
        // 没有有效值时迁移过来（修饰键不变、键位换成 Space），随后删除旧键。
        let quickIsValid = HotkeyBinding.decode(defaults.string(forKey: "quickSearchHotkey")) != nil
        if !quickIsValid,
           let legacyOverlay = defaults.string(forKey: "globalOverlayHotkey"),
           let mapped = HotkeyMerge.quickSearchPreset(forLegacyOverlay: legacyOverlay) {
            defaults.set(HotkeyBinding(keyCode: mapped.keyCode,
                                       modifiers: mapped.requiredModifiers).encoded,
                         forKey: "quickSearchHotkey")
        }
        defaults.removeObject(forKey: "globalOverlayHotkey")
    }

    /// Finder 目录的扫描深度已改为自动（见 `ScanDepthPolicy`）。
    /// 旧版用户手工调过的值保留为上限，避免升级后扫描突然变深；脏值一律视为未设置。
    public var legacyScanDepthCap: Int? {
        guard let raw = defaults.object(forKey: "quickSearchScanDepth"),
              let value = raw as? Int else { return nil }
        return min(max(value, 1), 3)
    }

    /// 是否常驻 Dock。默认关闭；开启后 activationPolicy 变为 `.regular`，
    /// 菜单栏图标被第三方工具折叠时仍可从 Dock / Cmd+Tab 进入。
    public var showInDock: Bool {
        get { defaults.object(forKey: "showInDock") as? Bool ?? false }
        nonmutating set { defaults.set(newValue, forKey: "showInDock") }
    }

    /// 浮层里是否显示 FINDER SIDEBAR 分组（Finder 侧边栏收藏）。默认开。
    public var showFinderSidebar: Bool {
        get { defaults.object(forKey: "showFinderSidebar") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "showFinderSidebar") }
    }

    /// 诊断日志开关。默认开启；关闭后不再写 `~/Library/Logs/GoToFinder`。
    public var diagnosticsEnabled: Bool {
        get { defaults.object(forKey: "diagnosticsEnabled") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "diagnosticsEnabled") }
    }

    /// 历史访问保留天数。默认 30；`0` 表示永久保留。
    public var historyRetentionDays: Int {
        get {
            guard let value = defaults.object(forKey: "historyRetentionDays") as? Int else { return 30 }
            return max(value, 0)
        }
        nonmutating set { defaults.set(max(newValue, 0), forKey: "historyRetentionDays") }
    }
}
