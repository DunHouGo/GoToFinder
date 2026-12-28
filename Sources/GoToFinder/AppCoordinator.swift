import AppKit
import GoToFinderKit

@MainActor
final class AppCoordinator {
    let store: SQLiteStore
    let settings = AppSettings()
    let monitor = PanelMonitor()
    let jumper = DialogJumper(trace: { line in Diagnostics.shared.log("jump: \(line)") })
    let overlay = OverlayController()
    /// Finder 目录跟踪必须常驻，与面板是否打开无关。
    let finderTracker = FinderDirectoryTracker()
    /// 全局快速搜索（⌥Space / 双击 Ctrl）。
    lazy var quickSearch = QuickSearchController(store: store, coordinator: self)
    /// 剪贴板路径询问：唤起/切换焦点时读一次剪贴板。探针模式（--flag）不弹窗，避免遮挡截图。
    /// 默认关闭；用户在设置页显式开启后才读剪贴板（隐私敏感）。
    lazy var clipboardPrompt = ClipboardPathPrompt(
        coordinator: self,
        enabled: { [weak self] in
            guard let self else { return false }
            return self.settings.clipboardPathPromptEnabled
                && !CommandLine.arguments.contains { $0.hasPrefix("--") }
        })
    private let hotKey = GlobalHotKey(id: 1, label: "quick search")
    private var hotKeyObserver: NSObjectProtocol?
    /// 打开设置窗口（由 AppDelegate 接线）；齿轮与右键 Settings… 都走这里。
    var onOpenSettings: (() -> Void)?
    /// 面板浮层与无面板浮层共用同一个不变量，但关闭逻辑按会话隔离。
    private var session = OverlaySessionState()

    /// 单浮层不变量：同一时间只有一个当前面板，切换面板时先销毁旧浮层。
    private var tracker = ActivePanelTracker()
    /// 浮层层级跟随面板窗口（被别的窗口盖住时一起被盖住，而不是收起浮层）。
    private let zOrderMonitor = OverlayZOrderMonitor()
    /// 自动跳转的“只尝试一次”记录：面板关闭/目录变化/fingerprint 变化时重算。
    private var autoJumpGate = AutoJumpGate()
    /// 跳转代际：新请求作废旧请求，旧结果不再回写 UI。
    private let jumpGate = JumpRequestGate()
    /// 撤销、自动、手动三个跳转入口共用：任意时刻只有一个 jump 在写表单/发 Return。
    private let jumpQueue = SerialTaskQueue()
    /// 浮层“当前目录”chip：显示路径只给兜底值，AX 读取在后台完成并按代际回写。
    private var panelDirectoryChip = PanelDirectoryChipState()
    /// 运行时权限检测（AX / PostEvent 被撤销后不重启也能降级）。
    private var permissionWatchTask: Task<Void, Never>?
    /// Finder 侧边栏收藏（sfl4）。读不到时为空 + 设置页给出 FDA 状态，分组静默隐藏。
    private var finderSidebarEntries: [FinderSidebarEntry] = []
    private var finderSidebarLoadedAt: Date?
    private var finderSidebarDirty = true
    /// Finder 浏览记录：目录变化驻留满 3 秒后并入 visits（连续相同目录去重）。
    private var finderBrowseRecorder = FinderBrowseRecorder()
    private var finderBrowseLastSeenPath: String?
    private var finderBrowseTimer: DispatchWorkItem?
    private(set) var fdaStatus: FDAStatus = .unknown
    /// 基准模式（--bench-panels）不触发自动跳转，避免污染测量与用户数据。
    private let isBenchmark = CommandLine.arguments.contains("--bench-panels")
    private lazy var permissionMonitor = PermissionMonitor(
        read: {
            RuntimePermissions(accessibility: Permissions.accessibilityTrusted,
                               postEvent: Permissions.postEventTrusted)
        },
        onChange: { [weak self] transition, state in
            Task { @MainActor in
                self?.handlePermissionChange(transition, state)
            }
        })

    init(store: SQLiteStore) {
        self.store = store
        zOrderMonitor.overlay = overlay
        overlay.model.onJump = { [weak self] item in self?.jump(item) }
        overlay.model.onOpenFile = { [weak self] item in self?.openFile(item) }
        overlay.model.onQueryChangedForFiles = { [weak self] query in
            self?.refreshFileItems(query: query)
        }
        overlay.model.onOpenInFinder = { [weak self] item in self?.openInFinder(item) }
        overlay.model.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        overlay.model.onCopyPath = { path in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        }
        overlay.model.onReveal = { path in
            NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
        }
        overlay.model.onJumpFinder = { [weak self] in self?.jumpToFinderDirectory() }
        overlay.model.onFavorite = { [weak self] index in self?.jumpToFavorite(index) }
        overlay.model.onToggleFavorite = { [weak self] item in
            guard let self else { return }
            let newValue = !item.isFavorite
            do {
                try self.store.setFavorite(path: item.path, favorite: newValue)
                Diagnostics.shared.log("memory: favorite \(newValue ? "added" : "removed") path=\(item.path)")
            } catch {
                Diagnostics.shared.error("memory: favorite write failed path=\(item.path): \(error.localizedDescription)")
            }
            if let panel = self.tracker.current {
                self.refreshItems(for: panel)
            } else if self.overlay.isGlobalSession {
                self.overlay.model.items = self.globalItems(bundleID: self.frontmostContext().bundleID)
            }
        }
        overlay.model.onSetDefaultForApp = { [weak self] item in
            guard let self, let panel = self.tracker.current else { return }
            do {
                try self.store.setAppDefault(bundleID: panel.bundleID, path: item.path)
                Diagnostics.shared.log("memory: default for \(panel.bundleID) path=\(item.path)")
            } catch {
                Diagnostics.shared.error("memory: default write failed app=\(panel.bundleID): \(error.localizedDescription)")
            }
            self.refreshItems(for: panel)
        }
        overlay.model.onRemoveFromRecent = { [weak self] item in
            guard let self else { return }
            do {
                try self.store.removeFromRecent(path: item.path)
                Diagnostics.shared.log("memory: removed from recent path=\(item.path)")
            } catch {
                Diagnostics.shared.error("memory: remove recent failed path=\(item.path): \(error.localizedDescription)")
            }
            if let panel = self.tracker.current {
                self.refreshItems(for: panel)
            } else if self.overlay.isGlobalSession {
                self.overlay.model.items = self.globalItems(bundleID: self.frontmostContext().bundleID)
            }
        }
        // 撤销自动跳转：把面板跳回自动跳转前的目录，不再写一条新历史。
        overlay.onUndoAutoJump = { [weak self] path in
            self?.undoAutoJump(to: path)
        }
        // Retry 必须真的重跑一次跳转：按失败时记录的路径重新发起。
        overlay.model.onRetry = { [weak self] path in
            guard let self else { return }
            guard self.tracker.current != nil else {
                self.overlay.showFailure(message: L10n.t(.overlayFailureClosedRetry), path: nil, retryable: false)
                return
            }
            let item = self.overlay.model.items.first(where: { $0.path == path })
                ?? FolderSuggestion(id: -1, path: path, displayName: (path as NSString).lastPathComponent,
                                    score: 0, visitCount: 0, lastVisited: nil,
                                    isFavorite: false, isAppMemory: false, isMissing: false)
            Diagnostics.shared.log("retry jump path=\(path)")
            self.jump(item)
        }
    }

    func start() {
        monitor.onAppear = { [weak self] panel in self?.panelAppeared(panel) }
        monitor.onUpdate = { [weak self] panel in
            guard let self, self.tracker.updated(panel) else { return }
            self.overlay.updatePosition(for: panel)
            self.zOrderMonitor.update(panel: panel)
        }
        monitor.onClose = { [weak self] pid in
            guard let self, self.tracker.closed(pid: pid) else { return }
            self.zOrderMonitor.stop()
            // 面板关了就重新允许“同位置重开”的自动跳转；在途跳转全部作废。
            self.autoJumpGate.panelClosed(pid: pid)
            self.jumpGate.invalidateAll()
            // 只结束面板会话：面板关闭绝不能顺手把无面板浮层也关掉。
            guard self.session.end(.panel) else {
                Diagnostics.shared.log("panel closed pid=\(pid) ignored: session="
                    + "\(self.session.active?.rawValue ?? "-")")
                return
            }
            self.hideOverlay(reason: "panel closed pid=\(pid)")
        }
        monitor.start()
        zOrderMonitor.onHide = { [weak self] reason in
            guard let self else { return }
            self.zOrderMonitor.stop()
            if let pid = self.tracker.closedCurrent() {
                self.monitor.dropSession(pid: pid)
                if reason.shouldResetAutoJumpGate {
                    self.autoJumpGate.panelClosed(pid: pid)
                }
                self.jumpGate.invalidateAll()
            }
            guard self.session.end(.panel) else { return }
            self.hideOverlay(reason: "panel session ended: \(reason.text)")
        }
        overlay.prewarm()
        overlay.onQuickSearch = { [weak self] in
            guard let self, self.settings.quickSearchInvocation.usesDoubleControl else { return }
            self.quickSearch.toggle()
        }
        // 浮层无论因为什么原因收起（Esc / 点外面 / 跳转后关闭），都必须结束对应会话；
        // 否则残留的 .global 会话会让 ⌥G 再也没有反应，直到重启 App。
        overlay.onHide = { [weak self] mode in
            guard let self else { return }
            self.zOrderMonitor.stop()
            // 收起后不再接受在途的文件搜索结果，避免重新唤出时闪出上一次的内容。
            self.fileSearchWork?.cancel()
            _ = self.fileSearchGate.begin()
            switch mode {
            case .global: self.session.end(.global)
            case .panel: self.session.end(.panel)
            }
        }
        applyHotKey()
        hotKeyObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyHotKey() }
        }
        finderTracker.onUpdate = { [weak self] update in
            self?.finderDirectoryChanged(update)
        }
        finderTracker.start()
        reloadFinderSidebarIfNeeded()
        if settings.historyRetentionDays > 0 {
            pruneHistory(keepingDays: settings.historyRetentionDays)
        }
        permissionMonitor.pollNow()
        startPermissionWatch()
        if !Permissions.accessibilityTrusted {
            pollPermission()
        }
        Diagnostics.shared.log("coordinator started, ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted) autoJump=\(settings.autoJumpEnabled) priority=\(settings.autoJumpPriority.rawValue) freshness=\(settings.autoJumpFreshnessMinutes)m")
    }

    func stop() {
        monitor.stop()
        zOrderMonitor.stop()
        finderTracker.stop()
        permissionWatchTask?.cancel()
        permissionWatchTask = nil
        hotKey.unregister()
        if let hotKeyObserver { NotificationCenter.default.removeObserver(hotKeyObserver) }
        hotKeyObserver = nil
        quickSearch.close()
    }

    private func applyHotKey(force: Bool = false) {
        let invocation = settings.quickSearchInvocation
        let binding = settings.quickSearchHotkeyBinding
        if invocation.usesHotkey {
            if force || HotkeyRegistrationPolicy.shouldReRegister(currentPreset: hotKey.registered?.encoded,
                                                                 desiredPreset: binding.encoded) {
                hotKey.register(binding) { [weak self] in
                    self?.quickSearch.toggle()
                }
            }
        } else if hotKey.registered != nil {
            // 用户显式选了「只双击 Ctrl」：热键必须真的注销，否则等于没改。
            hotKey.unregister()
        }
    }

    /// 设置页录制的新组合：严格走 Carbon、不静默降级。
    /// 被别的 App 占用时把旧键装回去，并把系统返回的真实原因交给界面显示。
    func recordQuickSearchHotkey(_ candidate: HotkeyBinding) -> String? {
        guard HotkeyBinding.isValid(candidate) else { return HotkeyRecorder.needsModifierMessage }
        let previous = settings.quickSearchHotkeyBinding
        let action: () -> Void = { [weak self] in self?.quickSearch.toggle() }
        hotKey.register(candidate, allowFallback: false, action: action)
        switch HotkeyConflictDecision.afterRegistration(status: hotKey.status.registerStatus,
                                                        candidate: candidate,
                                                        previous: previous) {
        case .applied:
            settings.quickSearchHotkeyBinding = candidate
            // 唤起方式可能是「只双击 Ctrl」：录制只改键值，是否注册仍按原来的选择。
            applyHotKey(force: true)
            return nil
        case let .reverted(previousKey, reason):
            hotKey.register(previousKey, allowFallback: true, action: action)
            return reason
        }
    }

    /// 设置页写入键之后立即执行的动作，映射表在 `SettingsChangePlan`（Kit）。
    func applySettingsChange(_ key: String) {
        for effect in SettingsChangePlan.effects(forKey: key) {
            switch effect {
            case .reRegisterHotkeys:
                applyHotKey(force: true)
            case .pruneHistory:
                if settings.historyRetentionDays > 0 {
                    pruneHistory(keepingDays: settings.historyRetentionDays)
                }
            case .refreshPanelCandidates:
                if let panel = tracker.current {
                    refreshItems(for: panel)
                }
            case .repositionOverlay:
                if let panel = tracker.current {
                    overlay.updatePosition(for: panel)
                }
            case .refreshOverlayAppearance:
                overlay.model.surfaceOpacity = OverlaySurfaceOpacity.opacity(
                    percent: settings.overlaySurfaceOpacityPercent)
            case .applyClickMode:
                if settings.overlayClickMode == .off {
                    hideOverlay(reason: "settings: click mode off")
                }
            case .applyDockPolicy:
                // 由 AppDelegate 的 onSetShowInDock 立即切换 activationPolicy。
                break
            case .rescanApplicationCatalog:
                quickSearch.rescanApplicationCatalog()
            case .relocalize:
                NotificationCenter.default.post(name: L10n.didChangeNotification, object: nil)
            }
        }
    }

    /// 设置页显示真实注册结果：register != 0 就是被别的 App 占用。
    func quickSearchHotKeyStatusText() -> String {
        // 正常注册时按钮本身已经显示组合键，只在异常时补一行说明。
        guard hotKey.mechanism != .carbon else { return "" }
        return hotKeyStatusText(label: L10n.t(.hotkeyQuickLabel),
                         preset: settings.quickSearchHotkeyBinding.displayName,
                         status: hotKey.status,
                         mechanism: hotKey.mechanism,
                         advice: L10n.t(.hotkeyQuickAdvice))
    }

    /// 菜单栏用的一行真实状态；热键正常时返回 nil，不占菜单空间。
    func hotkeyMenuStatusText() -> String? {
        guard hotKey.mechanism != .carbon else { return nil }
        return "\(settings.quickSearchHotkeyBinding.displayName) "
            + "\(hotKey.status.summary) \(mechanismLabel(hotKey.mechanism))"
    }

    private func mechanismLabel(_ mechanism: HotkeyMechanism) -> String {
        switch mechanism {
        case .carbon: return "carbon"
        case .eventMonitor: return "fallback=monitor"
        case .none: return "inactive"
        }
    }

    private func hotKeyStatusText(label: String, preset: String,
                                  status: HotKeyRegistrationStatus,
                                  mechanism: HotkeyMechanism, advice: String) -> String {
        if mechanism == .eventMonitor {
            let failedStatus = status.registerStatus != 0 ? status.registerStatus : status.handlerStatus
            let head = L10n.format(.hotkeyStatusFormat, label, preset,
                                   "\(status.summary) "
                                       + HotkeyRegistrationPolicy.osStatusReason(failedStatus))
            return "\(head) · \(L10n.t(.hotkeyFallbackStatus))"
        }
        guard status.isRegistered else {
            let head = L10n.format(.hotkeyStatusFormat, label, preset,
                                   "\(status.summary) "
                                       + HotkeyRegistrationPolicy.osStatusReason(status.registerStatus))
            return "\(head) · \(advice)"
        }
        return L10n.format(.hotkeyStatusFormat, label, preset, L10n.t(.hotkeyRegistered))
    }

    private func finderDirectoryChanged(_ update: FinderDirectoryUpdate) {
        do {
            try store.setFinderDirectory(path: update.path, source: update.source, at: update.capturedAt)
            Diagnostics.shared.log("memory: finder_state saved path=\(update.path) source=\(update.source)")
        } catch {
            Diagnostics.shared.error("memory: finder_state save failed path=\(update.path): \(error.localizedDescription)")
        }
        // Finder 导航即视为侧边栏可能变化：标记脏，5 分钟节流内只读一次 sfl4。
        finderSidebarDirty = true
        reloadFinderSidebarIfNeeded()
        scheduleFinderBrowseCheck(update)
    }

    /// 目录变化时重置停留计时；同一路径的重复事件（touch）不重置，
    /// 计时到点由 `flushFinderBrowse` 判定是否写入浏览记录。
    private func scheduleFinderBrowseCheck(_ update: FinderDirectoryUpdate) {
        finderBrowseRecorder.directoryChanged(to: update.path, at: update.capturedAt)
        guard update.path != finderBrowseLastSeenPath else { return }
        finderBrowseLastSeenPath = update.path
        finderBrowseTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushFinderBrowse() }
        finderBrowseTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + finderBrowseRecorder.dwellInterval,
                                      execute: work)
    }

    private func flushFinderBrowse() {
        guard let path = finderBrowseRecorder.evaluate(now: Date()) else { return }
        do {
            _ = try store.record(JumpRecord(path: path, bundleID: nil, appName: nil,
                                            source: .finderBrowse))
            Diagnostics.shared.log("memory: visit appended source=finder_browse path=\(path)")
        } catch {
            Diagnostics.shared.error("memory: finder browse write failed path=\(path): \(error.localizedDescription)")
        }
    }

    /// 启动后必读；之后只在 Finder 有变化且满 5 分钟时重读。失败只写日志，不弹窗。
    private func reloadFinderSidebarIfNeeded() {
        guard FinderSidebarPolicy.shouldReload(lastLoaded: finderSidebarLoadedAt,
                                               now: Date(), finderChanged: finderSidebarDirty)
        else { return }
        let result = FinderSidebarSource.read()
        finderSidebarLoadedAt = Date()
        finderSidebarDirty = false
        fdaStatus = FDAStatus.detect(result)
        switch result {
        case .loaded(let entries):
            finderSidebarEntries = entries
            Diagnostics.shared.log("finder sidebar loaded entries=\(entries.count)")
        case .failed(let failure):
            finderSidebarEntries = []
            Diagnostics.shared.log("finder sidebar unavailable \(failure.displayReason) "
                + "(group hidden) fda=\(fdaStatus.isGranted)")
        }
    }

    /// 把 Finder 侧边栏收藏合并进候选：与自家收藏同路径不重复，独立 group/标签。
    private func withFinderSidebar(_ items: [FolderSuggestion]) -> [FolderSuggestion] {
        let favorites = (try? store.favoritePaths()) ?? []
        let entries = FinderSidebarPolicy.visibleEntries(sidebar: finderSidebarEntries,
                                                         favorites: favorites,
                                                         enabled: settings.showFinderSidebar)
        guard !entries.isEmpty else { return items }
        let extra = entries.enumerated().map { index, entry in
            FolderSuggestion(id: -1000 - Int64(index), path: entry.path,
                             displayName: entry.name,
                             score: 0, visitCount: 0, lastVisited: nil,
                             isFavorite: false, isAppMemory: false,
                             isMissing: !DirectoryExistenceCache.isExistingDirectory(entry.path),
                             isFinderSidebar: true)
        }
        return items + extra
    }

    /// 2 秒一轮的运行时权限采样：撤销后立即降级，恢复后自动解除只读。
    private func startPermissionWatch() {
        permissionWatchTask?.cancel()
        permissionWatchTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self else { return }
                self.permissionMonitor.pollNow()
            }
        }
    }

    private var currentPermissions: RuntimePermissions {
        permissionMonitor.current
            ?? RuntimePermissions(accessibility: Permissions.accessibilityTrusted,
                                  postEvent: Permissions.postEventTrusted)
    }

    private func permissionReadOnlyMessage(_ permissions: RuntimePermissions) -> String {
        L10n.format(.overlayPermissionLostFormat,
                    permissions.unavailableMessage ?? L10n.t(.errorAccessibility))
    }

    private func handlePermissionChange(_ transition: PermissionTransition,
                                        _ state: RuntimePermissions) {
        switch transition {
        case .revoked(let permissions):
            let message = permissionReadOnlyMessage(permissions)
            Diagnostics.shared.error("permissions revoked while running: "
                + "ax=\(permissions.accessibility) postEvent=\(permissions.postEvent)")
            overlay.setReadOnly(message: message)
        case .restored:
            Diagnostics.shared.log("permissions restored: jumping re-enabled "
                + "ax=\(state.accessibility) postEvent=\(state.postEvent)")
            overlay.setReadOnly(message: nil)
            overlay.showStatus(L10n.t(.overlayPermissionRestored), isError: false)
        case .baseline, .unchanged:
            break
        }
    }

    /// 用户在系统设置里授权后，无需重启 App 即可开始监听（AX 允许这样做时）。
    private func pollPermission() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if Permissions.accessibilityTrusted {
                Diagnostics.shared.log("accessibility granted; restarting monitor and finder tracker")
                self.monitor.restart()
                self.finderTracker.restart()
            } else {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self.pollPermission()
            }
        }
    }

    func restartMonitor() {
        monitor.restart()
    }

    func observeOwnProcess() {
        // PanelMonitor 只监听 .regular App；测试面板属于本进程（accessory），手动挂上。
        monitor.observe(pid: getpid())
    }

    private func panelAppeared(_ panel: PanelInfo) {
        switch tracker.appeared(panel) {
        case .ignore:
            // 同一个面板的重复事件：只同步位置，不重建浮层。
            overlay.updatePosition(for: panel)
            zOrderMonitor.update(panel: panel)
            return
        case .replace:
            // 面板切换：旧浮层立即销毁，避免残留；旧面板的在途跳转一并作废。
            jumpGate.invalidateAll()
            hideOverlay(reason: "replaced by panel pid=\(panel.pid) kind=\(panel.kind.rawValue)")
        case .show:
            break
        }
        // 面板优先：无面板浮层不能“黏”在新的文件面板上。
        if session.beginPanel() == .global {
            hideOverlay(reason: "global overlay dismissed by panel pid=\(panel.pid)")
        }
        present(panel)
        zOrderMonitor.start(panel: panel)
    }

    // MARK: - 无面板全局浮层

    func toggleGlobalOverlay() {
        let mode: OverlaySessionMode? = overlay.isVisible ? overlay.model.sessionMode : nil
        switch GlobalOverlayToggle.decide(isOverlayVisible: overlay.isVisible,
                                          overlayMode: mode, sessionActive: session.active) {
        case .close:
            session.end(.global)
            hideOverlay(reason: "global overlay toggled off")
            return
        case .ignored:
            Diagnostics.shared.log("global overlay ignored: overlay visible mode=\(mode?.rawValue ?? "-") "
                + "session=\(session.active?.rawValue ?? "-")")
            return
        case .open:
            break
        }
        // 会话残留（例如点外面关闭后没清）：先清掉，保证一次按键就能重新打开。
        if session.isGlobal { session.end(.global) }
        guard session.beginGlobal() else {
            Diagnostics.shared.log("global overlay ignored: session="
                + "\(session.active?.rawValue ?? "-")")
            return
        }
        let context = frontmostContext()
        let items = globalItems(bundleID: context.bundleID)
        // 无面板浮层没有“当前面板目录”，作废在途的面板目录读取，避免写进别的会话。
        panelDirectoryChip.invalidate()
        overlay.showGlobal(appName: context.name, items: items)
    }

    /// 当前前台 App；自己是前台（例如设置窗口）时退到菜单栏 App。
    private func frontmostContext() -> (bundleID: String?, name: String?) {
        let own = Bundle.main.bundleIdentifier
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier == own {
            let menuBar = NSWorkspace.shared.menuBarOwningApplication
            return (menuBar?.bundleIdentifier, menuBar?.localizedName)
        }
        return (frontmost?.bundleIdentifier, frontmost?.localizedName)
    }

    private func globalItems(bundleID: String?) -> [FolderSuggestion] {
        let favorites = ((try? store.favoritePaths()) ?? []).map {
            GlobalOverlayEntry(path: $0)
        }
        var appMemory: [GlobalOverlayEntry] = []
        if let bundleID, let row = (try? store.appMemory(for: bundleID)) ?? nil {
            appMemory = [GlobalOverlayEntry(path: row.path, lastVisited: row.lastUsed)]
        }
        let recent = ((try? store.recentFolders(limit: 30)) ?? []).map {
            GlobalOverlayEntry(path: $0.path, visits: $0.visits, lastVisited: $0.lastVisited)
        }
        return GlobalOverlayContent.suggestions(favorites: favorites,
                                                appMemory: appMemory,
                                                recent: recent,
                                                exclusions: ExclusionStore().rules)
    }

    /// 无面板浮层的执行动作：在 Finder 中打开目录并关闭浮层。不自动串接之后弹出的面板。
    private func openInFinder(_ item: FolderSuggestion) {
        session.end(.global)
        hideOverlay(reason: "global overlay open in Finder path=\(item.path)")
        let opened = NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
        Diagnostics.shared.log("global overlay open Finder path=\(item.path) ok=\(opened)")
    }

    private func present(_ panel: PanelInfo) {
        // 面板出现期间让 Finder 的深度扫描让路，避免与 AX 读取争用。
        finderTracker.suspend(for: 2.0)

        let latency = LatencyTrace(label: "panel", start: panel.appearedAt)
        latency.mark("ax", at: panel.infoReadyAt)

        let clickMode = isBenchmark ? OverlayClickMode.singleJump : settings.overlayClickMode
        let overlayEnabled = clickMode != .off
        // 横栏第一个 chip 是“面板当前目录”。AX 读取要 200ms+，绝不能挡在浮层显示前：
        // 先用兜底值立刻显示，后台读完再按代际回写。
        let (directoryToken, initialDirectory) = panelDirectoryChip.beginDisplay(
            fallback: (try? store.finderDirectory())?.path)
        overlay.model.currentFolderPath = initialDirectory
        // 先亮 loading 态，再读候选：空面板不会看起来像卡住。
        if overlayEnabled {
            overlay.show(panelInfo: panel, items: [], isLoading: true,
                         reason: "panel appeared pid=\(panel.pid) kind=\(panel.kind.rawValue)",
                         trace: latency)
            startPanelDirectoryRead(panel, token: directoryToken)
        }
        let items = withFinderSidebar((try? store.suggestions(for: panel.bundleID,
                                                             exclusions: ExclusionStore().rules,
                                                             trace: latency)) ?? [])
        if overlayEnabled {
            overlay.setItems(items)
            latency.mark("items")
        } else {
            Diagnostics.shared.log("overlay disabled by settings pid=\(panel.pid)")
        }
        Diagnostics.shared.log("panel appeared pid=\(panel.pid) app=\(panel.bundleID) kind=\(panel.kind.rawValue) items=\(items.count)")

        guard !isBenchmark else {
            reportLatency(latency)
            return
        }
        guard settings.autoJumpEnabled else {
            Diagnostics.shared.log("auto jump disabled by settings pid=\(panel.pid) app=\(panel.bundleID)")
            reportLatency(latency)
            return
        }
        // 权限在运行中被撤销：立即降级为只读浮层，不读目录、不发键。
        let permissions = currentPermissions
        guard permissions.canJump else {
            let message = permissionReadOnlyMessage(permissions)
            Diagnostics.shared.log("auto jump skipped: permissions missing "
                + "ax=\(permissions.accessibility) postEvent=\(permissions.postEvent) pid=\(panel.pid)")
            overlay.setReadOnly(message: message)
            reportLatency(latency)
            return
        }
        // 安全输入开启时合成按键会被丢弃：不读目录、不发键，只提示。
        guard !SecureInput.isEnabled else {
            Diagnostics.shared.log("auto jump skipped: secure input enabled pid=\(panel.pid) app=\(panel.bundleID)")
            overlay.showStatus(L10n.t(.overlaySecureInputSkip), isError: false)
            reportLatency(latency)
            return
        }

        let now = Date()
        let finder = try? store.finderDirectory()
        let appMemory = try? store.appMemory(for: panel.bundleID)
        // 常路径只查一次 app_memory；只有“没有记忆”时才需要额外确认是否被按 App 关闭。
        if appMemory == nil,
           (try? store.appAutoJumpAllowed(bundleID: panel.bundleID)) == false {
            Diagnostics.shared.log("auto jump skipped: per-app auto_jump disabled app=\(panel.bundleID)")
            reportLatency(latency)
            return
        }
        let panelDirectoryPath = PanelPathReader.currentDirectory(for: panel)?.path
        let panelDirectoryLabel = PanelPathReader.directoryLabel(for: panel)
        // 读不到面板自身目录就不自动跳（含折叠态 Save 面板），避免跳完必判 unverified 并弹红错。
        guard AutoJumpPolicy.canAutoJump(panelDirectoryPath: panelDirectoryPath) else {
            Diagnostics.shared.log("auto jump skipped: panel directory unreadable pid=\(panel.pid) "
                + "kind=\(panel.kind.rawValue) （避免跳到面板已经在的目录或无法复核）")
            reportLatency(latency)
            return
        }
        // 同一面板 + 同一目录只自动跳一次；关闭/重开、目录变化、fingerprint 变化都会重算。
        let panelKeyDirectory = panelDirectoryPath ?? panelDirectoryLabel
        guard autoJumpGate.shouldAttempt(panel: panel, panelDirectory: panelKeyDirectory) else {
            Diagnostics.shared.log("auto jump skipped: already attempted pid=\(panel.pid) "
                + "dir=\(panelKeyDirectory ?? "-")")
            reportLatency(latency)
            return
        }
        let freshness = TimeInterval(settings.autoJumpFreshnessMinutes * 60)
        let decision = AutoJumpPolicy.decide(AutoJumpInput(
            finderPath: finder?.path,
            finderCapturedAt: finder?.updatedAt,
            appMemoryPath: appMemory?.path,
            panelCurrentPath: panelDirectoryPath,
            now: now,
            freshness: freshness,
            priority: settings.autoJumpPriority
        ))

        latency.mark("decision")
        let finderAge = finder.map { String(format: "%.1f", now.timeIntervalSince($0.updatedAt) / 60) } ?? "-"
        let inputs = "finder=\(finder?.path ?? "-") finderAge=\(finderAge)m "
            + "appMemory=\(appMemory?.path ?? "-") panelDir=\(panelDirectoryPath ?? "<unreadable>") "
            + "priority=\(settings.autoJumpPriority.rawValue) freshness=\(settings.autoJumpFreshnessMinutes)m"
        Diagnostics.shared.log("auto jump decision \(decision.summary) pid=\(panel.pid) app=\(panel.bundleID) \(inputs)")
        reportLatency(latency)

        guard case .jump(let target, _, _) = decision else { return }
        autoJumpGate.markAttempt(panel: panel, panelDirectory: panelKeyDirectory)
        let fingerprint = panel.fingerprint
        let token = jumpGate.begin()
        let gate = jumpGate

        Task { [weak self] in
            guard let self else { return }
            // 500ms 是等面板稳定；放在队列外，避免后续手动跳转被这段时间堵住。
            try? await Task.sleep(nanoseconds: 500_000_000)
            self.jumpQueue.enqueue { [weak self] in
                guard let self else { return }
                guard let live = self.tracker.current, live.fingerprint == fingerprint else {
                    Diagnostics.shared.log("auto jump aborted: panel changed before jump")
                    return
                }
                guard gate.isLatest(token) else {
                    Diagnostics.shared.log("auto jump aborted: superseded before start")
                    return
                }
                let result = await self.jumper.jump(to: target, panel: live,
                                                    shouldAbort: { !gate.isLatest(token) })
                guard gate.isLatest(token) else {
                    Diagnostics.shared.log("auto jump result discarded: superseded target=\(target) result=\(result)")
                    return
                }
                switch result {
                case .success:
                    // 红线：先复核面板真实目录，未通过不得写历史、不得显示成功。
                    let after = PanelPathReader.currentDirectory(for: live)
                    let label = PanelPathReader.directoryLabel(for: live)
                    let verification = JumpVerification.evaluate(target: target, panelDirAfter: after?.path)
                    Diagnostics.shared.log("auto jump verify target=\(target) "
                        + "panelDir=\(after?.path ?? "<unreadable>") "
                        + "saveWhere=\(label ?? "-") evidence=\(verification.evidence)")
                    guard verification.passed else {
                        let detail = "panelDir after=\"\(after?.path ?? "<unreadable>")\" "
                            + "evidence=\(verification.evidence)"
                        Diagnostics.shared.error("auto jump unverified: \(detail)")
                        self.overlay.showFailure(
                            message: JumpFailure.jumpNotConfirmed(detail: detail).errorDescription
                                ?? L10n.t(.overlayFailureAuto),
                            path: target, retryable: true)
                        return
                    }
                    do {
                        _ = try self.store.record(JumpRecord(path: target, bundleID: live.bundleID,
                                                            appName: live.appName, source: .dialogOpen))
                        Diagnostics.shared.log("memory: visits+app_memory appended source=dialog_open "
                            + "app=\(live.bundleID) path=\(target)")
                    } catch {
                        Diagnostics.shared.error("memory: auto jump write failed path=\(target): \(error.localizedDescription)")
                    }
                    self.refreshItems(for: live)
                    let displayName = (target as NSString).lastPathComponent
                    if let previous = panelDirectoryPath {
                        self.overlay.showAutoJumpUndo(
                            message: L10n.format(.overlayAutoJumpedFormat, displayName),
                            previous: previous,
                            target: target)
                    } else {
                        self.overlay.showStatus(L10n.format(.overlayStatusJumpedFormat, displayName),
                                                isError: false)
                    }
                    Diagnostics.shared.log("auto jump ok -> \(target)")
                case .failure(let error):
                    Diagnostics.shared.error("auto jump failed: \(error.diagnostics)")
                    self.overlay.showFailure(message: error.errorDescription ?? L10n.t(.overlayFailureAuto),
                                              path: target, retryable: true)
                }
            }
        }
    }

    /// ⌃⌥F：跳到 Finder 当前目录（浮层内快捷键）。
    private func jumpToFinderDirectory() {
        guard let finder = try? store.finderDirectory(),
              FileManager.default.fileExists(atPath: finder.path) else {
            Diagnostics.shared.error("jump to Finder directory: no tracked directory")
            overlay.showFailure(message: L10n.t(.overlayFailureNoFinderDirectory),
                                path: nil, retryable: false)
            return
        }
        Diagnostics.shared.log("key: jump to Finder directory \(finder.path)")
        jump(FolderSuggestion(id: -2, path: finder.path,
                              displayName: (finder.path as NSString).lastPathComponent,
                              score: 0, visitCount: 0, lastVisited: finder.updatedAt,
                              isFavorite: false, isAppMemory: false, isMissing: false))
    }

    /// ⌃1–9：按持久化的收藏顺序跳到第 n 个收藏。
    private func jumpToFavorite(_ index: Int) {
        let paths: [String]
        do {
            paths = try store.favoritePaths()
        } catch {
            Diagnostics.shared.error("favorite shortcut: read failed: \(error.localizedDescription)")
            return
        }
        guard index >= 1, index <= paths.count else {
            Diagnostics.shared.log("favorite shortcut: no favorite at index=\(index) count=\(paths.count)")
            overlay.showStatus(L10n.format(.overlayStatusNoFavoriteFormat, index), isError: false)
            return
        }
        let path = paths[index - 1]
        Diagnostics.shared.log("favorite shortcut: index=\(index) path=\(path)")
        jump(FolderSuggestion(id: -Int64(index), path: path,
                              displayName: (path as NSString).lastPathComponent,
                              score: 0, visitCount: 0, lastVisited: nil,
                              isFavorite: true, isAppMemory: false,
                              isMissing: !DirectoryExistenceCache.isExistingDirectory(path)))
    }

    private func jump(_ item: FolderSuggestion, then completion: ((PanelInfo) async -> String?)? = nil) {
        let permissions = currentPermissions
        let panel = tracker.current
        switch JumpAdmissionPolicy.decide(isMissing: item.isMissing,
                                          hasPanel: panel != nil,
                                          canJump: permissions.canJump) {
        case .noPanel:
            overlay.showFailure(message: L10n.t(.overlayFailureClosed), path: item.path, retryable: false)
            return
        case .missing:
            // 失效收藏（例如删除目录后按 ⌃1）不能先写路径再等超时；直接降级提示。
            Diagnostics.shared.log("jump blocked: missing directory path=\(item.path)")
            overlay.showFailure(message: L10n.format(.overlayUnavailableFormat, item.displayName),
                                path: item.path, retryable: false)
            return
        case .readOnly:
            let message = permissionReadOnlyMessage(permissions)
            Diagnostics.shared.log("jump blocked: permissions missing "
                + "ax=\(permissions.accessibility) postEvent=\(permissions.postEvent) path=\(item.path)")
            overlay.setReadOnly(message: message)
            return
        case .allowed:
            break
        }
        guard let panel else { return }
        // 新请求立即作废所有在途请求；旧请求的失败不会再弹给用户。
        let token = jumpGate.begin()
        let gate = jumpGate
        overlay.showStatus(L10n.format(.overlayStatusJumpingFormat, item.displayName),
                           isError: false, progress: true)
        jumpQueue.enqueue { [weak self] in
            guard let self else { return }
            guard gate.isLatest(token) else {
                Diagnostics.shared.log("jump request superseded before start path=\(item.path)")
                return
            }
            guard let live = self.tracker.current, live.fingerprint == panel.fingerprint else {
                Diagnostics.shared.log("jump aborted: panel changed path=\(item.path)")
                return
            }
            // 注意：不要在这里先读 PanelPathReader。AX 读取实测要 300ms+，
            // 会排在 ⌘⇧G 之前，用户会感到“按了没反应”；jumper 自己会记录 before。
            let result = await self.jumper.jump(to: item.path, panel: live,
                                                shouldAbort: { !gate.isLatest(token) })
            // 结果回来时又出现了更新的请求：丢弃，不写成功/失败 UI。
            guard gate.isLatest(token) else {
                Diagnostics.shared.log("jump result discarded (superseded) path=\(item.path) "
                    + "result=\(result)")
                return
            }
            switch result {
            case .success:
                // 红线：只有面板真实目录复核到目标才算成功；否则不写历史、不显示绿色成功。
                let after = PanelPathReader.currentDirectory(for: live)?.path
                let verification = JumpVerification.evaluate(target: item.path, panelDirAfter: after)
                guard verification.passed else {
                    let detail = "panelDir after=\"\(after ?? "<unreadable>")\" "
                        + "evidence=\(verification.evidence)"
                    Diagnostics.shared.error("jump unverified \(live.bundleID) -> \(item.path) \(detail)")
                    self.overlay.showFailure(
                        message: JumpFailure.jumpNotConfirmed(detail: detail).errorDescription
                            ?? L10n.t(.overlayFailureJump),
                        path: item.path, retryable: true)
                    return
                }
                do {
                    _ = try self.store.record(JumpRecord(path: item.path, bundleID: live.bundleID,
                                                        appName: live.appName,
                                                        source: item.isFavorite ? .favorite : .dialogJump))
                    Diagnostics.shared.log("memory: visits+app_memory appended "
                        + "source=\(item.isFavorite ? "favorite" : "dialog_jump") "
                        + "app=\(live.bundleID) path=\(item.path)")
                } catch {
                    Diagnostics.shared.error("memory: manual jump write failed path=\(item.path): \(error.localizedDescription)")
                }
                self.refreshItems(for: live)
                let completionStatus = await completion?(live)
                self.overlay.showStatus(completionStatus ?? L10n.format(.overlayStatusJumpedFormat, item.displayName),
                                        isError: false)
                Diagnostics.shared.log("jump verified \(live.bundleID) -> \(item.path) "
                    + "panelDir after=\(after ?? "<unreadable>")")
            case .failure(let error):
                // 只有面板目录真的没变时才走这里：状态与日志都以实际目录为准。
                let after = PanelPathReader.currentDirectory(for: live)?.path
                Diagnostics.shared.error("jump failed \(live.bundleID) -> \(item.path) "
                    + "panelDir after=\(after ?? "<unreadable>")")
                let retryable: Bool
                if case .secureInput = error { retryable = false } else { retryable = true }
                self.overlay.showFailure(message: error.errorDescription ?? L10n.t(.overlayFailureJump),
                                          path: item.path, retryable: retryable)
            }
        }
    }

    /// 撤销自动跳转：跳回原目录，不写新历史；过期/面板已换时由 overlay 先拦截。
    private func undoAutoJump(to previous: String) {
        guard let panel = tracker.current else {
            overlay.showFailure(message: L10n.t(.overlayFailureClosed), path: previous, retryable: false)
            return
        }
        let permissions = currentPermissions
        guard permissions.canJump else {
            overlay.setReadOnly(message: permissionReadOnlyMessage(permissions))
            return
        }
        let token = jumpGate.begin()
        let gate = jumpGate
        let fingerprint = panel.fingerprint
        jumpQueue.enqueue { [weak self] in
            guard let self else { return }
            guard let live = self.tracker.current, live.fingerprint == fingerprint else {
                Diagnostics.shared.log("auto jump undo aborted: panel changed")
                return
            }
            guard gate.isLatest(token) else {
                Diagnostics.shared.log("auto jump undo aborted: superseded before start")
                return
            }
            let result = await self.jumper.jump(to: previous, panel: live,
                                                shouldAbort: { !gate.isLatest(token) })
            guard gate.isLatest(token) else {
                Diagnostics.shared.log("auto jump undo discarded: superseded previous=\(previous)")
                return
            }
            switch result {
            case .success:
                self.refreshItems(for: live)
                self.overlay.showStatus(
                    L10n.format(.overlayUndoneFormat, (previous as NSString).lastPathComponent),
                    isError: false)
                Diagnostics.shared.log("auto jump undo ok -> \(previous)")
            case .failure(let error):
                self.overlay.showFailure(message: error.errorDescription ?? L10n.t(.overlayFailureAuto),
                                          path: previous, retryable: true)
                Diagnostics.shared.error("auto jump undo failed: \(error.diagnostics)")
            }
        }
    }

    func testJump() {
        guard let panel = tracker.current else { return }
        guard let first = (try? store.suggestions(for: panel.bundleID,
                                                   exclusions: ExclusionStore().rules))?.first else { return }
        jump(first)
    }

    /// 当前文件面板；快速搜索用它决定“跳转到面板”还是“用 Finder 打开”。
    var currentPanel: PanelInfo? { tracker.current }

    /// 快速搜索执行：有面板就复用正常的跳转与复核链路；没有面板就用 Finder 打开该目录。
    func activate(path: String) {
        guard tracker.current != nil else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            Diagnostics.shared.log("quick search activate without panel -> Finder \(path)")
            return
        }
        let item = FolderSuggestion(id: -1, path: path, displayName: (path as NSString).lastPathComponent,
                                    score: 0, visitCount: 0, lastVisited: nil,
                                    isFavorite: false, isAppMemory: false, isMissing: false)
        jump(item)
    }

    /// 剪贴板询问 / 快速搜索结束后本 App 仍是前台；异步把焦点还给面板所属 App 并短暂等待就绪，
    /// 避免 DialogJumper 校验 frontmostPID 时误判 `.panelGone`。
    func activateAfterPrompt(path: String) {
        activateAfterDeactivating(path: path, source: "clipboard")
    }

    func activateAfterDeactivating(path: String, source: String) {
        guard let panel = tracker.current else {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            Diagnostics.shared.log("\(source) jump without panel -> Finder \(path)")
            return
        }
        NSRunningApplication(processIdentifier: panel.pid)?.activate()
        waitForFrontmostAndJump(panel: panel, path: path, source: source, remainingAttempts: 20)
    }

    private func waitForFrontmostAndJump(panel: PanelInfo, path: String, source: String,
                                         remainingAttempts: Int) {
        guard tracker.current?.pid == panel.pid else {
            Diagnostics.shared.log("\(source) jump aborted: panel changed path=\(path)")
            return
        }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == panel.pid || remainingAttempts <= 0 {
            activate(path: path)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self] in
            self?.waitForFrontmostAndJump(panel: panel, path: path, source: source,
                                          remainingAttempts: remainingAttempts - 1)
        }
    }

    /// 统一的端到端耗时日志：每段耗时 + 面板出现 → 浮层可见的总耗时。
    private func reportLatency(_ trace: LatencyTrace) {
        let summary = trace.summary
        Diagnostics.shared.log("latency panel→overlay \(summary)")
        LatencyMetrics.shared.record(totalMs: trace.totalMs, summary: summary,
                                     visibleAt: trace.time(of: "visible"))
    }

    /// 面板目录的 AX 读取一律在后台：浮层已经显示，读完再按代际回写 chip。
    /// 期间换了面板、换了目录或浮层已关闭，令牌失效，结果直接丢弃。
    private func startPanelDirectoryRead(_ panel: PanelInfo, token: Int) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let resolved = PanelPathReader.currentDirectory(for: panel)?.path
            await MainActor.run {
                guard let self, self.overlay.isVisible,
                      self.panelDirectoryChip.complete(token: token, resolved: resolved) else {
                    return
                }
                self.overlay.model.currentFolderPath = self.panelDirectoryChip.displayed
                Diagnostics.shared.log("overlay current dir=\(self.panelDirectoryChip.displayed ?? "-")")
            }
        }
    }

    /// 关闭浮层时一并作废在途的面板目录读取。
    private func hideOverlay(reason: String) {
        panelDirectoryChip.invalidate()
        overlay.hide(reason: reason)
    }

    private func refreshItems(for panel: PanelInfo) {
        reloadFinderSidebarIfNeeded()
        // 跳转/刷新后同样以面板真实目录为准，避免 chip 与“按当前目录搜索文件”用到旧目录。
        // 读取同样放到后台：刷新发生在已显示的浮层上，旧读取由代际令牌作废。
        let directoryToken = panelDirectoryChip.beginRefresh(
            fallback: (try? store.finderDirectory())?.path)
        overlay.model.currentFolderPath = panelDirectoryChip.displayed
        startPanelDirectoryRead(panel, token: directoryToken)
        let items = withFinderSidebar((try? store.suggestions(for: panel.bundleID,
                                                              exclusions: ExclusionStore().rules)) ?? [])
        overlay.setItems(items)
        overlay.model.setFileItems([])
        // 换了目录：在途的文件搜索不再对应当前目录，直接作废。
        fileSearchWork?.cancel()
        _ = fileSearchGate.begin()
    }

    private var fileSearchWork: DispatchWorkItem?
    /// 文件搜索的令牌：结果回来时确认它仍对应当前的输入与目录。
    private var fileSearchGate = LatestRequestGate()

    /// 文件只扫当前目录一层（不做全盘索引），防抖 120ms，沿用同一套后缀排除规则。
    private func refreshFileItems(query: String) {
        fileSearchWork?.cancel()
        let searchToken = fileSearchGate.begin()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard overlay.model.isBarMode, !trimmed.isEmpty,
              let directory = overlay.model.currentFolderPath else {
            overlay.model.setFileItems([])
            return
        }
        let rules = ExclusionStore().rules
        let work = DispatchWorkItem { [weak self] in
            let items = FileSearch.list(directory: directory, query: trimmed,
                                        exclusions: rules, limit: 40)
            DispatchQueue.main.async {
                // 慢盘上旧请求可能晚于新请求返回；只要期间输入/目录/会话变了就丢弃。
                guard let self, self.fileSearchGate.isCurrent(searchToken) else { return }
                self.overlay.model.setFileItems(items)
                Diagnostics.shared.log("file search dir=\(directory) query=\"\(trimmed)\" results=\(items.count)")
            }
        }
        fileSearchWork = work
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// 文件行：先跳到父目录（走既有链路并复核），再尝试把文件名写进面板输入框。
    /// 写不进或读回不一致时停在父目录并明确提示，绝不报“已选中”。
    private func openFile(_ item: SearchResultItem) {
        let parent = (item.path as NSString).deletingLastPathComponent
        guard !parent.isEmpty else { return }
        let suggestion = FolderSuggestion(id: -3, path: parent,
                                          displayName: (parent as NSString).lastPathComponent,
                                          score: 0, visitCount: 0, lastVisited: nil,
                                          isFavorite: false, isAppMemory: false, isMissing: false)
        Diagnostics.shared.log("file click: name=\(item.name) parent=\(parent)")
        jump(suggestion) { live in
            let outcome = PanelFilenameWriter.write(item.name, panel: live)
            Diagnostics.shared.log("file click: filenameWrite name=\(item.name) "
                + "written=\(outcome.written) readback=\(outcome.readback ?? "-") "
                + "selected=\(outcome.selected)")
            return outcome.selected
                ? L10n.format(.overlayFilenameSelectedFormat, item.name)
                : L10n.t(.overlayJumpedParentFolder)
        }
    }

    /// App 启动目录（快速搜索 App 模式的扫描来源）。
    func appSearchRootEntries() -> [AppSearchRootEntry] {
        AppSearchRootsStore().entries()
    }

    func addAppSearchRoot(path: String) {
        AppSearchRootsStore().add(path)
        Diagnostics.shared.log("settings: app search root added")
    }

    func removeAppSearchRoot(path: String) {
        AppSearchRootsStore().remove(path)
        Diagnostics.shared.log("settings: app search root removed")
    }

    func resetAppSearchRoots() {
        AppSearchRootsStore().resetUserRoots()
        Diagnostics.shared.log("settings: app search roots reset")
    }

    func clearData() {
        try? store.clearAll()
        AppLaunchStore().clearRecent()
        overlay.setItems([])
        overlay.model.selectionUserDriven = false
    }

    // MARK: - 设置页：三类记忆各自可看、可清

    func memorySummary() -> SQLiteStore.MemorySummary? {
        try? store.memorySummary()
    }

    func clearRecentMemory() {
        do {
            try store.clearRecent()
            Diagnostics.shared.log("memory: cleared recent visits")
        } catch {
            Diagnostics.shared.error("memory: clear recent failed: \(error.localizedDescription)")
        }
        refreshCurrentPanel()
    }

    func clearAppMemory() {
        do {
            try store.clearAppMemory()
            Diagnostics.shared.log("memory: cleared app memory")
        } catch {
            Diagnostics.shared.error("memory: clear app memory failed: \(error.localizedDescription)")
        }
        refreshCurrentPanel()
    }

    func clearFinderMemory() {
        do {
            try store.clearFinderState()
            Diagnostics.shared.log("memory: cleared finder state")
        } catch {
            Diagnostics.shared.error("memory: clear finder state failed: \(error.localizedDescription)")
        }
        refreshCurrentPanel()
    }

    func favoritePaths() -> [String] {
        (try? store.favoritePaths()) ?? []
    }

    func favoriteRows() -> [FavoriteRow] {
        (try? store.favoriteRows()) ?? []
    }

    func recentRows(limit: Int = 50) -> [RecentFolderRow] {
        (try? store.recentFolders(limit: limit)) ?? []
    }

    /// 导入 Finder 侧边栏收藏；解析失败向上抛出，由界面给出可读提示。
    func importFinderFavorites(data: Data) throws -> Int {
        let paths = try FinderSidebarImport.paths(from: data)
        for path in paths {
            try store.setFavorite(path: path, favorite: true)
        }
        Diagnostics.shared.log("memory: imported finder favorites count=\(paths.count)")
        return paths.count
    }

    func reorderFavorites(paths: [String]) {
        do {
            try store.reorderFavorites(paths: paths)
            Diagnostics.shared.log("memory: favorites reordered count=\(paths.count)")
        } catch {
            Diagnostics.shared.error("memory: reorder favorites failed: \(error.localizedDescription)")
        }
    }

    func unpinFavorite(path: String) {
        do {
            try store.setFavorite(path: path, favorite: false)
            Diagnostics.shared.log("memory: favorite removed path=\(path)")
        } catch {
            Diagnostics.shared.error("memory: favorite remove failed path=\(path): \(error.localizedDescription)")
        }
        refreshCurrentPanel()
    }

    func clearFavorites() {
        do {
            try store.clearFavorites()
            Diagnostics.shared.log("memory: cleared favorites")
        } catch {
            Diagnostics.shared.error("memory: clear favorites failed: \(error.localizedDescription)")
        }
        refreshCurrentPanel()
    }

    func appMemoryRows() -> [AppMemoryRow] {
        (try? store.appMemoryRows(limit: 200)) ?? []
    }

    func setAppAutoJump(bundleID: String, enabled: Bool) {
        do {
            try store.setAppAutoJump(bundleID: bundleID, enabled: enabled)
            Diagnostics.shared.log("memory: app auto_jump bundle=\(bundleID) enabled=\(enabled)")
        } catch {
            Diagnostics.shared.error("memory: set auto_jump failed bundle=\(bundleID): \(error.localizedDescription)")
        }
    }

    func setAppPinned(bundleID: String, pinned: Bool) {
        do {
            try store.setAppPinned(bundleID: bundleID, pinned: pinned)
            Diagnostics.shared.log("memory: app pinned bundle=\(bundleID) pinned=\(pinned)")
        } catch {
            Diagnostics.shared.error("memory: set pinned failed bundle=\(bundleID): \(error.localizedDescription)")
        }
    }

    func exportMemoryJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(store.exportSnapshot())
    }

    func pruneHistory(keepingDays: Int) {
        do {
            try store.pruneHistory(keepingDays: keepingDays)
            Diagnostics.shared.log("memory: pruned history keepingDays=\(keepingDays)")
        } catch {
            Diagnostics.shared.error("memory: prune history failed: \(error.localizedDescription)")
        }
    }

    private func refreshCurrentPanel() {
        guard let panel = tracker.current else { return }
        refreshItems(for: panel)
    }
}
