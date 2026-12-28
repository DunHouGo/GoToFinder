import SwiftUI
import AppKit
import GoToFinderKit

/// 设置页：五个固定 tab，每页一屏可见、不滚动。
/// 文案全部走 `L10n`；语言切换写回 UserDefaults 后立即重绘，并广播给菜单/浮层。
struct SettingsView: View {
    @AppStorage("autoJumpEnabled") private var autoJump = true
    @AppStorage("autoJumpFreshnessMinutes") private var freshnessMinutes = 30
    @AppStorage("autoJumpPriority") private var priorityRaw = AutoJumpPriority.finderFirst.rawValue
    @AppStorage("overlayClickMode") private var clickModeRaw = OverlayClickMode.defaultValue.rawValue
    @AppStorage("overlayPlacementMode") private var placementModeRaw = OverlayPlacementMode.defaultValue.rawValue
    @AppStorage("overlaySurfaceOpacityPercent") private var surfaceOpacityPercent = 100
    @AppStorage("jumpShowsAddressBar") private var showAddressBar = false
    @AppStorage("typeToFilterPanel") private var typeToFilterPanel = true
    @AppStorage("clipboardPathPromptEnabled") private var clipboardPromptEnabled = false
    @AppStorage("quickSearchInvocation") private var quickSearchInvocationRaw = QuickSearchInvocation.defaultValue.rawValue
    @AppStorage("appLanguage") private var languageRaw = AppLanguage.system.rawValue
    @AppStorage("showInDock") private var showInDock = false
    @AppStorage("automaticUpdateCheck") private var automaticUpdateCheck = true
    @State private var updateStatus = ""
    @State private var updateAvailable = false
    @AppStorage("showFinderSidebar") private var showFinderSidebar = true
    @AppStorage("diagnosticsEnabled") private var diagnosticsEnabled = true
    @AppStorage("historyRetentionDays") private var retentionDays = 30

    @State private var selectedTab = SettingsTab.general
    @State private var behaviorTab = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var axTrusted = Permissions.accessibilityTrusted
    @State private var postEventTrusted = Permissions.postEventTrusted
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var fdaStatus: FDAStatus = .unknown
    @State private var quickHotKeyStatus = ""
    @State private var hotkeyRecording = false
    @State private var hotkeyMessage: String?
    @State private var hotkeyMonitor: Any?
    @State private var autoScanDepthLabel = ""
    @State private var note: String?
    @State private var showClearConfirm = false
    @State private var showFavorites = false
    @State private var showExclusions = false
    @State private var showApps = false
    @State private var showAppRoots = false
    @State private var appRoots: [AppSearchRootEntry] = []
    @State private var appRows: [AppMemoryRow] = []
    @State private var memory: SQLiteStore.MemorySummary?
    @State private var favorites: [FavoriteRow] = []

    var onTestPanel: () -> Void
    var onDiagnose: () -> Void
    var onClearData: () -> Void
    var loadMemory: () -> SQLiteStore.MemorySummary?
    var onClearRecent: () -> Void
    var onClearAppMemory: () -> Void
    var onClearFinderMemory: () -> Void
    var loadFavorites: () -> [FavoriteRow]
    var onUnpinFavorite: (String) -> Void
    var onClearFavorites: () -> Void
    var onReorderFavorites: ([String]) -> Void
    var onImportFavorites: (Data) throws -> Int
    var loadAppMemory: () -> [AppMemoryRow]
    var onSetAppAutoJump: (String, Bool) -> Void
    var onSetAppPinned: (String, Bool) -> Void
    var exportMemoryJSON: () throws -> Data
    var onPruneHistory: (Int) -> Void
    var loadQuickSearchHotKeyStatus: () -> String
    /// 当前热键的显示名（录制按钮的标题）。
    var loadQuickSearchHotkeyName: () -> String
    /// 录制结果落盘并立即重注册；返回 nil 表示成功，否则是系统给出的失败原因。
    var onRecordQuickSearchHotkey: (HotkeyBinding) -> String?
    /// 只读展示当前 Finder 目录的自动扫描档位。
    var loadAutoScanDepthLabel: () -> String
    /// 完全磁盘访问状态来自一次真实 sfl4 读取，不猜 TCC。
    var loadFDAStatus: () -> FDAStatus = { .unknown }
    /// App 启动目录列表（系统内置 + 用户添加，含失效标记）。
    var loadAppRoots: () -> [AppSearchRootEntry] = { [] }
    var onAddAppRoot: (String) -> Void = { _ in }
    var onRemoveAppRoot: (String) -> Void = { _ in }
    var onResetAppRoots: () -> Void = {}
    var onSetShowInDock: (Bool) -> Void
    /// 升级检测：当前状态文字与是否有新版；按钮按状态执行检查或打开下载页。
    var loadUpdateState: () -> (text: String, available: Bool) = { ("", false) }
    var onUpdateAction: () -> Void = {}
    /// 写入 UserDefaults 后同步通知 App 层执行 `SettingsChangePlan`，不再依赖隐式通知。
    var onSettingChanged: (String) -> Void = { _ in }
    /// 拖动滑竿时的实时预览：只改内存里的浮层模型，不写盘；松手才提交。
    var onPreviewOverlayOpacity: (Int) -> Void = { _ in }
    var initialTab: SettingsTab = .general
    var initialBehaviorTab: Int = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var language: AppLanguage { AppLanguage(rawValue: languageRaw) ?? .system }
    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }

    /// 所有设置写入都经过这里：先落 UserDefaults，再按 key 触发运行时动作。
    private func liveBinding<T>(_ key: String, _ binding: Binding<T>) -> Binding<T> {
        Binding(
            get: { binding.wrappedValue },
            set: { newValue in
                binding.wrappedValue = newValue
                onSettingChanged(key)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedTab) {
                generalPage
                    .tag(SettingsTab.general)
                    .tabItem { Label(t(.tabGeneral), systemImage: "gearshape") }
                behaviorPage
                    .tag(SettingsTab.behavior)
                    .tabItem { Label(t(.tabBehavior), systemImage: "cursorarrow.click") }
                memoryPage
                    .tag(SettingsTab.memory)
                    .tabItem { Label(t(.tabMemory), systemImage: "clock.arrow.circlepath") }
                permissionsPage
                    .tag(SettingsTab.permissions)
                    .tabItem { Label(t(.tabPermissions), systemImage: "lock.shield") }
                diagnosticsPage
                    .tag(SettingsTab.diagnostics)
                    .tabItem { Label(t(.tabDiagnostics), systemImage: "stethoscope") }
            }
            .padding(.top, 6)

            if let note {
                footerNote(note)
            }
        }
        .frame(width: SettingsMetrics.windowWidth, height: SettingsMetrics.windowHeight)
        .onAppear {
            selectedTab = initialTab
            behaviorTab = initialBehaviorTab
            memory = loadMemory()
            favorites = loadFavorites()
            appRows = loadAppMemory()
            refreshLoginItem()
            refreshHotKeys()
            autoScanDepthLabel = loadAutoScanDepthLabel()
            appRoots = loadAppRoots()
            refreshUpdateState()
        }
        .onReceive(ticker) { _ in
            axTrusted = Permissions.accessibilityTrusted
            postEventTrusted = Permissions.postEventTrusted
            fdaStatus = loadFDAStatus()
            refreshLoginItem()
            refreshHotKeys()
            refreshUpdateState()
        }
        .onDisappear { stopHotkeyRecording() }
        .sheet(isPresented: $showExclusions) {
            ExclusionsSheet(language: language,
                            onClose: { showExclusions = false },
                            onChange: { onSettingChanged(SettingsChangePlan.exclusionsKey) })
        }
        .sheet(isPresented: $showFavorites) {
            FavoritesSheet(rows: favorites, language: language,
                           onUnpin: { path in
                               onUnpinFavorite(path)
                               reloadFavorites()
                               note = t(.memoryCleared)
                           },
                           onReorder: { paths in
                               onReorderFavorites(paths)
                               reloadFavorites()
                           },
                           onClearAll: {
                               onClearFavorites()
                               reloadFavorites()
                               note = t(.favoritesClearAll)
                           },
                           onImport: { importFavorites() },
                           onClose: { showFavorites = false })
        }
        .sheet(isPresented: $showAppRoots) {
            AppRootsSheet(language: language,
                          load: loadAppRoots,
                          add: onAddAppRoot,
                          remove: onRemoveAppRoot,
                          reset: onResetAppRoots,
                          onChange: {
                              appRoots = loadAppRoots()
                              onSettingChanged(AppSearchRootsStore.settingsKey)
                          },
                          onClose: { showAppRoots = false })
        }
        .sheet(isPresented: $showApps) {
            AppsSheet(rows: appRows, language: language,
                      onSetAutoJump: { bundleID, enabled in
                          onSetAppAutoJump(bundleID, enabled)
                          appRows = loadAppMemory()
                      },
                      onSetPinned: { bundleID, pinned in
                          onSetAppPinned(bundleID, pinned)
                          appRows = loadAppMemory()
                      },
                      onClose: { showApps = false })
        }
        .alert(t(.diagnosticsClearTitle), isPresented: $showClearConfirm) {
            Button(t(.confirmCancel), role: .cancel) {}
            Button(t(.confirmClear), role: .destructive) {
                onClearData()
                memory = loadMemory()
                favorites = loadFavorites()
                note = t(.diagnosticsCleared)
            }
        } message: {
            Text(t(.diagnosticsClearMessage))
        }
    }

    // MARK: - General

    private var generalPage: some View {
        settingsPane {
            SettingsCard {
                SettingsRow(t(.language), help: t(.languageHelp)) {
                    Picker("", selection: languageBinding) {
                        ForEach(AppLanguage.allCases) { value in
                            Text(value.displayName).tag(value.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                settingsDivider
                SettingsRow(t(.launchAtLogin), help: t(.launchAtLoginHelp)) {
                    HStack(spacing: 8) {
                        if LaunchAtLogin.status == .requiresApproval {
                            Button(t(.openLoginItems)) { LaunchAtLogin.openLoginItemsSettings() }
                                .controlSize(.small)
                        }
                        Text(loginStatusText)
                            .font(.system(size: SettingsTypography.size(for: .caption)))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Toggle("", isOn: launchBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .accessibilityLabel(t(.launchAtLogin))
                    }
                }
                settingsDivider
                SettingsRow(t(.showInDock), help: t(.showInDockHelp)) {
                    Toggle("", isOn: dockBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.showInDock))
                }
                settingsDivider
                SettingsRow(t(.updateAutomatic), help: t(.updateAutomaticHelp)) {
                    Toggle("", isOn: $automaticUpdateCheck)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.updateAutomatic))
                }
                settingsDivider
                SettingsRow(t(.versionLabel)) {
                    HStack(spacing: 8) {
                        Text(appVersion).foregroundStyle(.secondary)
                        if !updateStatus.isEmpty {
                            Text(updateStatus)
                                .font(.system(size: SettingsTypography.size(for: .caption)))
                                .foregroundStyle(.secondary)
                        }
                        Button(t(updateAvailable ? .updateDownload : .updateCheck)) {
                            onUpdateAction()
                            refreshUpdateState()
                        }
                        .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var overlaySurfaceTone: OverlaySurfaceTone {
        colorScheme == .dark ? .dark : .light
    }

    /// 不透明度下限由当前外观与 Increase Contrast 反算，不是固定 50%。
    private var overlayOpacityMinimumPercent: Int {
        OverlaySurfaceOpacity.minimumPercent(tone: overlaySurfaceTone,
                                             increaseContrast: colorSchemeContrast == .increased)
    }

    /// 存储值可能低于当前外观的下限（例如换了深/浅外观），显示与提交都按新下限夹紧。
    private var effectiveSurfaceOpacityPercent: Int {
        min(max(surfaceOpacityPercent, overlayOpacityMinimumPercent), 100)
    }

    private var languageBinding: Binding<String> {
        Binding(
            get: { languageRaw },
            set: { newValue in
                languageRaw = newValue
                onSettingChanged("appLanguage")
            }
        )
    }

    /// 菜单栏图标可能被 Hidden Bar/Bartender 折叠；Dock 是可立即生效的可靠入口。
    private var dockBinding: Binding<Bool> {
        Binding(
            get: { showInDock },
            set: { enabled in
                showInDock = enabled
                onSetShowInDock(enabled)
            }
        )
    }

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { enabled in
                do {
                    try LaunchAtLogin.setEnabled(enabled)
                    refreshLoginItem()
                    note = enabled ? t(.loginEnabled) : t(.loginDisabled)
                } catch {
                    refreshLoginItem()
                    note = t(.launchAtLoginHelp)
                }
            }
        )
    }

    private var loginStatusText: String {
        switch LaunchAtLogin.status {
        case .enabled: return t(.loginEnabled)
        case .notRegistered: return t(.loginDisabled)
        case .requiresApproval: return t(.loginApprovalNeeded)
        case .notFound: return t(.loginNotFound)
        @unknown default: return t(.loginDisabled)
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    // MARK: - Behavior

    private var behaviorPage: some View {
        VStack(spacing: 0) {
            Picker("", selection: $behaviorTab) {
                Text(t(.behaviorJump)).tag(0)
                Text(t(.behaviorSearch)).tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 300)
            .padding(.top, 8)

            if behaviorTab == 0 { jumpPage } else { searchPage }
        }
    }

    private var jumpPage: some View {
        settingsPane {
            SettingsCard {
                SettingsRow(t(.autoJump), help: t(.autoJumpHelp)) {
                    Toggle("", isOn: liveBinding("autoJumpEnabled", $autoJump))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.autoJump))
                }
                if autoJump {
                    settingsDivider
                    SettingsRow(t(.targetPriority)) {
                        Picker("", selection: liveBinding("autoJumpPriority", $priorityRaw)) {
                            ForEach(AutoJumpPriority.allCases) { priority in
                                Text(priorityTitle(priority)).tag(priority.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: SettingsMetrics.controlWidth)
                    }
                    settingsDivider
                    // 绝大多数情况默认 30 分钟就够；把时效放进高级，避免主路径出现一个
                    // 用户几乎不会调、调错又会让自动跳转失灵的数值。
                    NumberSliderRow(label: t(.freshnessLabel),
                                    help: t(.autoJumpHelp),
                                    unit: t(.minutesUnit),
                                    value: freshnessMinutes,
                                    range: 1...1440,
                                    step: 5) { newValue in
                        freshnessMinutes = newValue
                        // 自动跳转策略在下次面板出现时按新时效重算。
                        onSettingChanged("autoJumpFreshnessMinutes")
                    }
                }
                settingsDivider
                SettingsRow(t(.clickMode)) {
                    Picker("", selection: liveBinding("overlayClickMode", $clickModeRaw)) {
                        ForEach(OverlayClickMode.allCases, id: \.rawValue) { mode in
                            Text(clickModeTitle(mode)).tag(mode.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                settingsDivider
                SettingsRow(t(.overlayPlacement), help: t(.overlayPlacementHelp)) {
                    Picker("", selection: liveBinding("overlayPlacementMode", $placementModeRaw)) {
                        ForEach(OverlayPlacementMode.allCases) { mode in
                            Text(placementModeTitle(mode)).tag(mode.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                settingsDivider
                NumberSliderRow(label: t(.overlayOpacity),
                                help: t(.overlayOpacityHelp),
                                unit: t(.percentUnit),
                                value: effectiveSurfaceOpacityPercent,
                                range: overlayOpacityMinimumPercent...100,
                                step: 1,
                                onPreview: { percent in onPreviewOverlayOpacity(percent) }) { newValue in
                    surfaceOpacityPercent = newValue
                    // 松手提交一次；经 SettingsChangePlan 立即重绘当前可见浮层。
                    onSettingChanged("overlaySurfaceOpacityPercent")
                }
                settingsDivider
                SettingsRow(t(.showFinderSidebar), help: t(.showFinderSidebarHelp)) {
                    Toggle("", isOn: liveBinding("showFinderSidebar", $showFinderSidebar))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.showFinderSidebar))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var searchPage: some View {
        settingsPane {
            SettingsCard {
                SettingsRow(t(.quickSearchHotkey), help: t(.quickSearchHotkeyHelp)) {
                    HStack(spacing: 8) {
                        hotkeyStatusText(hotkeyRecording
                            ? (hotkeyMessage ?? t(.hotkeyRecordingPrompt))
                            : (hotkeyMessage ?? quickHotKeyStatus))
                        Button {
                            if hotkeyRecording { stopHotkeyRecording() } else { startHotkeyRecording() }
                        } label: {
                            Text(hotkeyRecording ? t(.hotkeyRecordingButton)
                                                 : loadQuickSearchHotkeyName())
                                .frame(minWidth: 76)
                        }
                        .controlSize(.small)
                        .help(t(.quickSearchHotkeyHelp))
                    }
                }
                settingsDivider
                SettingsRow(t(.quickSearchInvocation), help: t(.quickSearchInvocationHelp)) {
                    Picker("", selection: invocationSelection) {
                        ForEach(QuickSearchInvocation.allCases) { invocation in
                            Text(invocationTitle(invocation)).tag(invocation.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                settingsDivider
                SettingsRow(t(.typeToFilter), help: t(.typeToFilterHelp)) {
                    Toggle("", isOn: $typeToFilterPanel)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.typeToFilter))
                }
                settingsDivider
                SettingsRow(t(.clipboardPrompt), help: t(.clipboardPromptHelp)) {
                    Toggle("", isOn: $clipboardPromptEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.clipboardPrompt))
                }
                settingsDivider
                SettingsRow(autoScanDepthLabel, help: t(.scanDepthAutoHelp)) {
                    Button(t(.exclusionsButton)) { showExclusions = true }
                        .controlSize(.small)
                        .help(t(.exclusionsHelp))
                }
                settingsDivider
                SettingsRow(t(.appDirsTitle), help: t(.appDirsHelp)) {
                    HStack(spacing: 8) {
                        if appRoots.contains(where: \.isUserRoot) {
                            memoryDetail(L10n.format(.appDirsCountFormat, language: language,
                                                     appRoots.filter(\.isUserRoot).count))
                        }
                        Button(t(.appDirsManage)) { showAppRoots = true }
                            .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func hotkeyStatusText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: SettingsTypography.size(for: .caption)))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 170, alignment: .trailing)
            .help(text)
    }

    private func priorityTitle(_ priority: AutoJumpPriority) -> String {
        switch priority {
        case .finderFirst: return t(.priorityFinderFirst)
        case .appMemoryFirst: return t(.priorityAppMemoryFirst)
        case .finderOnly: return t(.priorityFinderOnly)
        case .appMemoryOnly: return t(.priorityAppMemoryOnly)
        }
    }

    private func clickModeTitle(_ mode: OverlayClickMode) -> String {
        switch mode {
        case .singleJump: return t(.clickSingleJump)
        case .doubleJump: return t(.clickDoubleJump)
        case .off: return t(.clickOff)
        }
    }

    private func placementModeTitle(_ mode: OverlayPlacementMode) -> String {
        switch mode {
        case .auto: return t(.placementAuto)
        case .bottom: return t(.placementBottom)
        case .top: return t(.placementTop)
        case .side: return t(.placementSide)
        }
    }

    private func invocationTitle(_ invocation: QuickSearchInvocation) -> String {
        switch invocation {
        case .hotkey: return t(.invocationHotkey)
        case .doubleControl: return t(.invocationDoubleControl)
        case .both: return t(.invocationBoth)
        }
    }

    /// 键值可能是旧版或手改的脏数据：显示时回退到默认，写入时始终写合法枚举值。
    private var invocationSelection: Binding<String> {
        Binding(get: {
            QuickSearchInvocation(rawValue: quickSearchInvocationRaw)?.rawValue
                ?? QuickSearchInvocation.defaultValue.rawValue
        }, set: { raw in
            quickSearchInvocationRaw = raw
            // 热键是否注册取决于这个值，必须立即生效。
            onSettingChanged("quickSearchInvocation")
        })
    }

    // MARK: - Memory

    private var memoryPage: some View {
        settingsPane {
            SettingsCard {
                SettingsRow(t(.memoryFavoritesLabel), help: t(.memoryFavoritesHelp)) {
                    HStack(spacing: 8) {
                        memoryDetail(favoriteDetail)
                        Button(t(.memoryManageFavorites)) { showFavorites = true }
                            .controlSize(.small)
                    }
                }
                settingsDivider
                SettingsRow(t(.memoryRecentLabel), help: t(.memoryRecentHelp)) {
                    HStack(spacing: 8) {
                        memoryDetail(recentDetail)
                        Button(t(.memoryClear), role: .destructive) { clearMemory(onClearRecent) }
                            .controlSize(.small)
                            .disabled((memory?.recentFolders ?? 0) == 0)
                    }
                }
                settingsDivider
                SettingsRow(t(.memoryAppLabel), help: t(.memoryAppHelp)) {
                    HStack(spacing: 8) {
                        memoryDetail(appDetail)
                        Button(t(.memoryAppsManage)) { showApps = true }
                            .controlSize(.small)
                        Button(t(.memoryClear), role: .destructive) { clearMemory(onClearAppMemory) }
                            .controlSize(.small)
                            .disabled((memory?.appMemory ?? 0) == 0)
                    }
                }
                settingsDivider
                SettingsRow(t(.memoryFinderLabel), help: t(.memoryFinderHelp)) {
                    HStack(spacing: 8) {
                        memoryDetail(memory?.finderPath.map(abbreviate) ?? t(.memoryNone))
                        Button(t(.memoryClear), role: .destructive) { clearMemory(onClearFinderMemory) }
                            .controlSize(.small)
                            .disabled(memory?.finderPath == nil)
                    }
                }
            }
            SettingsCard {
                SettingsRow(t(.memoryRetentionLabel)) {
                    HStack(spacing: 8) {
                        Picker("", selection: liveBinding("historyRetentionDays", $retentionDays)) {
                            Text(L10n.format(.memoryRetentionDaysFormat, language: language, 7)).tag(7)
                            Text(L10n.format(.memoryRetentionDaysFormat, language: language, 30)).tag(30)
                            Text(L10n.format(.memoryRetentionDaysFormat, language: language, 90)).tag(90)
                            Text(t(.memoryRetentionForeverFormat)).tag(0)
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button(t(.memoryPruneNow)) {
                            onPruneHistory(retentionDays)
                            memory = loadMemory()
                            note = t(.memoryPruneDone)
                        }
                        .controlSize(.small)
                        .disabled(retentionDays == 0)
                        Button(t(.memoryExport)) { exportMemory() }
                            .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func memoryDetail(_ text: String) -> some View {
        Text(text)
            .font(.system(size: SettingsTypography.size(for: .caption)))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 250, alignment: .trailing)
    }

    /// 从 Finder 侧边栏收藏文件导入；解析失败必须给出可读提示。
    private func importFavorites() {
        let panel = NSOpenPanel()
        panel.allowedFileTypes = ["sfl4", "sharedfilelist", "plist"]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try onImportFavorites(Data(contentsOf: url))
            reloadFavorites()
            note = L10n.format(.favoritesImportDoneFormat, language: language, count)
        } catch {
            note = t(.favoritesImportFailed)
        }
    }

    /// 导出走 NSSavePanel；写盘失败时给出可读提示，不静默。
    private func exportMemory() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "gotofinder-memory.json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try exportMemoryJSON().write(to: url, options: .atomic)
            note = t(.memoryExportDone)
        } catch {
            note = t(.memoryExportFailed)
            Diagnostics.shared.error("export memory failed: \(error.localizedDescription)")
        }
    }

    private var favoriteDetail: String {
        favorites.isEmpty ? t(.memoryNone)
                          : L10n.format(.memoryFavoritesFormat, language: language, favorites.count)
    }

    private var recentDetail: String {
        guard let memory, memory.recentFolders > 0 else { return t(.memoryNone) }
        return L10n.format(.memoryRecentFormat, language: language,
                           memory.recentFolders, memory.recentVisits)
    }

    private var appDetail: String {
        guard let memory, memory.appMemory > 0 else { return t(.memoryNone) }
        return L10n.format(.memoryAppFormat, language: language, memory.appMemory)
    }

    // MARK: - Permissions

    private var permissionsPage: some View {
        settingsPane {
            SettingsCard {
                permissionRow(title: t(.permissionsAccessibility),
                              status: axTrusted ? t(.permissionsGranted) : t(.permissionsNotGranted),
                              granted: axTrusted,
                              help: t(.permissionsDetailAccessibility) + "\n" + t(.permissionsHelp),
                              request: axTrusted ? nil : { Permissions.requestAccessibilityPrompt() },
                              settings: { Permissions.openAccessibilitySettings() })
                settingsDivider
                permissionRow(title: t(.permissionsInput),
                              status: postEventTrusted ? t(.permissionsGranted) : t(.permissionsNotGranted),
                              granted: postEventTrusted,
                              help: t(.permissionsDetailInput) + "\n" + t(.permissionsHelp),
                              request: postEventTrusted ? nil : { _ = Permissions.requestPostEventPrompt() },
                              settings: { Permissions.openInputMonitoringSettings() })
                settingsDivider
                fdaPermissionRow
            }
            Spacer(minLength: 0)
        }
    }

    /// “文件与文件夹访问（可选）”：与上面两行同一套行内指标，三态用同一枚小图标表达，
    /// 可选权限不写成警告色，代价/收益收进 tooltip。
    private var fdaPermissionRow: some View {
        let status = FilesAndFoldersStatus.detect(fdaStatus)
        let text = status.text(language: language)
        return permissionRow(title: t(.permissionsFilesAndFolders),
                             status: text.status,
                             granted: status == .granted,
                             help: text.detail + "\n" + text.note,
                             request: nil,
                             settings: {
                                 if let url = URL(string: FinderSidebarPolicy.openSettingsURL) {
                                     NSWorkspace.shared.open(url)
                                 }
                             })
    }

    /// 权限行统一指标：16pt 图标列 + 132pt 标题列 + 56pt 状态列 + 128pt 按钮区（右边缘对齐）。
    private func permissionRow(title: String, status: String, granted: Bool, help: String,
                               request: (() -> Void)?,
                               settings: (() -> Void)?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle" : "circle.dashed")
                .font(.system(size: SettingsTypography.size(for: .sectionHeader)))
                .foregroundStyle(granted ? Color.green.opacity(0.8) : Color.secondary)
                .frame(width: 16, alignment: .center)
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(status)
                .font(.system(size: SettingsTypography.size(for: .caption)))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 6) {
                if let request {
                    // 每页只有一个主操作：未授权时「请求权限」用默认按钮样式，其余保持次级。
                    Button(t(.permissionsRequest)) { request() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                if let settings {
                    Button(t(.permissionsSettingsButton)) { settings() }
                        .controlSize(.small)
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 29)
        .help(help)
    }

    // MARK: - Diagnostics

    private var diagnosticsPage: some View {
        settingsPane {
            SettingsCard {
                SettingsRow(t(.diagnosticsLogging), help: t(.diagnosticsLoggingHelp)) {
                    Toggle("", isOn: $diagnosticsEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.diagnosticsLogging))
                }
                settingsDivider
                // 兼容/诊断用：常规路径是零表单选中侧边栏，只有排查或特殊目录才需要表单。
                SettingsRow(t(.addressBar), help: t(.addressBarHelp)) {
                    Toggle("", isOn: $showAddressBar)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.addressBar))
                }
            }
            SettingsCard {
                diagnosticsAction(t(.diagnosticsTestRow), button: t(.actionOpen)) { onTestPanel() }
                settingsDivider
                diagnosticsAction(t(.diagnosticsDiagnose), button: t(.actionStart)) { onDiagnose() }
                settingsDivider
                diagnosticsAction(t(.diagnosticsLogsRow), button: t(.actionOpen)) {
                    NSWorkspace.shared.open(Diagnostics.shared.logFileURL.deletingLastPathComponent())
                }
                settingsDivider
                diagnosticsAction(t(.diagnosticsClearRow), button: t(.memoryClear),
                                  help: t(.diagnosticsClearHelp), role: .destructive) {
                    showClearConfirm = true
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func diagnosticsAction(_ label: String, button: String, help: String? = nil,
                                   role: ButtonRole? = nil,
                                   action: @escaping () -> Void) -> some View {
        SettingsRow(label, help: help) {
            Button(button, role: role, action: action)
                .controlSize(.small)
                .accessibilityLabel(Text(label))
        }
    }

    // MARK: - Footer / helpers

    /// Settings 窗口没有系统底栏：提示只在产生反馈时出现，且不再用 Divider 切成工具栏。
    private func footerNote(_ note: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: SettingsTypography.size(for: .caption)))
                .foregroundStyle(.secondary)
            Text(note)
                .font(.system(size: SettingsTypography.size(for: .caption)))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(note)
            Spacer()
        }
        .frame(height: 26)
        .padding(.horizontal, 16)
    }

    private func reloadFavorites() {
        favorites = loadFavorites()
        memory = loadMemory()
    }

    private func refreshUpdateState() {
        (updateStatus, updateAvailable) = loadUpdateState()
    }

    private func refreshHotKeys() {
        quickHotKeyStatus = loadQuickSearchHotKeyStatus()
    }

    /// 点一下进入录制：只在本 App 的 keyDown 上截获，Esc 取消，离开设置页自动退出。
    private func startHotkeyRecording() {
        guard !hotkeyRecording else { return }
        hotkeyMessage = nil
        hotkeyRecording = true
        hotkeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handleHotkeyCapture(event)
        }
    }

    private func stopHotkeyRecording() {
        if let hotkeyMonitor { NSEvent.removeMonitor(hotkeyMonitor) }
        hotkeyMonitor = nil
        hotkeyRecording = false
    }

    /// 录制期间返回 nil：按键只用于录制，不再传给设置窗口里的控件。
    private func handleHotkeyCapture(_ event: NSEvent) -> NSEvent? {
        let capture = HotkeyRecorder.capture(
            keyCode: event.keyCode,
            modifiers: HotkeyModifierSet.from(nsFlags: event.modifierFlags))
        switch capture {
        case .cancelled:
            stopHotkeyRecording()
            hotkeyMessage = nil
        case .ignored:
            // 只按了修饰键：继续等真正的键。
            break
        case let .invalid(reason):
            hotkeyMessage = reason
        case let .binding(binding):
            if let failure = onRecordQuickSearchHotkey(binding) {
                hotkeyMessage = failure
            } else {
                stopHotkeyRecording()
                hotkeyMessage = nil
                refreshHotKeys()
            }
        }
        return nil
    }

    private func refreshLoginItem() {
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    private func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    private func clearMemory(_ action: () -> Void) {
        action()
        memory = loadMemory()
        note = t(.memoryCleared)
    }

    // MARK: - 紧凑布局

    /// 每页统一的内边距，保证一屏放得下、不滚动。
    private func settingsPane<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
            .padding(.leading, SettingsMetrics.dividerInset)
    }
}

/// 设置页的分组卡片：替代 grouped Form，让行高与间距可控。
private struct SettingsCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.vertical, 3)
            // macOS 设置的分组卡片是「无边框圆角块」，靠底色与间距分组，不再加一圈描边。
            .background(
                RoundedRectangle(cornerRadius: SettingsMetrics.cardCornerRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
    }
}

/// 一行设置：左侧标签、右侧原生控件，行高与左内边距统一。
private struct SettingsRow<Control: View>: View {
    private let label: String
    private let help: String?
    private let control: Control

    init(_ label: String, help: String? = nil, @ViewBuilder control: () -> Control) {
        self.label = label
        self.help = help
        self.control = control()
    }

    @ViewBuilder
    var body: some View {
        if let help {
            row.help(help)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: SettingsMetrics.rowSpacing) {
            Text(label).lineLimit(1)
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, SettingsMetrics.cardPadding)
        .frame(height: SettingsMetrics.rowHeight)
    }
}

/// 数值行：滑竿 + 可直接输入的数值框（等宽数字）。
/// 拖动期间只更新显示，松手才通过 `onCommit` 写入并触发运行时动作；
/// 需要“边拖边看”的项（例如浮层不透明度）额外提供 `onPreview`，它只改内存、不写盘。
/// 输入框提交立即生效，非法输入回退到上一个有效值并闪红框（同时写一行诊断日志）。
private struct NumberSliderRow: View {
    private let label: String
    private let help: String
    private let unit: String
    private let value: Int
    private let range: ClosedRange<Int>
    private let step: Int
    private let onPreview: ((Int) -> Void)?
    private let onCommit: (Int) -> Void

    @State private var draft: String
    @State private var sliderValue: Double
    @State private var dragging = false
    @State private var invalid = false
    @FocusState private var focused: Bool

    init(label: String, help: String, unit: String, value: Int,
         range: ClosedRange<Int>, step: Int,
         onPreview: ((Int) -> Void)? = nil,
         onCommit: @escaping (Int) -> Void) {
        self.label = label
        self.help = help
        self.unit = unit
        self.value = value
        self.range = range
        self.step = step
        self.onPreview = onPreview
        self.onCommit = onCommit
        _draft = State(initialValue: String(value))
        _sliderValue = State(initialValue: Double(value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .lineLimit(1)
                .frame(width: SettingsMetrics.sliderLabelWidth, alignment: .leading)

            Slider(value: $sliderValue,
                   in: Double(range.lowerBound)...Double(range.upperBound)) { editing in
                dragging = editing
                if NumericInput.shouldCommit(isDragging: editing) {
                    let committed = NumericInput.commit(fromSlider: sliderValue, step: step, in: range)
                    apply(committed)
                }
            }
            .controlSize(.small)

            HStack(spacing: 4) {
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: SettingsTypography.size(for: .caption)).monospacedDigit())
                    .frame(width: 46)
                    .focused($focused)
                    .onSubmit { submitText() }
                    .onChange(of: focused) { _, isFocused in
                        if isFocused { invalid = false } else { submitText() }
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: SettingsMetrics.controlCornerRadius,
                                         style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: SettingsMetrics.controlCornerRadius,
                                         style: .continuous)
                            .strokeBorder(invalid ? Color.red : Color.primary.opacity(0.15))
                    )
                Text(unit)
                    .font(.system(size: SettingsTypography.size(for: .caption)))
                    .foregroundStyle(.secondary)
                if invalid {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: SettingsTypography.size(for: .caption)))
                        .foregroundStyle(.red)
                }
            }
            .frame(width: 104, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 29)
        .help(help)
        .onChange(of: sliderValue) { _, newValue in
            // 拖动过程中的显示同步；不写 UserDefaults，也不触发重排。
            if dragging {
                let preview = NumericInput.commit(fromSlider: newValue, step: step, in: range)
                draft = String(preview)
                onPreview?(preview)
            }
        }
        .onChange(of: value) { _, newValue in
            guard !dragging, !focused else { return }
            draft = String(newValue)
            sliderValue = Double(newValue)
        }
    }

    private func apply(_ newValue: Int) {
        invalid = false
        draft = String(newValue)
        sliderValue = Double(newValue)
        guard newValue != value else { return }
        onCommit(newValue)
    }

    private func submitText() {
        if let parsed = NumericInput.parse(draft, in: range) {
            apply(parsed)
            return
        }
        let fallback = NumericInput.resolvedText(draft, in: range, fallback: value)
        Diagnostics.shared.log("settings number input rejected key=\(label) raw=\"\(draft)\" "
            + "range=\(range.lowerBound)...\(range.upperBound) fallback=\(fallback)")
        draft = String(fallback)
        sliderValue = Double(fallback)
        invalid = true
    }
}

/// App 启动目录管理：系统目录只读，用户目录可增删。
private struct AppRootsSheet: View {
    let language: AppLanguage
    let load: () -> [AppSearchRootEntry]
    let add: (String) -> Void
    let remove: (String) -> Void
    let reset: () -> Void
    let onChange: () -> Void
    let onClose: () -> Void

    @State private var roots: [AppSearchRootEntry] = []
    /// 增删后加一，重新列出并在后台复查目录是否存在。
    @State private var revision = 0

    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }
    private var caption: Font { .system(size: SettingsTypography.size(for: .caption)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t(.appDirsTitle)).font(.headline)
                Spacer()
                Button(t(.exclusionsClose)) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            Text(t(.appDirsHelp))
                .font(caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(roots, id: \.path) { root in
                        HStack(spacing: 6) {
                            Text(root.path)
                                .font(caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(root.isUserRoot ? Color.primary : Color.secondary)
                                .help(root.path)
                            if root.isMissing {
                                Text(t(.favoritesMissingBadge))
                                    .font(caption)
                                    .foregroundStyle(.red)
                            }
                            Spacer(minLength: 8)
                            if root.isUserRoot {
                                Button {
                                    remove(root.path)
                                    changed()
                                } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.borderless)
                                    .help(t(.appDirsRemove))
                                    .accessibilityLabel(t(.appDirsRemove))
                            }
                        }
                        .frame(minHeight: 22)
                    }
                }
            }
            HStack(spacing: 8) {
                Button(t(.appDirsAdd)) { pick() }
                Button(t(.appDirsRestore)) {
                    reset()
                    changed()
                }
                .disabled(!roots.contains(where: \.isUserRoot))
            }
            .controlSize(.small)
        }
        .padding(18)
        .frame(width: SettingsMetrics.sheetWidth, height: 300)
        .task(id: revision) {
            roots = AppSearchRootEntry.keepingMissing(load(), from: roots)
            // 存在性检查可能卡在拔掉的外置盘或网络卷上：放到 GCD 线程，
            // 不占主线程，也不占 Swift 并发的协作线程。
            let checked = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: AppSearchRootsStore().entries())
                }
            }
            if !Task.isCancelled { roots = checked }
        }
    }

    private func changed() {
        revision += 1
        onChange()
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = t(.appDirsTitle)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        add(url.path)
        changed()
    }
}

/// 排除目录与后缀：从 Behavior/Search 拆出来的独立子页，两列并列，默认项一屏可见。
private struct ExclusionsSheet: View {
    let language: AppLanguage
    let onClose: () -> Void
    /// 排除规则变化后立刻刷新当前面板候选。
    var onChange: () -> Void = {}

    @State private var excludedFolders: [String] = []
    @State private var excludedExtensions: [String] = []
    @State private var newFolderEntry = ""
    @State private var newExtensionEntry = ""
    @State private var note: String?

    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t(.exclusionsTitle)).font(.headline)
                Spacer()
                Button(t(.exclusionsClose)) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            HStack(alignment: .top, spacing: 16) {
                folderColumn
                extensionColumn
            }
            if let note {
                Text(note).font(.system(size: SettingsTypography.size(for: .caption))).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(18)
        .frame(width: SettingsMetrics.sheetWidth, height: 430)
        .onAppear { reload() }
    }

    private var folderColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(.exclusionsFolders)).font(.system(size: SettingsTypography.size(for: .sectionHeader), weight: .medium))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(excludedFolders, id: \.self) { entry in
                        HStack(spacing: 6) {
                            Text(entry).font(.system(size: SettingsTypography.size(for: .caption))).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button {
                                removeFolder(entry)
                            } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help(t(.exclusionsRemove))
                        }
                    }
                }
            }
            .frame(height: 180)
            HStack(spacing: 6) {
                TextField(t(.exclusionsFolderPlaceholder), text: $newFolderEntry)
                    .textFieldStyle(.roundedBorder)
                    .help(t(.exclusionsFolderHelp))
                Button(t(.exclusionsAdd)) { addFolder() }
                    .disabled(ExclusionRules.normalizedFolderEntry(newFolderEntry) == nil)
                    .controlSize(.small)
                    .help(t(.exclusionsFolderHelp))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var extensionColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(.exclusionsExtensions)).font(.system(size: SettingsTypography.size(for: .sectionHeader), weight: .medium))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(excludedExtensions, id: \.self) { entry in
                        HStack(spacing: 6) {
                            Text(entry).font(.system(size: SettingsTypography.size(for: .caption))).lineLimit(1)
                            Spacer()
                            Button {
                                removeExtension(entry)
                            } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help(t(.exclusionsRemove))
                        }
                    }
                }
            }
            .frame(height: 180)
            HStack(spacing: 6) {
                TextField(t(.exclusionsExtensionPlaceholder), text: $newExtensionEntry)
                    .textFieldStyle(.roundedBorder)
                    .help(t(.exclusionsExtensionHelp))
                Button(t(.exclusionsAdd)) { addExtension() }
                    .disabled(ExclusionRules.normalizedExtension(newExtensionEntry) == nil)
                    .controlSize(.small)
                    .help(t(.exclusionsExtensionHelp))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reload() {
        let store = ExclusionStore()
        excludedFolders = store.folders
        excludedExtensions = store.extensions
    }

    private func addFolder() {
        guard let value = ExclusionRules.normalizedFolderEntry(newFolderEntry) else { return }
        let store = ExclusionStore()
        var list = store.folders
        guard !list.contains(value) else {
            note = L10n.format(.exclusionsDuplicateFormat, language: language, value)
            return
        }
        list.append(value)
        store.folders = list
        reload()
        newFolderEntry = ""
        note = L10n.format(.exclusionsAddedFolderFormat, language: language, value)
        onChange()
    }

    private func removeFolder(_ entry: String) {
        let store = ExclusionStore()
        store.folders = store.folders.filter { $0 != entry }
        reload()
        note = L10n.format(.exclusionsRemovedFolderFormat, language: language, entry)
        onChange()
    }

    private func addExtension() {
        guard let value = ExclusionRules.normalizedExtension(newExtensionEntry) else { return }
        let store = ExclusionStore()
        var list = store.extensions
        guard !list.contains(value) else {
            note = L10n.format(.exclusionsDuplicateFormat, language: language, value)
            return
        }
        list.append(value)
        store.extensions = list
        reload()
        newExtensionEntry = ""
        note = L10n.format(.exclusionsAddedExtensionFormat, language: language, value)
        onChange()
    }

    private func removeExtension(_ entry: String) {
        let store = ExclusionStore()
        store.extensions = store.extensions.filter { $0 != entry }
        reload()
        note = L10n.format(.exclusionsRemovedExtensionFormat, language: language, entry)
        onChange()
    }
}

/// 收藏管理：Memory 页跳出的子页。
private struct FavoritesSheet: View {
    let rows: [FavoriteRow]
    let language: AppLanguage
    let onUnpin: (String) -> Void
    let onReorder: ([String]) -> Void
    let onClearAll: () -> Void
    let onImport: () -> Void
    let onClose: () -> Void

    @State private var pendingRemoval: String?
    @State private var confirmClearAll = false

    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t(.favoritesSheetTitle)).font(.headline)
                Spacer()
                Button(t(.exclusionsClose)) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            if rows.isEmpty {
                Text(t(.favoritesEmpty))
                    .font(.system(size: SettingsTypography.size(for: .caption)))
                    .foregroundStyle(.secondary)
                Button(t(.favoritesImport)) { onImport() }
                    .controlSize(.small)
                Spacer()
            } else {
                List {
                    ForEach(rows, id: \.path) { row in
                        HStack(spacing: 8) {
                            Text((row.path as NSString).abbreviatingWithTildeInPath)
                                .font(.system(size: SettingsTypography.size(for: .caption)))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if row.isMissing {
                                Text(t(.favoritesMissingBadge))
                                    .font(.system(size: SettingsTypography.size(for: .caption)))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.15))
                                    .foregroundStyle(.orange)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Button(t(.favoritesUnpin), role: .destructive) {
                                pendingRemoval = row.path
                            }
                            .controlSize(.small)
                        }
                    }
                    .onMove { source, destination in
                        var paths = rows.map(\.path)
                        paths.move(fromOffsets: source, toOffset: destination)
                        onReorder(paths)
                    }
                }
                .frame(height: 240)
            }
            HStack {
                if !rows.isEmpty {
                    Text(t(.favoritesReorderHint))
                        .font(.system(size: SettingsTypography.size(for: .caption)))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                let actions = FavoriteManagementActions.available(favoriteCount: rows.count)
                if actions.contains(.importFinderSidebar) {
                    Button(t(.favoritesImport)) { onImport() }
                        .controlSize(.small)
                }
                if actions.contains(.clearFavorites) {
                    Button(t(.favoritesClearAll), role: .destructive) { confirmClearAll = true }
                        .controlSize(.small)
                }
            }
        }
        .padding(18)
        .frame(width: 460, height: 360)
        .confirmationDialog(t(.favoritesRemoveTitle),
                            isPresented: Binding(get: { pendingRemoval != nil },
                                                 set: { if !$0 { pendingRemoval = nil } })) {
            Button(t(.favoritesUnpin), role: .destructive) {
                if let path = pendingRemoval { onUnpin(path) }
                pendingRemoval = nil
            }
            Button(t(.confirmCancel), role: .cancel) { pendingRemoval = nil }
        } message: {
            Text(t(.favoritesRemoveMessage))
        }
        .confirmationDialog(t(.favoritesClearTitle), isPresented: $confirmClearAll) {
            Button(t(.favoritesClearAll), role: .destructive) { onClearAll() }
            Button(t(.confirmCancel), role: .cancel) {}
        } message: {
            Text(t(.favoritesClearMessage))
        }
    }
}

private struct AppsSheet: View {
    let rows: [AppMemoryRow]
    let language: AppLanguage
    let onSetAutoJump: (String, Bool) -> Void
    let onSetPinned: (String, Bool) -> Void
    let onClose: () -> Void

    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(t(.appsSheetTitle)).font(.headline)
                Spacer()
                Button(t(.exclusionsClose)) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            Text(t(.appsSheetHint))
                .font(.system(size: SettingsTypography.size(for: .caption)))
                .foregroundStyle(.secondary)

            if rows.isEmpty {
                Text(t(.memoryNone))
                    .font(.system(size: SettingsTypography.size(for: .caption)))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(rows, id: \.bundleID) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.bundleID).font(.callout)
                            Text(L10n.format(.appsDefaultFolderFormat, language: language,
                                             (row.path as NSString).abbreviatingWithTildeInPath))
                                .font(.system(size: SettingsTypography.size(for: .caption)))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            HStack(spacing: 16) {
                                Toggle(t(.appsAutoJump),
                                       isOn: Binding(get: { row.autoJump },
                                                     set: { onSetAutoJump(row.bundleID, $0) }))
                                    .toggleStyle(.checkbox)
                                Toggle(t(.appsPinned),
                                       isOn: Binding(get: { row.pinned },
                                                     set: { onSetPinned(row.bundleID, $0) }))
                                    .toggleStyle(.checkbox)
                            }
                            .font(.system(size: SettingsTypography.size(for: .caption)))
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 460, height: 360)
    }
}

struct OnboardingView: View {
    @State private var axTrusted = Permissions.accessibilityTrusted
    @State private var postEventTrusted = Permissions.postEventTrusted
    @AppStorage("appLanguage") private var languageRaw = AppLanguage.system.rawValue
    var onClose: () -> Void
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var language: AppLanguage { AppLanguage(rawValue: languageRaw) ?? .system }
    private func t(_ key: L10nKey) -> String { L10n.t(key, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 28))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("GoToFinder").font(.title2.weight(.semibold))
                    Text(t(.onboardingTagline)).font(.callout).foregroundStyle(.secondary)
                }
            }

            Text(t(.onboardingIntro)).font(.callout)

            step(number: 1, title: t(.permissionsAccessibility),
                 detail: t(.onboardingAccessibilityDetail), granted: axTrusted) {
                Permissions.requestAccessibilityPrompt()
                Permissions.openAccessibilitySettings()
            }
            step(number: 2, title: t(.permissionsInput),
                 detail: t(.onboardingInputDetail), granted: postEventTrusted) {
                _ = Permissions.requestPostEventPrompt()
                Permissions.openInputMonitoringSettings()
            }

            Text(t(.onboardingPath))
                .font(.system(size: SettingsTypography.size(for: .caption)))
                .foregroundStyle(.secondary)
                .help(t(.onboardingLocationChanged))

            HStack {
                Spacer()
                Button(t(.onboardingLater)) { onClose() }
                Button(t(.onboardingStart)) { onClose() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onReceive(ticker) { _ in
            axTrusted = Permissions.accessibilityTrusted
            postEventTrusted = Permissions.postEventTrusted
        }
        .onReceive(NotificationCenter.default.publisher(for: L10n.didChangeNotification)) { _ in }
    }

    private func step(number: Int, title: String, detail: String, granted: Bool,
                      action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: SettingsTypography.size(for: .rowLabel), weight: .semibold))
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: SettingsTypography.size(for: .rowLabel), weight: .semibold))
                    Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? Color.green : Color.secondary)
                }
                Text(detail).font(.system(size: SettingsTypography.size(for: .caption))).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button(t(.onboardingAuthorize)) { action() }
            }
        }
    }
}
