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
    @AppStorage("overlayBarGap") private var overlayBarGap = 0
    @AppStorage("jumpShowsAddressBar") private var showAddressBar = false
    @AppStorage("typeToFilterPanel") private var typeToFilterPanel = true
    @AppStorage("quickSearchHotkey") private var quickSearchHotkeyRaw = QuickSearchHotkey.defaultValue.rawValue
    @AppStorage("quickSearchDoubleControl") private var quickSearchDoubleControl = false
    @AppStorage("quickSearchScanDepth") private var quickSearchScanDepth = 1
    @AppStorage("globalOverlayHotkey") private var globalOverlayHotkeyRaw = GlobalOverlayHotkey.defaultValue.rawValue
    @AppStorage("appLanguage") private var languageRaw = AppLanguage.system.rawValue
    @AppStorage("showInDock") private var showInDock = false
    @AppStorage("showFinderSidebar") private var showFinderSidebar = true
    @AppStorage("diagnosticsEnabled") private var diagnosticsEnabled = true
    @AppStorage("historyRetentionDays") private var retentionDays = 30

    @State private var selectedTab = SettingsTab.general
    @State private var behaviorTab = 0
    @State private var axTrusted = Permissions.accessibilityTrusted
    @State private var postEventTrusted = Permissions.postEventTrusted
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var fdaStatus: FDAStatus = .unknown
    @State private var quickHotKeyStatus = ""
    @State private var overlayHotKeyStatus = ""
    @State private var note: String?
    @State private var showClearConfirm = false
    @State private var showFavorites = false
    @State private var showExclusions = false
    @State private var showApps = false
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
    var loadGlobalOverlayHotKeyStatus: () -> String
    /// 完全磁盘访问状态来自一次真实 sfl4 读取，不猜 TCC。
    var loadFDAStatus: () -> FDAStatus = { .unknown }
    var onSetShowInDock: (Bool) -> Void
    /// 写入 UserDefaults 后同步通知 App 层执行 `SettingsChangePlan`，不再依赖隐式通知。
    var onSettingChanged: (String) -> Void = { _ in }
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

            Divider()
            footerNote
        }
        .frame(width: 660, height: 360)
        .onAppear {
            selectedTab = initialTab
            behaviorTab = initialBehaviorTab
            memory = loadMemory()
            favorites = loadFavorites()
            appRows = loadAppMemory()
            refreshLoginItem()
            refreshHotKeys()
        }
        .onReceive(ticker) { _ in
            axTrusted = Permissions.accessibilityTrusted
            postEventTrusted = Permissions.postEventTrusted
            fdaStatus = loadFDAStatus()
            refreshLoginItem()
            refreshHotKeys()
        }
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
                    .frame(width: 150)
                }
                settingsDivider
                SettingsRow(t(.launchAtLogin), help: t(.launchAtLoginHelp)) {
                    HStack(spacing: 8) {
                        if LaunchAtLogin.status == .requiresApproval {
                            Button(t(.openLoginItems)) { LaunchAtLogin.openLoginItemsSettings() }
                                .controlSize(.small)
                        }
                        Text(loginStatusText)
                            .font(.caption2)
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
                SettingsRow(t(.showFinderSidebar), help: t(.showFinderSidebarHelp)) {
                    Toggle("", isOn: liveBinding("showFinderSidebar", $showFinderSidebar))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.showFinderSidebar))
                }
                settingsDivider
                SettingsRow(t(.versionLabel)) {
                    Text(appVersion).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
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
                        .frame(width: 170)
                    }
                    settingsDivider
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
                    .frame(width: 170)
                }
                settingsDivider
                SettingsRow(t(.overlayPlacement), help: t(.overlayPlacementHelp)) {
                    Picker("", selection: liveBinding("overlayPlacementMode", $placementModeRaw)) {
                        ForEach(OverlayPlacementMode.allCases) { mode in
                            Text(placementModeTitle(mode)).tag(mode.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }
                settingsDivider
                NumberSliderRow(label: t(.overlayBarGapLabel),
                                help: t(.overlayBarGapHelp),
                                unit: t(.pointsUnit),
                                value: overlayBarGap,
                                range: 0...16,
                                step: 1) { newValue in
                    overlayBarGap = newValue
                    // 松手提交，浮层立即按新间距重排。
                    onSettingChanged("overlayBarGap")
                }
                settingsDivider
                SettingsRow(t(.addressBar), help: t(.addressBarHelp)) {
                    Toggle("", isOn: $showAddressBar)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.addressBar))
                }
                settingsDivider
                SettingsRow(t(.typeToFilter), help: t(.typeToFilterHelp)) {
                    Toggle("", isOn: $typeToFilterPanel)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.typeToFilter))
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
                        hotkeyStatusText(quickHotKeyStatus)
                        Picker("", selection: liveBinding("quickSearchHotkey", $quickSearchHotkeyRaw)) {
                            ForEach(QuickSearchHotkey.allCases) { preset in
                                Text(preset.displayName).tag(preset.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                }
                settingsDivider
                SettingsRow(t(.globalOverlayHotkey), help: t(.globalOverlayHelp)) {
                    HStack(spacing: 8) {
                        hotkeyStatusText(overlayHotKeyStatus)
                        Picker("", selection: liveBinding("globalOverlayHotkey", $globalOverlayHotkeyRaw)) {
                            ForEach(GlobalOverlayHotkey.allCases) { preset in
                                Text(preset.displayName).tag(preset.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                    }
                }
                settingsDivider
                SettingsRow(t(.doubleControl), help: t(.doubleControlHelp)) {
                    Toggle("", isOn: $quickSearchDoubleControl)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel(t(.doubleControl))
                }
                settingsDivider
                SettingsRow(L10n.format(.scanDepthFormat, language: language, quickSearchScanDepth),
                            help: t(.scanDepthHelp)) {
                    HStack(spacing: 10) {
                        Stepper("", value: $quickSearchScanDepth, in: 1...3)
                            .labelsHidden()
                            .controlSize(.small)
                        Button(t(.exclusionsButton)) { showExclusions = true }
                            .controlSize(.small)
                            .help(t(.exclusionsHelp))
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func hotkeyStatusText(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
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
                        Button(t(.memoryClear)) { clearMemory(onClearRecent) }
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
                        Button(t(.memoryClear)) { clearMemory(onClearAppMemory) }
                            .controlSize(.small)
                            .disabled((memory?.appMemory ?? 0) == 0)
                    }
                }
                settingsDivider
                SettingsRow(t(.memoryFinderLabel), help: t(.memoryFinderHelp)) {
                    HStack(spacing: 8) {
                        memoryDetail(memory?.finderPath.map(abbreviate) ?? t(.memoryNone))
                        Button(t(.memoryClear)) { clearMemory(onClearFinderMemory) }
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
                        .frame(width: 110)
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
            .font(.caption)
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
                              detail: t(.permissionsDetailAccessibility),
                              granted: axTrusted,
                              action: { Permissions.requestAccessibilityPrompt() },
                              openSettings: { Permissions.openAccessibilitySettings() })
                    .help(t(.permissionsHelp))
                settingsDivider
                permissionRow(title: t(.permissionsInput),
                              detail: t(.permissionsDetailInput),
                              granted: postEventTrusted,
                              action: { _ = Permissions.requestPostEventPrompt() },
                              openSettings: { Permissions.openInputMonitoringSettings() })
                    .help(t(.permissionsHelp))
                settingsDivider
                fdaPermissionRow
                    .padding(.vertical, 2)
            }
            Spacer(minLength: 0)
        }
    }

    /// “文件与文件夹访问（可选）”：三态 + 代价/收益，不把可选权限写成必选项。
    private var fdaPermissionRow: some View {
        let status = FilesAndFoldersStatus.detect(fdaStatus)
        let text = status.text(language: language)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName(for: status))
                .foregroundStyle(iconColor(for: status))
            VStack(alignment: .leading, spacing: 2) {
                Text(t(.permissionsFilesAndFolders))
                Text(text.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                Text(text.note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Text(text.status)
                .font(.caption)
                .foregroundStyle(.secondary)
            if status.showsSettingsButton {
                Button(t(.permissionsSettingsButton)) {
                    if let url = URL(string: FinderSidebarPolicy.openSettingsURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func iconName(for status: FilesAndFoldersStatus) -> String {
        switch status {
        case .granted: return "checkmark.circle.fill"
        case .notGranted: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    private func iconColor(for status: FilesAndFoldersStatus) -> Color {
        switch status {
        case .granted: return .green
        case .notGranted: return .orange
        case .unknown: return .secondary
        }
    }

    private func permissionRow(title: String, detail: String, granted: Bool,
                               action: @escaping () -> Void,
                               openSettings: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? Color.green : Color.orange)
            Text(title)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            if granted {
                Text(t(.permissionsGranted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(t(.permissionsSettingsButton)) { openSettings() }
                    .controlSize(.small)
            } else {
                Button(t(.permissionsRequest)) { action() }
                    .controlSize(.small)
                Button(t(.permissionsSettingsButton)) { openSettings() }
                    .controlSize(.small)
            }
        }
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
                HStack(spacing: 8) {
                    Button(t(.diagnosticsTest)) { onTestPanel() }
                    Button(t(.diagnosticsDiagnose)) { onDiagnose() }
                    Button(t(.diagnosticsLogs)) {
                        NSWorkspace.shared.open(Diagnostics.shared.logFileURL.deletingLastPathComponent())
                    }
                    Button(t(.diagnosticsClear), role: .destructive) {
                        showClearConfirm = true
                    }
                    .help(t(.diagnosticsClearHelp))
                    Spacer()
                }
                .controlSize(.small)
                .padding(.horizontal, 12)
                .frame(height: 36)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Footer / helpers

    private var footerNote: some View {
        HStack(spacing: 6) {
            if let note {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(note)
            }
            Spacer()
        }
        .frame(height: 26)
        .padding(.horizontal, 16)
    }

    private func reloadFavorites() {
        favorites = loadFavorites()
        memory = loadMemory()
    }

    private func refreshHotKeys() {
        quickHotKeyStatus = loadQuickSearchHotKeyStatus()
        overlayHotKeyStatus = loadGlobalOverlayHotKeyStatus()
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
            .padding(.leading, 12)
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
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08))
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
        HStack(spacing: 10) {
            Text(label).lineLimit(1)
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 12)
        .frame(height: 29)
    }
}

/// 数值行：滑竿 + 可直接输入的数值框（等宽数字）。
/// 拖动期间只更新显示，松手才通过 `onCommit` 写入并触发运行时动作；
/// 输入框提交立即生效，非法输入回退到上一个有效值并闪红框（同时写一行诊断日志）。
private struct NumberSliderRow: View {
    private let label: String
    private let help: String
    private let unit: String
    private let value: Int
    private let range: ClosedRange<Int>
    private let step: Int
    private let onCommit: (Int) -> Void

    @State private var draft: String
    @State private var sliderValue: Double
    @State private var dragging = false
    @State private var invalid = false
    @FocusState private var focused: Bool

    init(label: String, help: String, unit: String, value: Int,
         range: ClosedRange<Int>, step: Int, onCommit: @escaping (Int) -> Void) {
        self.label = label
        self.help = help
        self.unit = unit
        self.value = value
        self.range = range
        self.step = step
        self.onCommit = onCommit
        _draft = State(initialValue: String(value))
        _sliderValue = State(initialValue: Double(value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .lineLimit(1)
                .frame(width: 132, alignment: .leading)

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
                    .font(.system(size: 11).monospacedDigit())
                    .frame(width: 46)
                    .focused($focused)
                    .onSubmit { submitText() }
                    .onChange(of: focused) { _, isFocused in
                        if isFocused { invalid = false } else { submitText() }
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(invalid ? Color.red : Color.primary.opacity(0.15))
                    )
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if invalid {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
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
            if dragging { draft = String(Int(newValue)) }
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
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(18)
        .frame(width: 600, height: 430)
        .onAppear { reload() }
    }

    private var folderColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t(.exclusionsFolders)).font(.system(size: 12, weight: .medium))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(excludedFolders, id: \.self) { entry in
                        HStack(spacing: 6) {
                            Text(entry).font(.caption).lineLimit(1).truncationMode(.middle)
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
            Text(t(.exclusionsExtensions)).font(.system(size: 12, weight: .medium))
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(excludedExtensions, id: \.self) { entry in
                        HStack(spacing: 6) {
                            Text(entry).font(.caption).lineLimit(1)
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
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(t(.favoritesImport)) { onImport() }
                    .controlSize(.small)
                Spacer()
            } else {
                List {
                    ForEach(rows, id: \.path) { row in
                        HStack(spacing: 8) {
                            Text((row.path as NSString).abbreviatingWithTildeInPath)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if row.isMissing {
                                Text(t(.favoritesMissingBadge))
                                    .font(.caption2)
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
                        .font(.caption2)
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
                .font(.caption)
                .foregroundStyle(.secondary)

            if rows.isEmpty {
                Text(t(.memoryNone))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(rows, id: \.bundleID) { row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.bundleID).font(.callout)
                            Text(L10n.format(.appsDefaultFolderFormat, language: language,
                                             (row.path as NSString).abbreviatingWithTildeInPath))
                                .font(.caption)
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
                            .font(.caption)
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
                .font(.caption)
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
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(Color.accentColor.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(granted ? Color.green : Color.secondary)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button(t(.onboardingAuthorize)) { action() }
            }
        }
    }
}
