import AppKit
import GoToFinderKit

private func argumentValue(for flag: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

let arguments = ProbeArguments.all

// 所有模式（含 CLI 探针）统一设一次进程级 AX 超时：默认无限等，目标窗口卡住时会冻住调用线程。
AXSupport.enableGlobalMessagingTimeout()

// 唯一在发布版也生效的参数：只打印本 App 自己的授权状态。
if CommandLine.arguments.contains("--check-permissions") {
    print("permissions: ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
    exit(Permissions.accessibilityTrusted ? 0 : 3)
}

// CLI/探针模式打标记，双实例保护据此忽略它们。
if arguments.contains(where: { $0.hasPrefix("--") }) {
    CLIMarker.markForCurrentProcess()
}

if arguments.contains("--probe-hotkeys") {
    MainActor.assumeIsolated { HotkeyProbe.run() }
} else if arguments.contains("--post-hotkeys") {
    MainActor.assumeIsolated { HotkeyProbe.postOnly() }
} else if arguments.contains("--probe-overlay") {
    if arguments.contains("--auto") {
        MainActor.assumeIsolated { OverlayProbe.runAuto() }
    } else {
        OverlayProbe.run()
    }
} else if arguments.contains("--probe-overlay-bar") {
    let raw = argumentValue(for: "--probe-overlay-bar", in: arguments) ?? "bottom"
    guard let mode = OverlayPlacementMode(rawValue: raw) else {
        print("usage: GoToFinder --probe-overlay-bar auto|bottom|top|side [--gap N] [--hover N]")
        exit(2)
    }
    let gap = Int(argumentValue(for: "--gap", in: arguments) ?? "") ?? 0
    let hover = argumentValue(for: "--hover", in: arguments).flatMap(Int.init)
    let opacity = Int(argumentValue(for: "--opacity", in: arguments) ?? "")
    let overflow = arguments.contains("--overflow") ? 4 : 0
    let query = arguments.contains("--expand") ? "doc"
        : (arguments.contains("--empty") ? "zzzz" : nil)
    let fileCount = query != nil && !arguments.contains("--empty") ? 8 : 0
    MainActor.assumeIsolated {
        OverlayBarProbe.run(mode: mode, gap: gap, hoverChip: hover, extraRecents: overflow,
                            query: query, fileCount: fileCount,
                            focusInput: arguments.contains("--focus"),
                            liveData: arguments.contains("--live"),
                            dark: arguments.contains("--dark"),
                            light: arguments.contains("--light"),
                            surfaceOpacityPercent: opacity)
    }
} else if arguments.contains("--probe-expansion-zorder") {
    MainActor.assumeIsolated {
        ExpansionZOrderProbe.run(seconds: Double(argumentValue(for: "--seconds", in: arguments) ?? "") ?? 10,
                                 shotPrefix: argumentValue(for: "--shot", in: arguments))
    }
} else if arguments.contains("--probe-focus-chain") {
    MainActor.assumeIsolated {
        OverlayFocusProbe.run(useSyntheticKeys: arguments.contains("--synthetic"),
                              hold: arguments.contains("--hold"),
                              focus: argumentValue(for: "--focus", in: arguments),
                              appearance: argumentValue(for: "--appearance", in: arguments))
    }
} else if arguments.contains("--probe-overlay-input") {
    let seconds = Double(argumentValue(for: "--seconds", in: arguments) ?? "") ?? 15
    let auto = arguments.contains("--auto")
    let trigger = argumentValue(for: "--trigger-app", in: arguments)
        ?? (auto ? "com.apple.TextEdit" : nil)
    MainActor.assumeIsolated {
        OverlayInputProbe.run(auto: auto, seconds: seconds, triggerBundleID: trigger)
    }
} else if arguments.contains("--probe-sheet-hide") {
    let seconds = Double(argumentValue(for: "--seconds", in: arguments) ?? "") ?? 40
    let target = argumentValue(for: "--target", in: arguments)
        ?? FileManager.default.homeDirectoryForCurrentUser.path + "/Desktop"
    let trigger = argumentValue(for: "--trigger-app", in: arguments) ?? "com.apple.TextEdit"
    MainActor.assumeIsolated {
        SheetHideProbe.run(target: target, seconds: seconds, triggerBundleID: trigger)
    }
} else if arguments.contains("--probe-key-tap") {
    MainActor.assumeIsolated { OverlayProbe.runKeyTapProbe() }
} else if arguments.contains("--bench-panels") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let bundle = argumentValue(for: "--trigger-app", in: arguments) ?? "com.apple.TextEdit"
    let iterations = Int(argumentValue(for: "--iterations", in: arguments) ?? "") ?? 10
    Task { @MainActor in
        let code = await PanelBenchmark.run(bundleID: bundle, iterations: iterations)
        exit(code)
    }
    application.run()
} else if arguments.contains("--probe-panel-writes") {
    guard let target = argumentValue(for: "--probe-panel-writes", in: arguments), target.hasPrefix("/") else {
        print("usage: GoToFinder --probe-panel-writes /绝对/目录")
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await PanelWriteProbe.run(target: target)
        exit(code)
    }
    application.run()
} else if arguments.contains("--probe-displays") {
    DisplayProbe.run(virtual: arguments.contains("--virtual"))
} else if arguments.contains("--probe-number-input") {
    // 设置页数值框的边界行为：非法输入一律回退到上一个有效值，不写坏值。
    for range in [1...1440, 0...16] {
        let fallback = range.lowerBound == 0 ? 0 : 30
        for raw in ["abc", "-5", "99999", ""] {
            let accepted = NumericInput.parse(raw, in: range)
            let resolved = NumericInput.resolvedText(raw, in: range, fallback: fallback)
            print("number input range=\(range.lowerBound)...\(range.upperBound) "
                + "raw=\"\(raw)\" accepted=\(accepted.map(String.init) ?? "nil") resolved=\(resolved)")
        }
    }
    exit(0)
} else if arguments.contains("--login-item") {
    let action = argumentValue(for: "--login-item", in: arguments) ?? "status"
    switch action {
    case "status":
        print("login item: status=\(LaunchAtLogin.statusText) enabled=\(LaunchAtLogin.isEnabled)")
        exit(LaunchAtLogin.isEnabled ? 0 : 1)
    case "enable", "disable":
        let wantEnabled = action == "enable"
        do {
            try LaunchAtLogin.setEnabled(wantEnabled)
            let status = LaunchAtLogin.status
            print("login item: \(action) requested; status=\(LaunchAtLogin.statusText)")
            if wantEnabled {
                // .requiresApproval 表示已提交，等用户在“登录项”里点允许。
                exit(status == .enabled || status == .requiresApproval ? 0 : 4)
            } else {
                exit(status == .notRegistered ? 0 : 4)
            }
        } catch {
            print("login item: \(action) failed: \(error.localizedDescription)")
            exit(4)
        }
    default:
        print("usage: --login-item status|enable|disable")
        exit(2)
    }
} else if arguments.contains("--watch-panels") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let code = MainActor.assumeIsolated {
        WatchPanels.run(triggerBundleID: argumentValue(for: "--trigger-app", in: arguments),
                        saveAs: arguments.contains("--trigger-save-as"),
                        hideAfterAppear: arguments.contains("--trigger-hide"),
                        overlay: WatchOverlayDriver())
    }
    exit(code)
} else if arguments.contains("--close-panels") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let code = MainActor.assumeIsolated {
        WatchPanels.closePanels(bundleID: argumentValue(for: "--app", in: arguments) ?? "com.apple.TextEdit")
    }
    exit(code)
} else if arguments.contains("--watch-finder") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let duration = argumentValue(for: "--seconds", in: arguments).flatMap(Double.init) ?? 30
    exit(WatchFinder.run(duration: duration))
} else if arguments.contains("--probe-finder") {
    exit(FinderProbe.run())
} else if arguments.contains("--probe-finder-sidebar") {
    exit(FinderSidebarProbe.run())
} else if arguments.contains("--probe-sidebar-jump") {
    guard let path = argumentValue(for: "--probe-sidebar-jump", in: arguments), path.hasPrefix("/") else {
        print("usage: GoToFinder --probe-sidebar-jump /绝对/目录")
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await SidebarJumpProbe.run(path: path)
        exit(code)
    }
    application.run()
} else if arguments.contains("--probe-sidebar-jump-loop") {
    guard let path = argumentValue(for: "--probe-sidebar-jump-loop", in: arguments),
          path.hasPrefix("/") else {
        print("usage: GoToFinder --probe-sidebar-jump-loop /绝对/目录 --iterations N")
        exit(2)
    }
    let iterations = Int(argumentValue(for: "--iterations", in: arguments) ?? "") ?? 20
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await SidebarJumpProbe.runRepeat(path: path, iterations: iterations)
        exit(code)
    }
    application.run()
} else if arguments.contains("--probe-filename-write") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await SidebarJumpProbe.runFilenameWrite()
        exit(code)
    }
    application.run()
} else if arguments.contains("--probe-overlay-zorder") {
    let raw = argumentValue(for: "--probe-overlay-zorder", in: arguments) ?? "all"
    let modes: [OverlayPlacementMode]
    if raw == "all" {
        modes = [.bottom, .top, .side]
    } else if let mode = OverlayPlacementMode(rawValue: raw) {
        modes = [mode]
    } else {
        print("usage: GoToFinder --probe-overlay-zorder all|bottom|top|side")
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        var code: Int32 = 0
        for mode in modes {
            code = await OverlayZOrderProbe.run(mode: mode)
            if code != 0 { break }
        }
        exit(code)
    }
    application.run()
} else if arguments.contains("--zorder-cover-window") {
    let raw = argumentValue(for: "--zorder-cover-window", in: arguments) ?? ""
    let parts = raw.split(separator: ",").compactMap { Double($0) }
    guard parts.count >= 6 else {
        print("usage: GoToFinder --zorder-cover-window x,y,w,h,level,seconds[,aboveWindow][,activate]")
        exit(2)
    }
    let above = parts.count > 6 ? Int(parts[6]) : nil
    let activate = parts.count > 7 ? parts[7] != 0 : true
    MainActor.assumeIsolated {
        OverlayZOrderProbe.coverWindow(frame: CGRect(x: parts[0], y: parts[1],
                                                     width: parts[2], height: parts[3]),
                                      level: Int(parts[4]), seconds: parts[5],
                                      above: above, activate: activate)
    }
} else if arguments.contains("--probe-occlusion") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await OcclusionProbe.run()
        exit(code)
    }
    application.run()
} else if arguments.contains("--cover-window") {
    let raw = argumentValue(for: "--cover-window", in: arguments) ?? ""
    let parts = raw.split(separator: ",").compactMap { Double($0) }
    guard parts.count == 4 else {
        print("usage: GoToFinder --cover-window x,y,w,h")
        exit(2)
    }
    MainActor.assumeIsolated {
        OcclusionProbe.coverWindow(frame: CGRect(x: parts[0], y: parts[1],
                                                 width: parts[2], height: parts[3]),
                                   seconds: 6)
    }
} else if arguments.contains("--probe-panel-sidebar") {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await PanelSidebarProbe.run()
        exit(code)
    }
    application.run()
} else if arguments.contains("--migrate-history") {
    // 手工跑一次 path_key 历史合并（幂等），打印真实结果；正常启动时也会在打开库时自动跑。
    do {
        let store = try SQLiteStore(dedupeHistoricalRows: false)
        let result = try store.dedupeHistoricalFolders()
        let backup = result.backupPath
            .map { FileManager.default.fileExists(atPath: $0) ? $0 : "\($0) (missing)" } ?? "none"
        print("history dedupe: removedFolders=\(result.removedFolders) "
            + "movedVisits=\(result.movedVisits) folders=\(try store.folderCount()) backup=\(backup)")
        exit(0)
    } catch {
        print("history dedupe failed: \(error.localizedDescription)")
        exit(4)
    }
} else if arguments.contains("--dump-memory") {
    exit(MemoryDump.run())
} else if arguments.contains("--dump-favorites") {
    exit(FavoritesDump.run())
} else if arguments.contains("--verify-favorites") {
    guard let path = argumentValue(for: "--verify-favorites", in: arguments), path.hasPrefix("/") else {
        print(FavoritesVerifier.usage)
        exit(2)
    }
    exit(FavoritesVerifier.run(path: path,
                               appBundle: argumentValue(for: "--app", in: arguments),
                               unpin: arguments.contains("--unpin")))
} else if arguments.contains("--verify-policies") {
    let dirA = argumentValue(for: "--dir-a", in: arguments) ?? "/tmp"
    let dirB = argumentValue(for: "--dir-b", in: arguments)
        ?? FileManager.default.homeDirectoryForCurrentUser.path
    let freshness = Double(argumentValue(for: "--freshness", in: arguments) ?? "") ?? 30
    exit(PolicyVerifier.run(dirA: dirA, dirB: dirB, freshnessMinutes: freshness))
} else if arguments.contains("--verify-auto-jump") {
    guard let finderB = argumentValue(for: "--verify-auto-jump", in: arguments),
          finderB.hasPrefix("/") else {
        print(AutoJumpVerifier.usage)
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let finderA = argumentValue(for: "--finder-a", in: arguments)
    let appBundle = argumentValue(for: "--app", in: arguments) ?? "com.apple.TextEdit"
    let expectNoJump = arguments.contains("--expect-no-jump")
    let panelDir = argumentValue(for: "--panel-dir", in: arguments)
    Task { @MainActor in
        let code = await AutoJumpVerifier.run(finderB: finderB, finderA: finderA,
                                              appBundle: appBundle,
                                              expectNoJump: expectNoJump,
                                              panelDir: panelDir,
                                              savePanel: arguments.contains("--panel-kind-save"))
        exit(code)
    }
    application.run()
} else if arguments.contains("--diagnose") || arguments.contains("--dump-panel") {
    print("permissions: ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted)")
    guard Permissions.accessibilityTrusted else {
        print("""
        缺少辅助功能权限，诊断无法读取其它 App 的 AX 树。

        请依次完成：
        1. 打开 dist/GoToFinder.app（或点击菜单栏图标 → Settings → Permissions）。
        2. 系统设置 → 隐私与安全性 → 辅助功能，勾选 GoToFinder。
        3. 退出并重新启动 GoToFinder，打开目标 App 的 Open/Save 对话框并保持显示，
           然后再次执行本命令。
        """)
        exit(2)
    }
    let pid = argumentValue(for: "--pid", in: arguments).flatMap { pid_t($0) }
    let url = AXTreeDumper.dumpAnyPanel(explicitPID: pid)
    exit(url == nil ? 2 : 0)
} else if arguments.contains("--verify-all") {
    guard let path = argumentValue(for: "--verify-all", in: arguments), path.hasPrefix("/") else {
        print(VerifyAll.usage)
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await VerifyAll.run(path: path)
        exit(code)
    }
    application.run()
} else if arguments.contains("--verify-jump") {
    guard let path = argumentValue(for: "--verify-jump", in: arguments), path.hasPrefix("/") else {
        print(JumpVerifier.usage)
        exit(2)
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    Task { @MainActor in
        let code = await JumpVerifier.run(path: path)
        exit(code)
    }
    application.run()
} else {
    let application = NSApplication.shared
    let delegate = MainActor.assumeIsolated { AppDelegate() }
    application.delegate = delegate
    application.setActivationPolicy(.accessory)
    application.run()
}
