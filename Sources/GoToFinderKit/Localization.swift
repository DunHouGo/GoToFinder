import Foundation

/// 设置页固定五页。标题走本地化表；英文标题与用户约定的页面名一致。
public enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general
    case behavior
    case memory
    case permissions
    case diagnostics

    public var id: String { rawValue }

    public var titleKey: L10nKey {
        switch self {
        case .general: return .tabGeneral
        case .behavior: return .tabBehavior
        case .memory: return .tabMemory
        case .permissions: return .tabPermissions
        case .diagnostics: return .tabDiagnostics
        }
    }

    public func title(language: AppLanguage? = nil) -> String {
        L10n.t(titleKey, language: language)
    }
}

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans
    case en

    public var id: String { rawValue }

    /// 语言名称按惯例用各自母语显示，不翻译。
    public var displayName: String {
        switch self {
        case .system: return "Follow System"
        case .zhHans: return "中文"
        case .en: return "English"
        }
    }
}

public enum L10nKey: String, CaseIterable, Sendable {
    // 菜单 / 窗口
    case menuQuickSearch, menuSettings, menuOpenLogs, menuCleanupPanels, menuQuit, menuVersion, menuVersionShort
    case menuTestDialog, menuDiagnose
    case settingsWindowTitle, onboardingWindowTitle
    // 设置页
    case tabGeneral, tabBehavior, tabMemory, tabPermissions, tabDiagnostics
    case behaviorJump, behaviorSearch
    case language, languageHelp, followSystem, chinese, english
    case launchAtLogin, launchAtLoginHelp, loginEnabled, loginDisabled, loginFailed
    case showInDock, showInDockHelp
    case showFinderSidebar, showFinderSidebarHelp
    case overlayPlacement, overlayPlacementHelp
    case placementAuto, placementBottom, placementTop, placementSide
    case permissionsFilesAndFolders
    case openLoginItems, loginStatusFormat, versionLabel
    case autoJump, autoJumpHelp, targetPriority, freshnessFormat
    case freshnessLabel, overlayBarGapLabel, minutesUnit, pointsUnit
    case overlayOpacity, overlayOpacityHelp, percentUnit
    case clickMode, addressBar, addressBarHelp
    case clickSingleJump, clickDoubleJump, clickOff
    case priorityFinderFirst, priorityAppMemoryFirst, priorityFinderOnly, priorityAppMemoryOnly
    case loginApprovalNeeded, loginNotFound
    case onboardingAuthorize
    case typeToFilter, typeToFilterHelp
    case clipboardPrompt, clipboardPromptHelp
    case quickPin, quickUnpin, quickPinned
    case appDirsTitle, appDirsHelp, appDirsAdd, appDirsRemove, appDirsRestore, appDirsManage, appDirsCountFormat
    case diagnosticsTestRow, diagnosticsLogsRow, diagnosticsClearRow, actionOpen, actionStart
    case quickSearchHotkey, quickSearchHotkeyHelp
    case hotkeyRecordingPrompt, hotkeyRecordingButton
    case quickSearchInvocation, quickSearchInvocationHelp
    case invocationHotkey, invocationDoubleControl, invocationBoth
    case advancedOptions
    case scanDepthAutoFormat, scanDepthAutoHelp, scanDepthAutoUnknown
    case exclusionsButton, exclusionsHelp
    case hotkeyQuickLabel, hotkeyStatusFormat
    case hotkeyRegistered, hotkeyRegisterFailedFormat
    case hotkeyFailedAdvice, hotkeyQuickAdvice
    case hotkeyFallbackStatus
    case memoryFavoritesFormat, memoryNone, memoryManageFavorites
    case memoryFavoritesLabel, memoryRecentLabel, memoryAppLabel
    case memoryRecentFormat, memoryAppFormat, memoryFinderLabel
    case memoryClear, memoryCleared, memoryFavoritesHelp, memoryRecentHelp
    case memoryAppHelp, memoryFinderHelp
    case memoryExport, memoryExportDone, memoryExportFailed
    case memoryRetentionLabel, memoryRetentionForeverFormat, memoryRetentionDaysFormat
    case memoryPruneNow, memoryPruneDone, memoryAppsManage
    case appsSheetTitle, appsSheetHint, appsAutoJump, appsPinned, appsDefaultFolderFormat
    case favoritesSheetTitle, favoritesEmpty, favoritesUnpin, favoritesClearAll
    case permissionsAccessibility, permissionsInput
    case permissionsDetailAccessibility, permissionsDetailInput
    case permissionsGranted, permissionsRequest, permissionsSettingsButton, permissionsHelp
    case permissionsNotGranted
    case diagnosticsDiagnose
    case diagnosticsLogging, diagnosticsLoggingHelp
    case favoritesImport, favoritesImportDoneFormat, favoritesImportFailed
    case menuFavorites, menuRecent
    case overlayPreviewFormat, overlayPreviewEmpty
    case diagnosticsClearTitle, diagnosticsClearMessage, diagnosticsCleared, diagnosticsClearHelp
    case confirmCancel, confirmClear
    // 排除项
    case exclusionsTitle, exclusionsFolders, exclusionsExtensions
    case exclusionsAdd, exclusionsRemove, exclusionsRestoreDefaults
    case exclusionsFolderPlaceholder, exclusionsExtensionPlaceholder
    case exclusionsFolderHelp, exclusionsExtensionHelp, exclusionsStorageHelp
    case exclusionsDuplicateFormat, exclusionsAddedFolderFormat, exclusionsRemovedFolderFormat
    case exclusionsAddedExtensionFormat, exclusionsRemovedExtensionFormat, exclusionsRestored
    case exclusionsClose
    // 浮层
    case overlayLoading, overlayLoadingSubtitle, overlayEmptySearchFormat, overlayEmptyNoApp
    case overlayEmptyHintSearch, overlayEmptyHintNoHistory, overlayClearFilter
    case overlayUnavailableFormat, overlayIneffective, overlayRetry, overlayCopyPath
    case overlaySettingsHelp, overlayMissingFolder
    case contextRemoveFromList, contextRevealInFinder
    case contextPin, contextUnpin, contextSetAsDefault, contextSetAsDefaultFormat
    case overlayFailureClosed, overlayFailureClosedRetry, overlayFailureAuto, overlayFailureJump
    case overlayFailureNoFinderDirectory
    case overlayStatusNoFavoriteFormat
    case favoritesRemoveTitle, favoritesRemoveMessage
    case favoritesClearTitle, favoritesClearMessage
    case favoritesMissingBadge
    case favoritesReorderHint
    case overlayStatusJumpingFormat, overlayStatusJumpedFormat
    case overlayAutoJumpedFormat, overlayUndoAutoJump, overlayUndoInProgress, overlayUndoneFormat
    case overlaySecureInputSkip
    case overlayPermissionLostFormat, overlayPermissionRestored
    case overlayFooterPanelSingle, overlayFooterPanelDouble
    case overlayFooterGlobalSingle, overlayFooterGlobalDouble
    case overlayBarPlaceholder, overlayBarCurrent, overlayBarMore
    case overlayBarPinCurrent, overlayBarUnpinCurrent, overlayBarSetDefaultFormat
    case overlayBarCopyPath, overlayBarCloseOverlay, overlayBarOverflowFormat
    case overlayBarShortcutLabel
    case overlayBarGap, overlayBarGapHelp, overlayBarGapFormat
    case overlayResultsFolders, overlayResultsFiles, overlayResultsNoMatch
    case overlayResultsLoading, overlayJumpedParentFolder, overlayFilenameSelectedFormat
    case overlaySectionCurrent, overlaySectionRecent, overlaySectionFavorites, overlaySectionApp
    case overlaySectionFinderSidebar, overlaySectionResults
    // 快速搜索
    case quickEmptyNoResults, quickEmptySearchFormat, quickScope, quickFooter, quickIndexing
    case quickSearchFoldersPlaceholder, quickSearchAppsPlaceholder
    case quickFoldersMode, quickApplicationsMode, quickLaunchBadge
    case quickApplicationsEmpty, quickApplicationsEmptySearchFormat
    case quickSourceFinder, quickSourceApplication
    // 引导
    case onboardingTagline, onboardingIntro, onboardingAccessibilityDetail
    case onboardingInputDetail, onboardingPath, onboardingLocationChanged
    case onboardingLater, onboardingStart, onboardingWelcomeTitle
    // 系统弹窗
    case appDbOpenTitle, appDbOpenMessage, appAccessibilityTitle, appAccessibilityMessage
    case appAlreadyRunningTitle, appAlreadyRunningMessage
    case appReportTitle, appReportMissingTitle, appReportMissingMessage
    case appOpenReport, appOpenSettingsButton, appLaterButton, appOKButton
    case clipboardPathTitle, clipboardPathMessageFormat, clipboardPathJump
    // 跳转错误
    case errorAccessibility, errorPostEvent, errorPanelGone, errorShortcut
    case errorForm, errorReturn, errorTyping, errorNotConfirmedFormat
    case errorSecureInput, errorSuperseded
}

public enum L10n {
    public static let defaultsKey = "appLanguage"
    public static let didChangeNotification = Notification.Name("GoToFinderLanguageDidChange")

    public static func setting(defaults: UserDefaults = .standard) -> AppLanguage {
        guard let raw = defaults.string(forKey: defaultsKey),
              let value = AppLanguage(rawValue: raw) else { return .system }
        return value
    }

    public static func resolve(_ setting: AppLanguage, preferred: [String]) -> AppLanguage {
        switch setting {
        case .zhHans: return .zhHans
        case .en: return .en
        case .system:
            let first = preferred.first ?? "en"
            return first.hasPrefix("zh") ? .zhHans : .en
        }
    }

    public static func currentLanguage(defaults: UserDefaults = .standard,
                                       preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        resolve(setting(defaults: defaults), preferred: preferred)
    }

    public static func t(_ key: L10nKey, language: AppLanguage? = nil) -> String {
        translation(for: key, language: language ?? currentLanguage())
    }

    public static func format(_ key: L10nKey, language: AppLanguage? = nil,
                              _ arguments: CVarArg...) -> String {
        String(format: t(key, language: language), arguments: arguments)
    }

    public static func allTranslations(for language: AppLanguage) -> [L10nKey: String] {
        var result: [L10nKey: String] = [:]
        result.reserveCapacity(L10nKey.allCases.count)
        for key in L10nKey.allCases {
            result[key] = translation(for: key, language: language)
        }
        return result
    }

    /// 两套语言各自穷举 switch：漏 key 会编译失败，不会回退成 key 字面量。
    public static func translation(for key: L10nKey, language: AppLanguage) -> String {
        switch language {
        case .zhHans: return zhHans(key)
        case .en: return en(key)
        case .system: return translation(for: key, language: currentLanguage())
        }
    }

    private static func zhHans(_ key: L10nKey) -> String {
        switch key {
        case .menuQuickSearch: return "快速搜索…"
        case .menuSettings: return "设置…"
        case .menuOpenLogs: return "打开日志目录"
        case .menuCleanupPanels: return "清理遗留面板"
        case .menuQuit: return "退出 GoToFinder"
        case .menuVersion: return "版本 %@"
        case .menuVersionShort: return "版本"
        case .menuTestDialog: return "打开测试对话框"
        case .menuDiagnose: return "诊断前台对话框（3 秒）"
        case .settingsWindowTitle: return "GoToFinder 设置"
        case .onboardingWindowTitle: return "欢迎使用 GoToFinder"
        case .tabGeneral: return "通用"
        case .tabBehavior: return "行为"
        case .tabMemory: return "记忆"
        case .tabPermissions: return "权限"
        case .tabDiagnostics: return "诊断"
        case .behaviorJump: return "跳转"
        case .behaviorSearch: return "搜索"
        case .language: return "语言"
        case .languageHelp: return "切换后立即生效，引导页与菜单也会同步。"
        case .followSystem: return "跟随系统"
        case .chinese: return "中文"
        case .english: return "English"
        case .launchAtLogin: return "登录时启动"
        case .launchAtLoginHelp: return "使用 SMAppService，需要 App 位于 /Applications。"
        case .showInDock: return "在 Dock 中显示"
        case .showInDockHelp: return "菜单栏图标被 Hidden Bar/Bartender 折叠时，可从 Dock 或 ⌘Tab 进入；立即生效。"
        case .showFinderSidebar: return "显示 Finder 侧边栏收藏"
        case .showFinderSidebarHelp: return "浮层的 FINDER SIDEBAR 分组，随 Finder 侧边栏变化自动同步；读取需要完全磁盘访问。"
        case .permissionsFilesAndFolders: return "文件与文件夹访问（可选）"
        case .loginEnabled: return "已启用"
        case .loginDisabled: return "未启用"
        case .loginFailed: return "注册失败"
        case .openLoginItems: return "打开登录项设置"
        case .loginStatusFormat: return "状态：%@"
        case .versionLabel: return "版本"
        case .autoJump: return "自动跳转"
        case .autoJumpHelp: return "打开面板时按最近使用的目录直接跳转。"
        case .targetPriority: return "目标优先级"
        case .freshnessFormat: return "Finder 目录时效 %d 分钟"
        case .freshnessLabel: return "Finder 目录时效"
        case .overlayBarGapLabel: return "与面板的间距"
        case .overlayOpacity: return "浮层背景不透明度"
        case .overlayOpacityHelp: return "只调整浮层背景，文字与图标保持不透明；下限按当前外观的对比度自动夹紧。"
        case .percentUnit: return "%"
        case .minutesUnit: return "分钟"
        case .pointsUnit: return "pt"
        case .clickMode: return "点击方式"
        case .addressBar: return "跳转时显示地址栏"
        case .addressBarHelp: return "关闭时常用位置直接跳转，其它目录的系统地址表单会尽快提交。"
        case .clickSingleJump: return "单击即跳转"
        case .clickDoubleJump: return "单击选中 · 双击跳转"
        case .clickOff: return "隐藏跳转栏"
        case .priorityFinderFirst: return "Finder 目录优先"
        case .priorityAppMemoryFirst: return "App 记忆优先"
        case .priorityFinderOnly: return "只用 Finder 目录"
        case .priorityAppMemoryOnly: return "只用 App 记忆"
        case .loginApprovalNeeded: return "等待系统批准"
        case .loginNotFound: return "登录项不可用"
        case .onboardingAuthorize: return "授权"
        case .typeToFilter: return "输入即过滤面板"
        case .typeToFilterHelp: return "同时过滤浮层候选与面板文件列表；关闭后只过滤候选。"
        case .clipboardPrompt: return "剪贴板路径询问"
        case .clipboardPromptHelp: return "开启后，唤起浮层时读取剪贴板，检测到路径时询问是否跳转；关闭时不读剪贴板。"
        case .appDirsTitle: return "App 启动目录"
        case .appDirsHelp: return "快速搜索 App 模式默认扫描系统与家目录的 Applications；这里可额外添加目录（如外置硬盘上的 App 目录）。"
        case .appDirsAdd: return "添加目录…"
        case .appDirsRemove: return "删除"
        case .appDirsRestore: return "恢复默认"
        case .appDirsManage: return "管理…"
        case .appDirsCountFormat: return "另加 %d 个"
        case .diagnosticsTestRow: return "测试对话框"
        case .diagnosticsLogsRow: return "日志目录"
        case .diagnosticsClearRow: return "本地历史"
        case .actionOpen: return "打开"
        case .actionStart: return "开始"
        case .quickSearchHotkey: return "快速搜索快捷键"
        case .quickSearchHotkeyHelp: return "点一下按钮，按下任意组合（需含 ⌘/⌥/⌃）；Esc 取消。被占用时保留原键。"
        case .hotkeyRecordingPrompt: return "按下新组合…"
        case .hotkeyRecordingButton: return "录制中…"
        case .quickSearchInvocation: return "唤起方式"
        case .quickSearchInvocationHelp: return "选择用热键、双击 Ctrl，或两者都能唤起快速搜索。"
        case .invocationHotkey: return "仅热键"
        case .invocationDoubleControl: return "仅双击 Ctrl"
        case .invocationBoth: return "热键 + 双击 Ctrl"
        case .advancedOptions: return "高级"
        case .scanDepthAutoFormat: return "Finder 扫描深度：自动（当前 %d 层）"
        case .scanDepthAutoHelp: return "按当前目录规模自动选 1–3 层；旧的手工深度只作为上限。"
        case .scanDepthAutoUnknown: return "Finder 扫描深度：自动（暂无 Finder 目录）"
        case .exclusionsButton: return "排除目录与后缀…"
        case .exclusionsHelp: return "命中后整棵子树不参与搜索；后缀只对文件生效。"
        case .hotkeyQuickLabel: return "快速搜索"
        case .hotkeyStatusFormat: return "%@：%@ · %@"
        case .hotkeyRegistered: return "已注册"
        case .hotkeyRegisterFailedFormat: return "register=%d"
        case .hotkeyFailedAdvice: return "注册失败，建议改用 %@。"
        case .hotkeyQuickAdvice: return "该组合可能被其他 App 占用（如 Raycast、Alfred 的事件监听），请换一个预设。"
        case .hotkeyFallbackStatus: return "已启用兼容监听兜底"
        case .memoryFavoritesFormat: return "%d 个收藏"
        case .memoryNone: return "暂无"
        case .memoryManageFavorites: return "管理收藏…"
        case .memoryFavoritesLabel: return "收藏"
        case .memoryRecentLabel: return "最近目录"
        case .memoryAppLabel: return "按 App 记忆"
        case .memoryRecentFormat: return "%d 个目录 · %d 次访问"
        case .memoryAppFormat: return "%d 个 App"
        case .memoryFinderLabel: return "Finder"
        case .memoryClear: return "清除"
        case .memoryCleared: return "已清除"
        case .memoryFavoritesHelp: return "收藏跨 App 生效，显示在 APP / RECENT 分组之前。"
        case .memoryRecentHelp: return "最近目录来自跳转记录。"
        case .memoryAppHelp: return "每个 App 记录最后一次跳转目录。"
        case .memoryFinderHelp: return "最近在 Finder 激活的目录。"
        case .memoryExport: return "导出 JSON…"
        case .memoryExportDone: return "已导出 JSON"
        case .memoryExportFailed: return "导出失败"
        case .memoryRetentionLabel: return "保留周期"
        case .memoryRetentionForeverFormat: return "永久保留"
        case .memoryRetentionDaysFormat: return "保留 %d 天"
        case .memoryPruneNow: return "立即清理"
        case .memoryPruneDone: return "已清理过期历史"
        case .memoryAppsManage: return "管理 App 记忆…"
        case .appsSheetTitle: return "按 App 记忆"
        case .appsSheetHint: return "每个 App 记住最后一次跳转目录；可单独关闭该 App 的自动跳转或固定其记忆。"
        case .appsAutoJump: return "自动跳转"
        case .appsPinned: return "固定记忆"
        case .appsDefaultFolderFormat: return "默认目录：%@"
        case .diagnosticsLogging: return "写入诊断日志"
        case .diagnosticsLoggingHelp: return "关闭后不再写日志文件，已生成的日志保留。"
        case .menuFavorites: return "收藏"
        case .menuRecent: return "最近目录"
        case .favoritesImport: return "从 Finder 导入…"
        case .favoritesImportDoneFormat: return "已导入 %d 个收藏"
        case .favoritesImportFailed: return "导入失败：文件无法解析"
        case .overlayPreviewFormat: return "目录：%@"
        case .overlayPreviewEmpty: return "没有可预览的目录"
        case .favoritesSheetTitle: return "收藏目录"
        case .favoritesEmpty: return "还没有收藏。右键跳转行即可 Pin。"
        case .favoritesUnpin: return "取消收藏"
        case .favoritesClearAll: return "清空收藏"
        case .permissionsAccessibility: return "辅助功能"
        case .permissionsInput: return "输入监控"
        case .permissionsDetailAccessibility: return "读取文件对话框与按钮。"
        case .permissionsDetailInput: return "合成 ⌘⇧G 与键盘输入。"
        case .permissionsGranted: return "已授权"
        case .permissionsNotGranted: return "未授权"
        case .permissionsRequest: return "授权"
        case .permissionsSettingsButton: return "设置"
        case .permissionsHelp: return "授权后需重启 GoToFinder 才会重新监听。"
        case .diagnosticsDiagnose: return "诊断前台对话框（3 秒）"
        case .diagnosticsClearTitle: return "清空本地历史？"
        case .diagnosticsClearMessage: return "最近目录、按 App 记忆、Finder 目录与 App 启动记录都会被删除，收藏和置顶保留。此操作不可撤销。"
        case .diagnosticsCleared: return "已清空本地历史"
        case .diagnosticsClearHelp: return "数据库文件保留，内容删除；收藏不受影响。"
        case .confirmCancel: return "取消"
        case .confirmClear: return "清空"
        case .exclusionsTitle: return "排除目录与后缀"
        case .exclusionsFolders: return "排除目录"
        case .exclusionsExtensions: return "排除后缀"
        case .exclusionsAdd: return "添加"
        case .exclusionsRemove: return "删除"
        case .exclusionsRestoreDefaults: return "恢复默认"
        case .exclusionsFolderPlaceholder: return "/路径 或 ~/路径 或目录名"
        case .exclusionsExtensionPlaceholder: return ".zip"
        case .exclusionsFolderHelp: return "以 / 或 ~ 开头按绝对前缀；裸名字匹配任意层级同名目录。"
        case .exclusionsExtensionHelp: return "大小写不敏感，只对文件生效，支持 a.tar.gz。"
        case .exclusionsStorageHelp: return "保存在 UserDefaults，修改立即生效。"
        case .exclusionsDuplicateFormat: return "%@ 已存在"
        case .exclusionsAddedFolderFormat: return "已添加目录 %@"
        case .exclusionsRemovedFolderFormat: return "已删除目录 %@"
        case .exclusionsAddedExtensionFormat: return "已添加后缀 %@"
        case .exclusionsRemovedExtensionFormat: return "已删除后缀 %@"
        case .exclusionsRestored: return "已恢复默认排除项"
        case .exclusionsClose: return "关闭"
        case .overlayLoading: return "正在读取这个 App 的目录记录…"
        case .overlayLoadingSubtitle: return "首次使用这个 App 时会稍慢一点。"
        case .overlayEmptySearchFormat: return "没有匹配“%@”的目录"
        case .overlayEmptyNoApp: return "这个 App 还没有记录"
        case .overlayEmptyHintSearch: return "按 Esc 清空过滤，或退格改一个字。"
        case .overlayEmptyHintNoHistory: return "跳转一次后，这里会出现你最近去过的目录。"
        case .overlayClearFilter: return "清空过滤"
        case .overlayUnavailableFormat: return "目录已不存在：%@"
        case .overlayIneffective: return "未生效"
        case .overlayRetry: return "重试"
        case .overlayCopyPath: return "复制路径"
        case .overlaySettingsHelp: return "设置…"
        case .overlayMissingFolder: return "目录不存在"
        case .contextRemoveFromList: return "从列表移除"
        case .contextPin: return "收藏此文件夹"
        case .contextUnpin: return "取消收藏"
        case .contextSetAsDefault: return "设为默认目录"
        case .contextSetAsDefaultFormat: return "设为 %@ 的默认目录"
        case .contextRevealInFinder: return "在 Finder 中显示"
        case .overlayFailureClosed: return "对话框已关闭，无法跳转。"
        case .overlayFailureNoFinderDirectory: return "Finder 当前目录不可用。"
        case .overlayStatusNoFavoriteFormat: return "没有第 %d 个收藏。"
        case .favoritesRemoveTitle: return "移除收藏？"
        case .favoritesRemoveMessage: return "只会从收藏列表中移除，不会删除目录本身。"
        case .favoritesClearTitle: return "清空全部收藏？"
        case .favoritesClearMessage: return "只会清空收藏列表，不会删除任何目录。"
        case .favoritesMissingBadge: return "目录已失效"
        case .favoritesReorderHint: return "拖动行可调整 ⌃1–9 的顺序"
        case .overlayFailureClosedRetry: return "对话框已关闭，无法重试。"
        case .overlayFailureAuto: return "自动跳转失败"
        case .overlayFailureJump: return "跳转未生效"
        case .overlayStatusJumpingFormat: return "正在跳转到 %@…"
        case .overlayStatusJumpedFormat: return "已跳转到 %@"
        case .overlayAutoJumpedFormat: return "已自动跳到 %@（3 秒内可撤销）"
        case .overlayUndoAutoJump: return "撤销"
        case .overlayUndoInProgress: return "正在撤销自动跳转…"
        case .overlayUndoneFormat: return "已撤销，回到 %@"
        case .overlaySecureInputSkip: return "安全输入已开启，已跳过自动跳转"
        case .overlayPermissionLostFormat: return "跳转已暂停：%@（浮层只读）"
        case .overlayPermissionRestored: return "权限已恢复，可以继续跳转"
        case .overlayFooterPanelSingle: return "单击跳转 · ↑↓ 选择 · Return 打开 · Esc 关闭"
        case .overlayFooterPanelDouble: return "单击选中 · 双击跳转 · ↑↓ 选择 · Esc 关闭"
        case .overlayFooterGlobalSingle: return "单击在 Finder 中打开该目录 · ↑↓ 选择\nReturn 打开 · Esc 关闭"
        case .overlayFooterGlobalDouble: return "单击选中 · 双击在 Finder 中打开该目录\n↑↓ 选择 · Return 打开 · Esc 关闭"
        case .overlayPlacement: return "浮层位置"
        case .overlayPlacementHelp: return "自动：优先贴到对话框下方；下方空间不足时贴到上方；上下都不够时回到侧栏。"
        case .placementAuto: return "自动"
        case .placementBottom: return "贴对话框下方"
        case .placementTop: return "贴对话框上方"
        case .placementSide: return "侧栏"
        case .overlayBarPlaceholder: return "找文件或文件夹…拼音也行"
        case .overlayBarCurrent: return "当前"
        case .overlayBarMore: return "更多操作"
        case .overlayBarPinCurrent: return "收藏此目录"
        case .overlayBarUnpinCurrent: return "取消收藏当前目录"
        case .overlayBarSetDefaultFormat: return "设为 %@ 的默认目录"
        case .overlayBarCopyPath: return "复制路径"
        case .overlayBarCloseOverlay: return "关闭浮层"
        case .overlayBarOverflowFormat: return "还有 %d 项"
        case .overlayBarShortcutLabel: return "前往"
        case .overlayBarGap: return "与面板的间距"
        case .overlayBarGapFormat: return "与面板的间距：%d pt"
        case .overlayBarGapHelp: return "横栏与文件对话框之间的距离；0 表示紧贴。"
        case .overlayResultsFolders: return "文件夹"
        case .overlayResultsFiles: return "文件"
        case .overlayResultsNoMatch: return "无匹配项"
        case .overlayResultsLoading: return "正在查找…"
        case .overlayJumpedParentFolder: return "已跳到所在文件夹"
        case .overlayFilenameSelectedFormat: return "已选中 %@"
        case .overlaySectionCurrent: return "当前"
        case .overlaySectionRecent: return "最近访问"
        case .overlaySectionFavorites: return "收藏"
        case .overlaySectionApp: return "此 App"
        case .overlaySectionFinderSidebar: return "访达边栏"
        case .overlaySectionResults: return "结果"
        case .quickEmptyNoResults: return "没有匹配的目录"
        case .quickEmptySearchFormat: return "没有匹配“%@”的目录"
        case .quickScope: return "范围：收藏 / 最近 / 该 App 记忆 / Finder 当前目录；App 模式可搜索已安装应用。"
        case .quickFooter: return "↑↓ 选择 · ⌘1/⌘2 切换 · ⌘P 置顶 · Return 打开或启动 · Esc 关闭"
        case .quickPin: return "置顶"
        case .quickUnpin: return "取消置顶"
        case .quickPinned: return "已置顶"
        case .quickIndexing: return "索引中…"
        case .quickSearchFoldersPlaceholder: return "搜索目录…"
        case .quickSearchAppsPlaceholder: return "搜索 App…"
        case .quickFoldersMode: return "目录"
        case .quickApplicationsMode: return "App"
        case .quickLaunchBadge: return "启动"
        case .quickApplicationsEmpty: return "没有匹配的 App"
        case .quickApplicationsEmptySearchFormat: return "没有匹配“%@”的 App"
        case .quickSourceFinder: return "Finder 当前目录"
        case .quickSourceApplication: return "App"
        case .onboardingTagline: return "让文件对话框记住你要去的地方"
        case .onboardingIntro: return "GoToFinder 需要两项系统权限。它不联网、不上传任何目录数据。"
        case .onboardingAccessibilityDetail: return "读取文件对话框，并把目录跳转过去。"
        case .onboardingInputDetail: return "合成 ⌘⇧G 与键盘输入。"
        case .onboardingPath: return "系统设置 → 隐私与安全性 → 辅助功能 / 输入监控。"
        case .onboardingLocationChanged: return "如果刚从 dist 移到 /Applications，旧授权可能失效，需要重新授权。"
        case .onboardingLater: return "稍后再说"
        case .onboardingStart: return "开始使用"
        case .onboardingWelcomeTitle: return "欢迎使用 GoToFinder"
        case .appDbOpenTitle: return "无法打开本地数据库"
        case .appDbOpenMessage: return "%@\nGoToFinder 仍会启动，但不会记录目录历史。"
        case .appAccessibilityTitle: return "需要辅助功能权限"
        case .appAccessibilityMessage: return "GoToFinder 需要读取文件对话框。请到系统设置的隐私与安全性中授权。"
        case .appAlreadyRunningTitle: return "GoToFinder 已在运行"
        case .appAlreadyRunningMessage: return "请使用菜单栏图标或快速搜索快捷键；本实例不会注册热键，将自动退出。"
        case .appReportTitle: return "诊断报告已生成"
        case .appReportMissingTitle: return "没有生成诊断报告"
        case .appReportMissingMessage: return "可能当前没有前台对话框，或权限不足。"
        case .appOpenReport: return "打开报告"
        case .appOpenSettingsButton: return "打开系统设置"
        case .appLaterButton: return "稍后"
        case .appOKButton: return "好"
        case .clipboardPathTitle: return "剪贴板中检测到路径"
        case .clipboardPathMessageFormat: return "剪贴板中包含路径：\n%@\n\n是否跳转到该目录？"
        case .clipboardPathJump: return "跳转"
        case .errorAccessibility: return "缺少辅助功能权限，无法读取对话框"
        case .errorPostEvent: return "缺少输入模拟权限，无法按 ⌘⇧G"
        case .errorPanelGone: return "对话框已关闭或不在前台"
        case .errorShortcut: return "合成 ⌘⇧G 失败"
        case .errorForm: return "Go to Folder 输入框未就绪"
        case .errorReturn: return "回车确认失败"
        case .errorTyping: return "Unicode 键入回退失败"
        case .errorNotConfirmedFormat: return "跳转未生效（%@）"
        case .errorSecureInput: return "安全输入已开启，已跳过跳转"
        case .errorSuperseded: return "已被新的跳转请求取代"
        }
    }

    private static func en(_ key: L10nKey) -> String {
        switch key {
        case .menuQuickSearch: return "Quick Search…"
        case .menuSettings: return "Settings…"
        case .menuOpenLogs: return "Open log folder"
        case .menuCleanupPanels: return "Clean up leftover panels"
        case .menuQuit: return "Quit GoToFinder"
        case .menuVersion: return "Version %@"
        case .menuVersionShort: return "Version"
        case .menuTestDialog: return "Open a test dialog"
        case .menuDiagnose: return "Diagnose frontmost dialog (3s)"
        case .settingsWindowTitle: return "GoToFinder Settings"
        case .onboardingWindowTitle: return "Welcome to GoToFinder"
        case .tabGeneral: return "General"
        case .tabBehavior: return "Behavior"
        case .tabMemory: return "Memory"
        case .tabPermissions: return "Permissions"
        case .tabDiagnostics: return "Diagnostics"
        case .behaviorJump: return "Jump"
        case .behaviorSearch: return "Search"
        case .language: return "Language"
        case .languageHelp: return "Applies immediately, including onboarding and menus."
        case .followSystem: return "Follow System"
        case .chinese: return "中文"
        case .english: return "English"
        case .launchAtLogin: return "Launch at login"
        case .launchAtLoginHelp: return "Uses SMAppService; the app must live in /Applications."
        case .showInDock: return "Show in Dock"
        case .showInDockHelp: return "Use the Dock or ⌘Tab when a menu bar tool folds the icon away. Applies immediately."
        case .showFinderSidebar: return "Show Finder sidebar favorites"
        case .showFinderSidebarHelp: return "FINDER SIDEBAR group in the overlay, synced with Finder. Reading it needs Full Disk Access."
        case .permissionsFilesAndFolders: return "Files and Folders Access (Optional)"
        case .loginEnabled: return "Enabled"
        case .loginDisabled: return "Disabled"
        case .loginFailed: return "Registration failed"
        case .openLoginItems: return "Open Login Items settings"
        case .loginStatusFormat: return "Status: %@"
        case .versionLabel: return "Version"
        case .autoJump: return "Auto jump"
        case .autoJumpHelp: return "Jump straight to the most recent folder when a panel opens."
        case .targetPriority: return "Target priority"
        case .freshnessFormat: return "Finder folder freshness %d min"
        case .freshnessLabel: return "Finder folder freshness"
        case .overlayBarGapLabel: return "Gap from dialog"
        case .overlayOpacity: return "Overlay background opacity"
        case .overlayOpacityHelp: return "Adjusts the overlay background only; text and icons stay opaque. The lower bound follows the contrast of the current appearance."
        case .percentUnit: return "%"
        case .minutesUnit: return "min"
        case .pointsUnit: return "pt"
        case .clickMode: return "Click mode"
        case .addressBar: return "Show address bar on jump"
        case .addressBarHelp: return "Common locations jump directly when off; other paths submit the system form as soon as ready."
        case .clickSingleJump: return "Single click jumps"
        case .clickDoubleJump: return "Click selects · double click jumps"
        case .clickOff: return "Hide the jump bar"
        case .priorityFinderFirst: return "Finder folder first"
        case .priorityAppMemoryFirst: return "App memory first"
        case .priorityFinderOnly: return "Finder folder only"
        case .priorityAppMemoryOnly: return "App memory only"
        case .loginApprovalNeeded: return "Waiting for system approval"
        case .loginNotFound: return "Login item unavailable"
        case .onboardingAuthorize: return "Authorize"
        case .typeToFilter: return "Type-to-filter the panel"
        case .typeToFilterHelp: return "Filters both the overlay and the panel list; off = overlay only."
        case .clipboardPrompt: return "Clipboard path prompt"
        case .clipboardPromptHelp: return "When on, invoking the overlay reads the clipboard and offers to jump when it holds a path. Off leaves the clipboard untouched."
        case .appDirsTitle: return "App launch directories"
        case .appDirsHelp: return "The App mode scans the system and home Applications folders by default; add extra directories here (for example apps on an external drive)."
        case .appDirsAdd: return "Add directory…"
        case .appDirsRemove: return "Remove"
        case .appDirsRestore: return "Restore defaults"
        case .appDirsManage: return "Manage…"
        case .appDirsCountFormat: return "%d extra"
        case .diagnosticsTestRow: return "Test dialog"
        case .diagnosticsLogsRow: return "Log folder"
        case .diagnosticsClearRow: return "Local history"
        case .actionOpen: return "Open"
        case .actionStart: return "Run"
        case .quickSearchHotkey: return "Quick search hotkey"
        case .quickSearchHotkeyHelp: return "Click the button and press any combination with ⌘/⌥/⌃; Esc cancels. A taken combo keeps the old key."
        case .hotkeyRecordingPrompt: return "Press a new combination…"
        case .hotkeyRecordingButton: return "Recording…"
        case .quickSearchInvocation: return "Activation"
        case .quickSearchInvocationHelp: return "Choose whether the hotkey, double-Control, or both open quick search."
        case .invocationHotkey: return "Hotkey only"
        case .invocationDoubleControl: return "Double-Control only"
        case .invocationBoth: return "Hotkey + Double-Control"
        case .advancedOptions: return "Advanced"
        case .scanDepthAutoFormat: return "Finder scan depth: auto (%d now)"
        case .scanDepthAutoHelp: return "Depth 1–3 follows the current folder size; legacy manual depth only caps it."
        case .scanDepthAutoUnknown: return "Finder scan depth: auto (no Finder folder yet)"
        case .exclusionsButton: return "Excluded folders & extensions…"
        case .exclusionsHelp: return "A match excludes the whole subtree; extensions apply to files only."
        case .hotkeyQuickLabel: return "Quick search"
        case .hotkeyStatusFormat: return "%@: %@ · %@"
        case .hotkeyRegistered: return "Registered"
        case .hotkeyRegisterFailedFormat: return "register=%d"
        case .hotkeyFailedAdvice: return "Registration failed; try %@."
        case .hotkeyQuickAdvice: return "This shortcut may be taken by another app's event monitor (Raycast, Alfred…); choose another preset."
        case .hotkeyFallbackStatus: return "fallback event monitor active"
        case .memoryFavoritesFormat: return "%d favorites"
        case .memoryNone: return "None"
        case .memoryManageFavorites: return "Manage favorites…"
        case .memoryFavoritesLabel: return "Favorites"
        case .memoryRecentLabel: return "Recent folders"
        case .memoryAppLabel: return "Per-app memory"
        case .memoryRecentFormat: return "%d folders · %d visits"
        case .memoryAppFormat: return "%d apps"
        case .memoryFinderLabel: return "Finder"
        case .memoryClear: return "Clear"
        case .memoryCleared: return "Cleared"
        case .memoryFavoritesHelp: return "Favorites are global and appear before APP / RECENT."
        case .memoryRecentHelp: return "Recent folders come from jump history."
        case .memoryAppHelp: return "Each app remembers its last jump target."
        case .memoryFinderHelp: return "The folder last activated in Finder."
        case .memoryExport: return "Export JSON…"
        case .memoryExportDone: return "JSON exported"
        case .memoryExportFailed: return "Export failed"
        case .memoryRetentionLabel: return "Retention"
        case .memoryRetentionForeverFormat: return "Keep forever"
        case .memoryRetentionDaysFormat: return "Keep %d days"
        case .memoryPruneNow: return "Prune now"
        case .memoryPruneDone: return "Expired history pruned"
        case .memoryAppsManage: return "Manage per-app memory…"
        case .appsSheetTitle: return "Per-app memory"
        case .appsSheetHint: return "Each app remembers its last jump target; disable auto-jump or pin the memory per app."
        case .appsAutoJump: return "Auto-jump"
        case .appsPinned: return "Pinned"
        case .appsDefaultFolderFormat: return "Default folder: %@"
        case .favoritesSheetTitle: return "Favorite folders"
        case .favoritesEmpty: return "No favorites yet. Right-click a row to Pin."
        case .favoritesUnpin: return "Unpin"
        case .favoritesClearAll: return "Clear all favorites"
        case .permissionsAccessibility: return "Accessibility"
        case .permissionsInput: return "Input monitoring"
        case .permissionsDetailAccessibility: return "Reads file dialogs and buttons."
        case .permissionsDetailInput: return "Synthesizes ⌘⇧G and keystrokes."
        case .permissionsGranted: return "Granted"
        case .permissionsNotGranted: return "Not granted"
        case .permissionsRequest: return "Request"
        case .permissionsSettingsButton: return "Settings"
        case .permissionsHelp: return "Restart GoToFinder after changing permissions."
        case .diagnosticsDiagnose: return "Diagnose frontmost dialog (3s)"
        case .diagnosticsLogging: return "Write diagnostic log"
        case .diagnosticsLoggingHelp: return "When off, no new log files are written; existing logs are kept."
        case .menuFavorites: return "Favorites"
        case .menuRecent: return "Recent folders"
        case .favoritesImport: return "Import from Finder…"
        case .favoritesImportDoneFormat: return "%d favorites imported"
        case .favoritesImportFailed: return "Import failed: the file could not be parsed"
        case .overlayPreviewFormat: return "Folder: %@"
        case .overlayPreviewEmpty: return "No folder to preview"
        case .diagnosticsClearTitle: return "Clear local history?"
        case .diagnosticsClearMessage: return "Recent folders, per-app memory, the Finder folder and app launch history are deleted; favorites and pins stay. This cannot be undone."
        case .diagnosticsCleared: return "Local history cleared"
        case .diagnosticsClearHelp: return "The database file stays; contents are removed. Favorites are unaffected."
        case .confirmCancel: return "Cancel"
        case .confirmClear: return "Clear"
        case .exclusionsTitle: return "Excluded folders & extensions"
        case .exclusionsFolders: return "Excluded folders"
        case .exclusionsExtensions: return "Excluded extensions"
        case .exclusionsAdd: return "Add"
        case .exclusionsRemove: return "Remove"
        case .exclusionsRestoreDefaults: return "Restore defaults"
        case .exclusionsFolderPlaceholder: return "/path, ~/path or a folder name"
        case .exclusionsExtensionPlaceholder: return ".zip"
        case .exclusionsFolderHelp: return "A / or ~ prefix matches by absolute prefix; a bare name matches at any depth."
        case .exclusionsExtensionHelp: return "Case-insensitive, files only; multi-part suffixes like a.tar.gz work."
        case .exclusionsStorageHelp: return "Stored in UserDefaults and applied immediately."
        case .exclusionsDuplicateFormat: return "%@ already exists"
        case .exclusionsAddedFolderFormat: return "Added folder %@"
        case .exclusionsRemovedFolderFormat: return "Removed folder %@"
        case .exclusionsAddedExtensionFormat: return "Added extension %@"
        case .exclusionsRemovedExtensionFormat: return "Removed extension %@"
        case .exclusionsRestored: return "Default exclusions restored"
        case .exclusionsClose: return "Close"
        case .overlayLoading: return "Reading this app's folder history…"
        case .overlayLoadingSubtitle: return "First use of this app may take a moment."
        case .overlayEmptySearchFormat: return "No folders match “%@”"
        case .overlayEmptyNoApp: return "No history for this app yet"
        case .overlayEmptyHintSearch: return "Press Esc to clear the filter, or edit a character."
        case .overlayEmptyHintNoHistory: return "After one jump, recent folders will appear here."
        case .overlayClearFilter: return "Clear filter"
        case .overlayUnavailableFormat: return "Folder no longer exists: %@"
        case .overlayIneffective: return "Not applied"
        case .overlayRetry: return "Retry"
        case .overlayCopyPath: return "Copy path"
        case .overlaySettingsHelp: return "Settings…"
        case .overlayMissingFolder: return "Folder not found"
        case .contextRemoveFromList: return "Remove from list"
        case .contextPin: return "Pin as favorite"
        case .contextUnpin: return "Unpin"
        case .contextSetAsDefault: return "Set as default"
        case .contextSetAsDefaultFormat: return "Set as default for %@"
        case .contextRevealInFinder: return "Reveal in Finder"
        case .overlayFailureClosed: return "The dialog closed; cannot jump."
        case .overlayFailureNoFinderDirectory: return "Finder's current directory is unavailable."
        case .overlayStatusNoFavoriteFormat: return "No favorite #%d."
        case .favoritesRemoveTitle: return "Remove favorite?"
        case .favoritesRemoveMessage: return "Only removes it from Favorites; the folder itself is kept."
        case .favoritesClearTitle: return "Clear all favorites?"
        case .favoritesClearMessage: return "Only clears the favorites list; no folders are deleted."
        case .favoritesMissingBadge: return "Folder missing"
        case .favoritesReorderHint: return "Drag rows to set the ⌃1–9 order"
        case .overlayFailureClosedRetry: return "The dialog closed; cannot retry."
        case .overlayFailureAuto: return "Auto jump failed"
        case .overlayFailureJump: return "Jump did not take effect"
        case .overlayStatusJumpingFormat: return "Jumping to %@…"
        case .overlayStatusJumpedFormat: return "Jumped to %@"
        case .overlayAutoJumpedFormat: return "Auto-jumped to %@ (undo within 3s)"
        case .overlayUndoAutoJump: return "Undo"
        case .overlayUndoInProgress: return "Undoing auto-jump…"
        case .overlayUndoneFormat: return "Undone, back to %@"
        case .overlaySecureInputSkip: return "Secure Input is on; auto-jump skipped"
        case .overlayPermissionLostFormat: return "Jumping paused: %@ (overlay is read-only)"
        case .overlayPermissionRestored: return "Permission restored; jumping is available again"
        case .overlayFooterPanelSingle: return "Click to jump · ↑↓ select\nReturn open · Esc close"
        case .overlayFooterPanelDouble: return "Click to select · double-click to jump\n↑↓ select · Esc close"
        case .overlayFooterGlobalSingle: return "Click to open this folder in Finder\n↑↓ select · Return open · Esc close"
        case .overlayFooterGlobalDouble: return "Click to select · double-click opens Finder\n↑↓ select · Return open · Esc close"
        case .overlayPlacement: return "Overlay position"
        case .overlayPlacementHelp: return "Automatic: below the dialog when it fits; above when the bottom is blocked; the sidebar when neither fits."
        case .placementAuto: return "Automatic"
        case .placementBottom: return "Below dialog"
        case .placementTop: return "Above dialog"
        case .placementSide: return "Sidebar"
        case .overlayBarPlaceholder: return "Find a file or folder… pinyin works"
        case .overlayBarCurrent: return "Current"
        case .overlayBarMore: return "More actions"
        case .overlayBarPinCurrent: return "Pin as favorite"
        case .overlayBarUnpinCurrent: return "Unpin current folder"
        case .overlayBarSetDefaultFormat: return "Set as default for %@"
        case .overlayBarCopyPath: return "Copy path"
        case .overlayBarCloseOverlay: return "Close overlay"
        case .overlayBarOverflowFormat: return "%d more"
        case .overlayBarShortcutLabel: return "Go to"
        case .overlayBarGap: return "Gap from dialog"
        case .overlayBarGapFormat: return "Gap from dialog: %d pt"
        case .overlayBarGapHelp: return "Distance between the overlay bar and the dialog; 0 means flush."
        case .overlayResultsFolders: return "Folders"
        case .overlayResultsFiles: return "Files"
        case .overlayResultsNoMatch: return "No matches"
        case .overlayResultsLoading: return "Searching…"
        case .overlayJumpedParentFolder: return "Jumped to the containing folder"
        case .overlayFilenameSelectedFormat: return "Selected %@"
        case .overlaySectionCurrent: return "Current"
        case .overlaySectionRecent: return "Recent"
        case .overlaySectionFavorites: return "Favorites"
        case .overlaySectionApp: return "This app"
        case .overlaySectionFinderSidebar: return "Finder Sidebar"
        case .overlaySectionResults: return "Results"
        case .quickEmptyNoResults: return "No matching folders"
        case .quickEmptySearchFormat: return "No folders match “%@”"
        case .quickScope: return "Folders include favorites, recent paths, app memory and the Finder folder. Apps mode searches installed apps."
        case .quickFooter: return "↑↓ select · ⌘1/⌘2 switch · ⌘P pin · Return open or launch · Esc close"
        case .quickPin: return "Pin to top"
        case .quickUnpin: return "Unpin"
        case .quickPinned: return "Pinned"
        case .quickIndexing: return "indexing…"
        case .quickSearchFoldersPlaceholder: return "Search folders…"
        case .quickSearchAppsPlaceholder: return "Search apps…"
        case .quickFoldersMode: return "Folders"
        case .quickApplicationsMode: return "Apps"
        case .quickLaunchBadge: return "LAUNCH"
        case .quickApplicationsEmpty: return "No matching apps"
        case .quickApplicationsEmptySearchFormat: return "No apps match “%@”"
        case .quickSourceFinder: return "Finder folder"
        case .quickSourceApplication: return "App"
        case .onboardingTagline: return "Make file dialogs remember where you want to go"
        case .onboardingIntro: return "GoToFinder needs two system permissions. It never connects to the network or uploads folder data."
        case .onboardingAccessibilityDetail: return "Reads file dialogs and jumps them to a folder."
        case .onboardingInputDetail: return "Synthesizes ⌘⇧G and keystrokes."
        case .onboardingPath: return "System Settings → Privacy & Security → Accessibility / Input Monitoring."
        case .onboardingLocationChanged: return "If the app just moved from dist to /Applications, old grants may be stale; re-authorize."
        case .onboardingLater: return "Later"
        case .onboardingStart: return "Get started"
        case .onboardingWelcomeTitle: return "Welcome to GoToFinder"
        case .appDbOpenTitle: return "Cannot open the local database"
        case .appDbOpenMessage: return "%@\nGoToFinder will still launch, but folder history will not be recorded."
        case .appAccessibilityTitle: return "Accessibility permission required"
        case .appAccessibilityMessage: return "GoToFinder needs to read file dialogs. Grant access in System Settings → Privacy & Security."
        case .appAlreadyRunningTitle: return "GoToFinder is already running"
        case .appAlreadyRunningMessage: return "Use the menu bar icon or your quick search shortcut. This instance will not register hotkeys and will exit."
        case .appReportTitle: return "Diagnostic report created"
        case .appReportMissingTitle: return "No diagnostic report created"
        case .appReportMissingMessage: return "There may be no frontmost dialog, or permissions are missing."
        case .appOpenReport: return "Open report"
        case .appOpenSettingsButton: return "Open System Settings"
        case .appLaterButton: return "Later"
        case .appOKButton: return "OK"
        case .clipboardPathTitle: return "Path found in Clipboard"
        case .clipboardPathMessageFormat: return "The clipboard contains a path:\n%@\n\nJump to this folder?"
        case .clipboardPathJump: return "Jump"
        case .errorAccessibility: return "Missing Accessibility permission; cannot read the dialog"
        case .errorPostEvent: return "Missing Input Monitoring permission; cannot press ⌘⇧G"
        case .errorPanelGone: return "The dialog closed or is no longer frontmost"
        case .errorShortcut: return "Synthesizing ⌘⇧G failed"
        case .errorForm: return "Go to Folder field is not ready"
        case .errorReturn: return "Return confirmation failed"
        case .errorTyping: return "Unicode typing fallback failed"
        case .errorNotConfirmedFormat: return "Jump did not take effect (%@)"
        case .errorSecureInput: return "Secure Input is on; jump skipped"
        case .errorSuperseded: return "Superseded by a newer jump request"
        }
    }
}
