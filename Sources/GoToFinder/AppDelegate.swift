import AppKit
import SwiftUI
import GoToFinderKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var store: SQLiteStore?
    private var coordinator: AppCoordinator?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var testPanel: NSOpenPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // 截图/自动化入口：--language=zhHans|en 固定界面语言；
        // --switch-language-after=2 --switch-language-to=en 用于验证运行时切换无需重启。
        if let raw = CommandLine.arguments.first(where: { $0.hasPrefix("--language=") }),
           let value = AppLanguage(rawValue: String(raw.dropFirst("--language=".count))) {
            UserDefaults.standard.set(value.rawValue, forKey: L10n.defaultsKey)
        }
        if let raw = CommandLine.arguments.first(where: { $0.hasPrefix("--switch-language-after=") }),
           let delay = Double(raw.dropFirst("--switch-language-after=".count)),
           let toRaw = CommandLine.arguments.first(where: { $0.hasPrefix("--switch-language-to=") }),
           let value = AppLanguage(rawValue: String(toRaw.dropFirst("--switch-language-to=".count))) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                UserDefaults.standard.set(value.rawValue, forKey: L10n.defaultsKey)
                NotificationCenter.default.post(name: L10n.didChangeNotification, object: nil)
            }
        }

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
        NotificationCenter.default.addObserver(self, selector: #selector(languageDidChange),
                                               name: L10n.didChangeNotification, object: nil)

        // 自检入口（--test-dialog / --open-settings / --show-onboarding / --show-quick-search / --show-overlay）
        // 不弹引导，避免遮挡界面截图。
        let automationFlags = ["--test-dialog", "--open-settings", "--show-onboarding",
                               "--show-quick-search", "--show-overlay"]
        let isAutomation = automationFlags.contains { CommandLine.arguments.contains($0) }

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

        if CommandLine.arguments.contains("--test-dialog") {
            // 自动化自测入口：启动后直接打开一个本进程的 NSOpenPanel。
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openTestDialog()
            }
        } else if CommandLine.arguments.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.openSettings()
            }
        } else if CommandLine.arguments.contains("--show-onboarding") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.showOnboarding()
            }
        } else if CommandLine.arguments.contains("--show-quick-search") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.coordinator?.quickSearch.show()
            }
        } else if CommandLine.arguments.contains("--show-overlay") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.coordinator?.toggleGlobalOverlay()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stop()
    }

    private func installStatusItem() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "folder.badge.gearshape",
                                     accessibilityDescription: "GoToFinder")
            ?? NSImage(systemSymbolName: "folder", accessibilityDescription: "GoToFinder")
        let menu = NSMenu()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        for entry in AppMenu.items(version: version) {
            if let action = entry.action {
                let menuItem = NSMenuItem(title: entry.title, action: selector(for: action),
                                          keyEquivalent: key(for: action))
                menuItem.target = self
                menu.addItem(menuItem)
            } else {
                // 版本号：只展示，不可点击。
                let menuItem = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
                menuItem.isEnabled = false
                menu.addItem(menuItem)
            }
        }
        menu.addItem(.separator())
        let testItem = NSMenuItem(title: L10n.t(.menuTestDialog),
                                  action: #selector(openTestDialog), keyEquivalent: "")
        testItem.target = self
        menu.addItem(testItem)
        let diagnoseItem = NSMenuItem(title: L10n.t(.menuDiagnose),
                                      action: #selector(diagnosePanel), keyEquivalent: "")
        diagnoseItem.target = self
        menu.addItem(diagnoseItem)
        item.menu = menu
        statusItem = item
    }

    @objc private func languageDidChange() {
        installStatusItem()
        settingsWindow?.title = L10n.t(.settingsWindowTitle)
        onboardingWindow?.title = L10n.t(.onboardingWindowTitle)
    }

    private func selector(for action: AppMenuAction) -> Selector {
        switch action {
        case .openSettings: return #selector(openSettings)
        case .openLogs: return #selector(openLogsFolder)
        case .cleanupPanels: return #selector(cleanupPanels)
        case .quit: return #selector(quit)
        }
    }

    private func key(for action: AppMenuAction) -> String {
        switch action {
        case .openSettings: return ","
        case .quit: return "q"
        default: return ""
        }
    }

    // MARK: - Windows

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
            loadQuickSearchHotKeyStatus: { [weak self] in
                self?.coordinator?.quickSearchHotKeyStatusText() ?? ""
            },
            loadGlobalOverlayHotKeyStatus: { [weak self] in
                self?.coordinator?.globalOverlayHotKeyStatusText() ?? ""
            },
            initialTab: initialSettingsTab,
            initialBehaviorTab: CommandLine.arguments.contains("--behavior-tab=search") ? 1 : 0
        )
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 360),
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
    }

    private var initialSettingsTab: SettingsTab {
        guard let raw = CommandLine.arguments.first(where: { $0.hasPrefix("--settings-tab=") }),
              let tab = SettingsTab(rawValue: String(raw.dropFirst("--settings-tab=".count))) else {
            return .general
        }
        return tab
    }

    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === settingsWindow else { return }
        settingsWindow = nil
        coordinator?.overlay.passthroughKeys = false
        coordinator?.overlay.lowerForSettings(false)
    }

    private func showOnboarding() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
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
