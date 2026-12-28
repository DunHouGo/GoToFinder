import AppKit
import SwiftUI
import GoToFinderKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var store: SQLiteStore?
    private var coordinator: AppCoordinator?
    private let updates = UpdateController()
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    /// 退出项引用：动态分组要插到它前面的分隔线处，保证“退出”始终是最末一项。
    private weak var statusQuitItem: NSMenuItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var testPanel: NSOpenPanel?
    /// App 激活（切换到 GoToFinder）时检查剪贴板。
    private var activationObserver: NSObjectProtocol?
    /// 菜单展开期间不弹剪贴板询问，避免弹窗盖住系统菜单。
    private var statusMenuIsOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 双实例：第二个实例注册热键必然失败，且用户感知是“热键全都不灵”。
        // CLI/探针模式（带 --flag）不拦，避免自己挡住诊断入口。
        let isCLIMode = ProbeArguments.all.contains { $0.hasPrefix("--") }
        if !isCLIMode, let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != getpid() }
                .filter { !CLIMarker.isCLI(pid: $0.processIdentifier) }
            if SingleInstancePolicy.shouldTerminateSecondInstance(
                ownBundleID: bundleID,
                otherRunningBundleIDs: others.compactMap { $0.bundleIdentifier }) {
                Diagnostics.shared.log("duplicate instance rejected pid=\(getpid()) "
                    + "existing=\(others.map { Int($0.processIdentifier) })")
                presentAlert(title: L10n.t(.appAlreadyRunningTitle),
                             message: L10n.t(.appAlreadyRunningMessage))
                NSApp.terminate(nil)
                return
            }
        }

        applyActivationPolicy(for: AppSettings().showInDock)
        installCrashHandler()

        // 截图/自动化入口：--language=zhHans|en 固定界面语言；
        // --switch-language-after=2 --switch-language-to=en 用于验证运行时切换无需重启。
        if let raw = ProbeArguments.all.first(where: { $0.hasPrefix("--language=") }),
           let value = AppLanguage(rawValue: String(raw.dropFirst("--language=".count))) {
            UserDefaults.standard.set(value.rawValue, forKey: L10n.defaultsKey)
        }
        if let raw = ProbeArguments.all.first(where: { $0.hasPrefix("--switch-language-after=") }),
           let delay = Double(raw.dropFirst("--switch-language-after=".count)),
           let toRaw = ProbeArguments.all.first(where: { $0.hasPrefix("--switch-language-to=") }),
           let value = AppLanguage(rawValue: String(toRaw.dropFirst("--switch-language-to=".count))) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                UserDefaults.standard.set(value.rawValue, forKey: L10n.defaultsKey)
                NotificationCenter.default.post(name: L10n.didChangeNotification, object: nil)
            }
        }

        // 旧版把「快捷键」和「双击 Ctrl」拆成两个开关；启动时先一次性迁成新的单选，
        // 保证设置页读到的就是迁移后的值，旧键也不会再被任何读取路径撞见。
        AppSettings().migrateLegacySettings()

        do {
            let store = try SQLiteStore()
            let coordinator = AppCoordinator(store: store)
            self.store = store
            self.coordinator = coordinator
            coordinator.onOpenSettings = { [weak self] in self?.openSettings() }
            coordinator.start()
            Diagnostics.shared.log("app launched; ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
        } catch {
            presentAlert(title: L10n.t(.appDbOpenTitle),
                         message: L10n.format(.appDbOpenMessage, error.localizedDescription))
        }

        installStatusItem()
        updates.onChange = { [weak self] in self?.installStatusItem() }
        if !isCLIMode { updates.start() }
        // 切换焦点回 GoToFinder 时也检查一次剪贴板；同一份内容只问一次。
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.statusMenuIsOpen else { return }
                self.coordinator?.clipboardPrompt.presentIfNeeded(trigger: "app activated")
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(languageDidChange),
                                               name: L10n.didChangeNotification, object: nil)

        // 截图探针：只改本进程外观，不动系统深色模式。
        if let flag = ProbeArguments.all.first(where: { $0.hasPrefix("--appearance=") }) {
            let value = String(flag.dropFirst("--appearance=".count))
            NSApp.appearance = NSAppearance(named: value == "dark" ? .darkAqua : .aqua)
        }

        // 自检入口（--test-dialog / --open-settings / --show-onboarding / --show-quick-search / --show-overlay / --show-bar）
        // 不弹引导，避免遮挡界面截图。
        let automationFlags = ["--test-dialog", "--open-settings", "--show-onboarding",
                               "--show-quick-search", "--show-overlay", "--show-bar",
                               "--dump-status-items", "--show-status-menu", "--show-bar-menu"]
        let isAutomation = automationFlags.contains { ProbeArguments.all.contains($0) }

        if !isAutomation {
            let settings = AppSettings()
            let missingPermissions = !Permissions.accessibilityTrusted || !Permissions.postEventTrusted
            // 首次启动，或权限丢失（典型场景：App 从 dist 移到 /Applications 后 TCC 需要重新确认），
            // 都给一个明确的两步授权引导，而不是静默不工作。
            if !settings.hasCompletedOnboarding || missingPermissions {
                if !Permissions.accessibilityTrusted {
                    Permissions.requestAccessibilityPrompt()
                }
                showOnboarding()
            }
        }

        if ProbeArguments.all.contains("--test-dialog") {
            // 自动化自测入口：启动后直接打开一个本进程的 NSOpenPanel。
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openTestDialog()
            }
        } else if ProbeArguments.all.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openSettings()
            }
        } else if ProbeArguments.all.contains("--show-onboarding") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.showOnboarding()
            }
        } else if ProbeArguments.all.contains("--show-quick-search") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.coordinator?.quickSearch.show()
            }
        } else if ProbeArguments.all.contains("--show-overlay") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.coordinator?.toggleGlobalOverlay()
            }
        } else if ProbeArguments.all.contains("--show-bar") {
            let expanded = ProbeArguments.all.contains("--bar-expanded")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showBarProbe(expanded: expanded)
            }
        } else if ProbeArguments.all.contains("--show-status-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                self?.showStatusMenuProbe()
            }
        } else if ProbeArguments.all.contains("--show-bar-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showBarProbe(expanded: false)
                // 让菜单具备面板上下文：分组菜单才会出现“整理 / 路径工具”。
                self?.coordinator?.overlay.model.currentFolderPath = NSHomeDirectory()
                self?.coordinator?.overlay.model.globalAppName = "Finder"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    self?.coordinator?.overlay.showBarMenu()
                }
            }
        }

        if ProbeArguments.all.contains("--dump-status-items") {
            // 等菜单栏完成布局后再读 frame，才能看到“是否被折叠到屏幕外”。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                self?.dumpStatusItems()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stop()
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    /// Dock 入口：菜单栏图标被第三方工具折叠时的可靠替代。
    /// 默认 `.accessory`（只在菜单栏）；开启 Show in Dock 后变 `.regular`，Cmd+Tab 可切。
    private func applyActivationPolicy(for showInDock: Bool) {
        let activation = DockVisibilityPolicy.activation(for: showInDock)
        switch activation {
        case .regular: NSApp.setActivationPolicy(.regular)
        case .accessory: NSApp.setActivationPolicy(.accessory)
        }
        if showInDock { NSApp.activate(ignoringOtherApps: true) }
        Diagnostics.shared.log("activation policy=\(activation.rawValue) showInDock=\(showInDock)")
    }

    /// Dock 图标被点击且没有窗口时，打开设置页，保证 Dock 入口可落地。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openSettings() }
        return true
    }

    private func installStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        // 图标优先级：SF Symbol（按 Apple 度量设计的方形 template）→ 应用图标同款字形
        // → 打包的 AppIcon → 文字 "GF"。每一级都必须产出 18×18 方形画布，
        // 任一级取不到时也要保证 status item 有内容，否则宽度塌成 0 就完全看不见。
        let symbolName = StatusItemPresentationPolicy.preferredSymbolName
        let symbolImage = Self.statusItemSymbolImage(symbolName)
        let glyphImage = StatusItemGlyph.image()
        let appIconImage = Self.statusItemAppIcon()
        let presentation = StatusItemPresentationPolicy.decide(
            symbolName: symbolName,
            symbolAvailable: symbolImage != nil,
            appGlyphAvailable: glyphImage != nil,
            appIconAvailable: appIconImage != nil)

        let image: NSImage?
        switch presentation.icon {
        case .symbol: image = symbolImage
        case .appGlyph: image = glyphImage
        case .appIcon: image = appIconImage
        case .text: image = nil
        }
        // 规范不变式：`NSImage.size` 必须是 18×18 正方形；状态项宽度由系统排版得出，
        // 这里不碰 button/item 的 frame。各来源已在生成时做 aspect-fit，这里只复核尺寸。
        if let image, image.size != StatusItemIconSizing.square {
            image.size = StatusItemIconSizing.square
        }
        image?.isTemplate = presentation.isTemplate
        let button = item.button
        button?.image = image
        button?.title = presentation.title
        button?.font = {
            if case .text = presentation.icon {
                return NSFont.systemFont(ofSize: StatusItemIconSizing.side)
            }
            return nil
        }()
        button?.imagePosition = image == nil ? .noImage
            : (presentation.title.isEmpty ? .imageOnly : .imageLeft)
        button?.toolTip = "GoToFinder"

        let menu = NSMenu()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        // 顺序、分组、版本号与热键状态全部由 `AppMenu` 决定；这里只做 NSMenu 接线。
        for entry in AppMenu.items(version: version,
                                   hotkeyStatus: coordinator?.hotkeyMenuStatusText(),
                                   updateVersion: updates.available?.version) {
            if entry.isSeparator {
                menu.addItem(.separator())
                continue
            }
            if let action = entry.action {
                let menuItem = NSMenuItem(title: entry.title,
                                          action: selector(for: action),
                                          keyEquivalent: key(for: action))
                menuItem.target = self
                menu.addItem(menuItem)
                if action == .quit { statusQuitItem = menuItem }
            } else {
                // 版本号 / 热键状态：只展示，不可点击。
                let menuItem = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                menuItem.isEnabled = false
                menu.addItem(menuItem)
            }
        }
        menu.delegate = self

        // 左键唤起快速搜索浮层（与 ⌥G 一致），右键弹这条菜单：
        // 平时不挂 menu，点击才会走 button action；右键时临时挂上再 performClick。
        item.menu = nil
        item.isVisible = true
        statusMenu = menu
        if let button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            _ = button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        let imageSize = image.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "nil"
        Diagnostics.shared.log("status item installed icon=\(presentation.icon) "
            + "template=\(presentation.isTemplate) image=\(imageSize) "
            + "title=\(presentation.title.isEmpty ? "-" : presentation.title) "
            + "length=\(item.length)")

        // 菜单栏管理工具（Hidden Bar / Bartender）折叠时会把窗口移到屏幕外，
        // 布局完成后复核一次并给出可执行线索。
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.logStatusItemVisibility()
        }
    }

    /// SF Symbol 直接作为 template 使用：按“墨迹高度对齐邻居 13pt”放进 18×18 方形画布。
    /// 不用 `SymbolConfiguration(pointSize: 18)` —— 实测它会把符号放大成 27×21pt，
    /// 画布变成非方形，违反状态项 18×18 的规范。
    private static func statusItemSymbolImage(_ name: String) -> NSImage? {
        StatusItemSymbolIcon.image(named: name)
    }

    /// SF Symbol 失败时用打包的 AppIcon 缩成 18×18 template 图；再失败返回 nil（由文字兜底）。
    private static func statusItemAppIcon() -> NSImage? {
        let icon = NSImage(named: NSImage.applicationIconName)
            ?? Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
                .flatMap(NSImage.init(contentsOf:))
            ?? NSImage(named: "AppIcon")
        guard let icon else { return nil }
        let copy = icon.copy() as? NSImage ?? icon
        copy.size = StatusItemIconSizing.square
        copy.isTemplate = true
        return copy
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event.map {
            $0.type == .rightMouseUp || $0.modifierFlags.contains(.control)
        } ?? false
        if isSecondary {
            guard let menu = statusMenu else { return }
            statusItem?.menu = menu
            sender.performClick(nil)
            statusItem?.menu = nil
            return
        }
        Diagnostics.shared.log("status item: left click → toggle global overlay")
        // 只在浮层未打开时询问剪贴板；已经打开时这次点击是“关闭”，不该被打断。
        if coordinator?.overlay.isVisible != true,
           coordinator?.clipboardPrompt.presentIfNeeded(trigger: "status item") == .jumped {
            return
        }
        coordinator?.toggleGlobalOverlay()
    }

    private func statusItemScreenFrame() -> NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func statusItemIsOnScreen() -> Bool {
        guard let frame = statusItemScreenFrame() else { return false }
        return NSScreen.screens.contains { screen in
            StatusItemPresentationPolicy.isOnScreen(
                frameX: Double(frame.minX), frameWidth: Double(frame.width),
                screenMinX: Double(screen.frame.minX), screenMaxX: Double(screen.frame.maxX))
        }
    }

    private func logStatusItemVisibility() {
        guard let frame = statusItemScreenFrame() else { return }
        if !statusItemIsOnScreen() {
            Diagnostics.shared.log("status item parked off-screen frame=\(Self.describe(frame)); "
                + "菜单栏可能被 Hidden Bar/Bartender 折叠，请展开隐藏区或把 GoToFinder 加入常显列表")
        }
    }

    /// 截图探针：构造一份可复现的横栏（带真实分组数据），不改用户设置。
    private func showBarProbe(expanded: Bool) {
        guard let coordinator else { return }
        coordinator.overlay.placementModeOverride = .bottom
        let visible = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panelFrame = CGRect(x: visible.midX - 360, y: visible.minY + 160,
                                width: 720, height: 440)
        let panel = PanelInfo(pid: 0, bundleID: "probe", appName: "Preview", kind: .save,
                              frame: panelFrame, identifier: "probe", title: "Save")
        let now = Date()
        let items = [
            FolderSuggestion(id: 1, path: "/Users/demo/Documents", displayName: "Documents",
                             score: 3, visitCount: 18, lastVisited: now,
                             isFavorite: true, isAppMemory: false, isMissing: false,
                             isFinderSidebar: false),
            FolderSuggestion(id: 2, path: "/Users/demo/Downloads", displayName: "Downloads",
                             score: 2, visitCount: 9, lastVisited: now.addingTimeInterval(-3600),
                             isFavorite: true, isAppMemory: false, isMissing: false,
                             isFinderSidebar: false),
            FolderSuggestion(id: 3, path: "/Users/demo/dev/GoToFinder", displayName: "GoToFinder",
                             score: 1, visitCount: 5, lastVisited: now.addingTimeInterval(-86400),
                             isFavorite: false, isAppMemory: true, isMissing: false,
                             isFinderSidebar: false),
        ]
        _ = coordinator.overlay.show(panelInfo: panel, items: items, reason: "probe")
        if expanded {
            coordinator.overlay.model.query = "o"
            coordinator.overlay.model.inputFocused = true
            coordinator.overlay.model.onResultsChanged?()
        }
    }

    /// 截图探针：把状态栏菜单按真实位置弹出，供截图；不改任何菜单内容。
    private func showStatusMenuProbe() {
        guard let menu = statusMenu, let button = statusItem?.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: button)
    }

    /// `--dump-status-items`：打印本进程状态项数量、按钮 frame、图标尺寸、isVisible、是否在屏幕内。
    private func dumpStatusItems() {
        var lines: [String] = []
        lines.append("status-items: count=\(statusItem == nil ? 0 : 1) "
            + "systemThickness=\(NSStatusBar.system.thickness)")
        if let item = statusItem, let button = item.button {
            let frame = statusItemScreenFrame()
            let onScreen = statusItemIsOnScreen()
            let image = button.image
            let contentVisible = StatusItemPresentationPolicy.isVisible(
                hasImage: image != nil, title: button.title, width: Double(button.frame.width))
            lines.append("item: visible=\(item.isVisible) length=\(item.length) "
                + "menuAttached=\(item.menu != nil) hasStoredMenu=\(statusMenu != nil)")
            lines.append("button: frame=\(Self.describe(button.frame)) "
                + "windowVisible=\(button.window?.isVisible ?? false) "
                + "windowFrame=\(button.window.map { Self.describe($0.frame) } ?? "-")")
            lines.append("screen: frame=\(frame.map(Self.describe) ?? "-") onScreen=\(onScreen) "
                + "screens=\(NSScreen.screens.map { Self.describe($0.frame) }.joined(separator: " | "))")
            let imageInfo = image.map {
                "size=\(Int($0.size.width))x\(Int($0.size.height)) template=\($0.isTemplate) "
                    + "reps=\($0.representations.map { "\($0.pixelsWide)x\($0.pixelsHigh)" }.joined(separator: ","))"
            } ?? "nil"
            lines.append("image: \(imageInfo) title=\"\(button.title)\" "
                + "imagePosition=\(button.imagePosition.rawValue)")
            lines.append("presentation: contentVisible=\(contentVisible) "
                + "contentWidth=\(Int(button.frame.width))")
            if !onScreen, let frame {
                lines.append("hint: 状态项窗口在屏幕外（x=\(Int(frame.minX))）；若装了 "
                    + "Hidden Bar/Bartender，请展开隐藏区或把 GoToFinder 加入常显列表")
            }
        } else {
            lines.append("item: statusItem=nil 或 button=nil")
        }
        for line in lines {
            print(line)
            Diagnostics.shared.log(line)
        }
        Diagnostics.shared.flush()
        exit(0)
    }

    private static func describe(_ rect: NSRect) -> String {
        String(format: "(%.0f,%.0f,%.0f,%.0f)",
               rect.origin.x, rect.origin.y, rect.width, rect.height)
    }

    private static let quickMenuTag = 900

    /// 本地崩溃收集：Objective-C 异常写进诊断日志；Swift 运行时崩溃仍需系统报告。
    private func installCrashHandler() {
        NSSetUncaughtExceptionHandler { exception in
            Diagnostics.shared.error("uncaught exception: \(exception.name.rawValue) "
                + "reason=\(exception.reason ?? "-") "
                + "stack=\(exception.callStackSymbols.joined(separator: " | "))")
            Diagnostics.shared.flush()
        }
    }

    /// 菜单每次展开时重建“收藏 / 最近目录”，保持最新状态。
    func menuWillOpen(_ menu: NSMenu) {
        if menu === statusMenu { statusMenuIsOpen = true }
        for item in menu.items where item.tag == Self.quickMenuTag {
            menu.removeItem(item)
        }
        let sections = QuickMenuBuilder.sections(favorites: coordinator?.favoriteRows() ?? [],
                                                recent: coordinator?.recentRows() ?? [])
        guard !sections.isEmpty else { return }
        // 插在“退出”前的分隔线处：退出永远是最后一项（HIG 菜单惯例）。
        let isSeparator = menu.items.map(\.isSeparatorItem)
        guard let quitIndex = statusQuitItem.flatMap({ menu.items.firstIndex(of: $0) }),
              let boundary = StatusMenuOrdering.quickSectionInsertionIndex(
                  isSeparator: isSeparator, before: quitIndex) else { return }

        let leadingSeparator = NSMenuItem.separator()
        leadingSeparator.tag = Self.quickMenuTag
        menu.insertItem(leadingSeparator, at: boundary)

        for (offset, section) in sections.enumerated() {
            let parent = NSMenuItem(title: section.isFavorites ? L10n.t(.menuFavorites) : L10n.t(.menuRecent),
                                    action: nil, keyEquivalent: "")
            parent.tag = Self.quickMenuTag
            let submenu = NSMenu()
            for entry in section.entries {
                let item = NSMenuItem(title: entry.title, action: #selector(openQuickPath(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = entry.path
                item.toolTip = entry.path
                submenu.addItem(item)
            }
            parent.submenu = submenu
            menu.insertItem(parent, at: boundary + 1 + offset)
        }
    }

    /// 右键弹出后立刻把 menu 摘下来，保证下一次左键回到 button action（唤起浮层）。
    func menuDidClose(_ menu: NSMenu) {
        if menu === statusMenu { statusMenuIsOpen = false }
        guard menu === statusMenu else { return }
        statusItem?.menu = nil
    }

    @objc private func openQuickPath(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        Diagnostics.shared.log("menu: open path=\(path)")
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func languageDidChange() {
        installStatusItem()
        settingsWindow?.title = L10n.t(.settingsWindowTitle)
        onboardingWindow?.title = L10n.t(.onboardingWindowTitle)
    }

    private func selector(for action: AppMenuAction) -> Selector {
        switch action {
        case .openUpdate: return #selector(openUpdatePage)
        case .quickSearch: return #selector(openQuickSearch)
        case .openSettings: return #selector(openSettings)
        case .openLogs: return #selector(openLogsFolder)
        case .cleanupPanels: return #selector(cleanupPanels)
        case .testDialog: return #selector(openTestDialog)
        case .diagnose: return #selector(diagnosePanel)
        case .quit: return #selector(quit)
        }
    }

    @objc private func openUpdatePage() {
        updates.openDownloadPage()
    }

    @objc private func openQuickSearch() {
        coordinator?.quickSearch.toggle()
    }

    private func key(for action: AppMenuAction) -> String {
        switch action {
        case .openSettings: return ","
        case .quit: return "q"
        default: return ""
        }
    }

    // MARK: - Windows

    /// 设置页只读展示自动扫描档位；只数一次根目录，不预扫子树。
    private func autoScanDepthLabel() -> String {
        guard let store, let finder = (try? store.finderDirectory()) ?? nil else {
            return L10n.t(.scanDepthAutoUnknown)
        }
        let count = (try? FileManager.default.contentsOfDirectory(atPath: finder.path).count) ?? 0
        let automatic = ScanDepthPolicy.automaticDepth(rootEntryCount: count)
        let depth = ScanDepthPolicy.effectiveDepth(automatic: automatic,
                                                   legacyCap: AppSettings().legacyScanDepthCap)
        return L10n.format(.scanDepthAutoFormat, depth)
    }

    @objc private func openSettings() {
        if let window = settingsWindow {
            window.makeKeyAndOrderFront(nil)
            coordinator?.overlay.passthroughKeys = true
            coordinator?.overlay.lowerForSettings(true)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = SettingsView(
            onTestPanel: { [weak self] in self?.openTestDialog() },
            onDiagnose: { [weak self] in self?.diagnosePanel() },
            onClearData: { [weak self] in self?.coordinator?.clearData() },
            loadMemory: { [weak self] in self?.coordinator?.memorySummary() },
            onClearRecent: { [weak self] in self?.coordinator?.clearRecentMemory() },
            onClearAppMemory: { [weak self] in self?.coordinator?.clearAppMemory() },
            onClearFinderMemory: { [weak self] in self?.coordinator?.clearFinderMemory() },
            loadFavorites: { [weak self] in self?.coordinator?.favoriteRows() ?? [] },
            onUnpinFavorite: { [weak self] path in self?.coordinator?.unpinFavorite(path: path) },
            onClearFavorites: { [weak self] in self?.coordinator?.clearFavorites() },
            onReorderFavorites: { [weak self] paths in self?.coordinator?.reorderFavorites(paths: paths) },
            onImportFavorites: { [weak self] data in
                guard let coordinator = self?.coordinator else {
                    throw StoreError.openFailed("coordinator unavailable")
                }
                return try coordinator.importFinderFavorites(data: data)
            },
            loadAppMemory: { [weak self] in self?.coordinator?.appMemoryRows() ?? [] },
            onSetAppAutoJump: { [weak self] bundleID, enabled in
                self?.coordinator?.setAppAutoJump(bundleID: bundleID, enabled: enabled)
            },
            onSetAppPinned: { [weak self] bundleID, pinned in
                self?.coordinator?.setAppPinned(bundleID: bundleID, pinned: pinned)
            },
            exportMemoryJSON: { [weak self] in
                guard let coordinator = self?.coordinator else {
                    throw StoreError.openFailed("coordinator unavailable")
                }
                return try coordinator.exportMemoryJSON()
            },
            onPruneHistory: { [weak self] days in self?.coordinator?.pruneHistory(keepingDays: days) },
            loadQuickSearchHotKeyStatus: { [weak self] in
                self?.coordinator?.quickSearchHotKeyStatusText() ?? ""
            },
            loadQuickSearchHotkeyName: { [weak self] in
                self?.coordinator?.settings.quickSearchHotkeyBinding.displayName ?? ""
            },
            onRecordQuickSearchHotkey: { [weak self] binding in
                self?.coordinator?.recordQuickSearchHotkey(binding)
            },
            loadAutoScanDepthLabel: { [weak self] in
                self?.autoScanDepthLabel() ?? L10n.t(.scanDepthAutoUnknown)
            },
            loadFDAStatus: { [weak self] in self?.coordinator?.fdaStatus ?? .unknown },
            loadAppRoots: { [weak self] in self?.coordinator?.appSearchRootEntries() ?? [] },
            onAddAppRoot: { [weak self] path in self?.coordinator?.addAppSearchRoot(path: path) },
            onRemoveAppRoot: { [weak self] path in self?.coordinator?.removeAppSearchRoot(path: path) },
            onResetAppRoots: { [weak self] in self?.coordinator?.resetAppSearchRoots() },
            onSetShowInDock: { [weak self] enabled in
                self?.applyActivationPolicy(for: enabled)
            },
            loadUpdateState: { [weak self] in
                (self?.updates.statusText ?? "", self?.updates.available != nil)
            },
            onUpdateAction: { [weak self] in
                guard let updates = self?.updates else { return }
                updates.available == nil ? updates.check() : updates.openDownloadPage()
            },
            onSettingChanged: { [weak self] key in
                guard let self else { return }
                if key == "showInDock" {
                    self.applyActivationPolicy(for: AppSettings().showInDock)
                }
                self.coordinator?.applySettingsChange(key)
            },
            onPreviewOverlayOpacity: { [weak self] percent in
                // 拖动时只改内存模型做实时预览，UserDefaults 等松手才写。
                self?.coordinator?.overlay.model.surfaceOpacity =
                    OverlaySurfaceOpacity.opacity(percent: percent)
            },
            initialTab: initialSettingsTab,
            initialBehaviorTab: ProbeArguments.all.contains("--behavior-tab=search") ? 1 : 0
        )
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0,
                                                  width: SettingsMetrics.windowWidth,
                                                  height: SettingsMetrics.windowHeight),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = L10n.t(.settingsWindowTitle)
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
        // 设置窗口是 key window 时浮层保持打开（方便对照调整），但键盘必须交给设置页；
        // 同时把浮层降到普通层级，避免它盖住设置窗口。
        coordinator?.overlay.passthroughKeys = true
        coordinator?.overlay.lowerForSettings(true)
        NSApp.activate(ignoringOtherApps: true)
        // 不让窗口打开时自动聚焦到第一个文本框（否则数值框内容会被全选，误敲即改）。
        DispatchQueue.main.async { [weak window] in
            window?.makeFirstResponder(nil)
        }
    }

    private var initialSettingsTab: SettingsTab {
        guard let raw = ProbeArguments.all.first(where: { $0.hasPrefix("--settings-tab=") }),
              let tab = SettingsTab(rawValue: String(raw.dropFirst("--settings-tab=".count))) else {
            return .general
        }
        return tab
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        coordinator?.overlay.passthroughKeys = true
        coordinator?.overlay.lowerForSettings(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        coordinator?.overlay.passthroughKeys = false
        coordinator?.overlay.lowerForSettings(false)
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        settingsWindow = nil
        coordinator?.overlay.passthroughKeys = false
        coordinator?.overlay.lowerForSettings(false)
    }

    private func showOnboarding() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0,
                                                  width: SettingsMetrics.onboardingWidth,
                                                  height: SettingsMetrics.onboardingHeight),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = L10n.t(.onboardingWindowTitle)
        window.isReleasedWhenClosed = false
        let view = OnboardingView { [weak self] in
            AppSettings().hasCompletedOnboarding = true
            self?.onboardingWindow?.close()
            self?.onboardingWindow = nil
        }
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.makeKeyAndOrderFront(nil)
        onboardingWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Actions

    @objc private func openTestDialog() {
        guard testPanel == nil else {
            testPanel?.makeKeyAndOrderFront(nil)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = L10n.t(.menuTestDialog)
        panel.prompt = L10n.t(.appOKButton)
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.begin { [weak self] _ in
            self?.testPanel = nil
        }
        testPanel = panel
        // 测试面板属于本进程（accessory），需要手动挂监听。
        coordinator?.observeOwnProcess()
        Diagnostics.shared.log("test dialog opened")
    }

    @objc private func diagnosePanel() {
        guard Permissions.accessibilityTrusted else {
            presentAlert(title: L10n.t(.appAccessibilityTitle),
                         message: L10n.t(.appAccessibilityMessage),
                         openSettingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let url = AXTreeDumper.dumpAnyPanel()
            let alert = NSAlert()
            if let url {
                alert.messageText = L10n.t(.appReportTitle)
                alert.informativeText = url.path
                alert.addButton(withTitle: L10n.t(.appOpenReport))
                alert.addButton(withTitle: L10n.t(.appOKButton))
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(url)
                }
            } else {
                alert.messageText = L10n.t(.appReportMissingTitle)
                alert.informativeText = L10n.t(.appReportMissingMessage)
                alert.addButton(withTitle: L10n.t(.appOKButton))
                alert.runModal()
            }
        }
    }

    @objc private func openLogsFolder() {
        let folder = Diagnostics.shared.logFileURL.deletingLastPathComponent()
        NSWorkspace.shared.open(folder)
    }

    @objc private func cleanupPanels() {
        // 对前台 App 连发两次 Esc，关掉遗留的文件面板（与 --close-panels 同一套逻辑）。
        let front = NSWorkspace.shared.frontmostApplication
        let bundle = (front?.bundleIdentifier == Bundle.main.bundleIdentifier
                      ? NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier
                      : front?.bundleIdentifier)
        guard let bundle else {
            Diagnostics.shared.log("cleanup panels: no frontmost app")
            return
        }
        let code = WatchPanels.closePanels(bundleID: bundle)
        Diagnostics.shared.log("cleanup panels bundle=\(bundle) code=\(code)")
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func presentAlert(title: String, message: String, openSettingsURL: String? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if let openSettingsURL {
            alert.addButton(withTitle: L10n.t(.appOpenSettingsButton))
            alert.addButton(withTitle: L10n.t(.appLaterButton))
            if alert.runModal() == .alertFirstButtonReturn, let url = URL(string: openSettingsURL) {
                NSWorkspace.shared.open(url)
            }
        } else {
            alert.addButton(withTitle: L10n.t(.appOKButton))
            alert.runModal()
        }
    }
}
