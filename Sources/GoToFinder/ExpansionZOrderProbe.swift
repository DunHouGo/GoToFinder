import AppKit
import GoToFinderKit

/// 复现“展开面板被文档窗压住”的 z 序问题：
/// 子进程造一个与真实面板同层（level 0）的窗口当“面板”，横栏贴在它上方，
/// 再进入输入态拉起展开面板。把展开窗压到面板之后模拟文档窗前置，
/// 观察 OverlayZOrderMonitor 是否会同时纠正横栏与展开窗。
@MainActor
enum ExpansionZOrderProbe {
    static func run(seconds: Double = 10, shotPrefix: String? = nil) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        echo("PROBE expansion-zorder ax=\(Permissions.accessibilityTrusted) "
            + "postEvent=\(Permissions.postEventTrusted)")

        guard let screen = NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.main else {
            echo("PROBE BLOCKED no screen")
            exit(2)
        }
        let visible = screen.visibleFrame
        let mainHeight = screen.frame.height
        let panelSize = CGSize(width: 760, height: 380)
        let panelCocoa = CGRect(x: visible.midX - panelSize.width / 2,
                                y: visible.midY - panelSize.height / 2 + 80,
                                width: panelSize.width, height: panelSize.height)
        let panelAX = CGRect(x: panelCocoa.minX, y: mainHeight - panelCocoa.maxY,
                             width: panelCocoa.width, height: panelCocoa.height)

        // 子进程用 NSWindow(contentRect:) 建窗，坐标是 Cocoa（左下原点）；
        // panelAX 是左上原点，必须翻回去，否则 CGWindow 快照的 frame 与 info.frame 差一个高度。
        let coverPID = spawnPanel(cocoaFrame: panelCocoa, level: 0, seconds: seconds)
        guard coverPID != 0 else {
            echo("PROBE BLOCKED cover spawn failed")
            exit(3)
        }
        pump(1)
        guard let panelNumber = windowNumber(ofPID: coverPID) else {
            echo("PROBE BLOCKED panel window missing pid=\(coverPID)")
            exit(4)
        }
        echo("PROBE panel pid=\(coverPID) number=\(panelNumber) axFrame=\(panelAX)")

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let previousMode = AppSettings().overlayPlacementMode
        let previousGap = AppSettings().overlayBarGap
        AppSettings().overlayPlacementMode = .bottom
        AppSettings().overlayBarGap = 8
        defer {
            AppSettings().overlayPlacementMode = previousMode
            AppSettings().overlayBarGap = previousGap
        }

        let controller = OverlayController()
        controller.placementModeOverride = .bottom
        controller.model.currentFolderPath = home + "/dev/GoToFinder"
        let info = PanelInfo(pid: coverPID, bundleID: "probe.panel", appName: "ProbePanel",
                             kind: .open, frame: panelAX, identifier: "probe", title: "Open")
        let items = [
            FolderSuggestion(id: 1, path: home + "/Documents", displayName: "Documents",
                             score: 0, visitCount: 12, lastVisited: Date(),
                             isFavorite: true, isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 2, path: "/Applications", displayName: "Applications",
                             score: 0, visitCount: 3, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false,
                             isFinderSidebar: true),
            FolderSuggestion(id: 3, path: home + "/Downloads", displayName: "Downloads",
                             score: 0, visitCount: 9, lastVisited: Date(),
                             isFavorite: false, isAppMemory: false, isMissing: false)
        ]
        controller.show(panelInfo: info, items: items, reason: "probe-expansion-zorder")
        controller.setItems(items)
        controller.model.clickMode = .singleJump
        controller.model.focusInput()
        controller.setOverlayLevel(0)
        controller.orderOverlayAbovePanel(relativeTo: panelNumber)
        pump(1)
        echo("PROBE expansion frame=\(controller.currentExpansionFrame.map(String.init(describing:)) ?? "-")")
        dump("before", controller: controller, panelNumber: panelNumber, panelPID: coverPID)

        // 模拟真实场景：另一个普通窗口（文档窗）盖在展开面板上，而横栏仍在面板正上方。
        // 文档窗排在面板之上、横栏之下，于是“展开窗掉到面板之后”时会整块被它压住。
        if let expansion = controller.expansionWindow {
            // 文档窗排在横栏之下、面板之上；展开窗再掉到面板之后，就会被它整块盖住。
            if let bar = controller.overlayWindow {
                showDocWindow(frame: expansion.frame, below: bar.windowNumber)
            }
            expansion.order(.below, relativeTo: panelNumber)
            pump(0.5)
        }
        pump(1)
        dump("forced-behind-panel", controller: controller, panelNumber: panelNumber, panelPID: coverPID)
        if let shotPrefix {
            capture("\(shotPrefix)-before.png", panelAX: panelAX, bar: controller.overlayWindow?.frame,
                    expansion: controller.expansionWindow?.frame, mainHeight: mainHeight)
        }

        let located = OverlayZOrderPolicy.locatePanel(panelFrame: info.frame, panelPID: coverPID,
                                                      windows: OverlayZOrderMonitor.windowSnapshots())
        let coverWindows = OverlayZOrderMonitor.windowSnapshots()
            .filter { $0.pid == coverPID }
            .map { "number=\($0.windowNumber) frame=\($0.frame) layer=\($0.layer)" }
        echo("PROBE locatePanel=\(located.map { "number=\($0.windowNumber) frame=\($0.frame)" } ?? "nil")"
            + " coverWindows=\(coverWindows)")
        // 横栏已在面板上方时，monitor 也必须把掉队的展开窗拉回横栏之上。
        let monitor = OverlayZOrderMonitor()
        monitor.overlay = controller
        monitor.start(panel: info)
        pump(1)
        dump("after-monitor-tick", controller: controller, panelNumber: panelNumber, panelPID: coverPID)
        if let shotPrefix {
            capture("\(shotPrefix)-after.png", panelAX: panelAX, bar: controller.overlayWindow?.frame,
                    expansion: controller.expansionWindow?.frame, mainHeight: mainHeight)
        }

        // 面板移动时应立即重算展开窗，不依赖下一轮 150ms。
        monitor.stop()
        if let expansion = controller.expansionWindow {
            expansion.order(.below, relativeTo: panelNumber)
        }
        let moved = PanelInfo(pid: info.pid, bundleID: info.bundleID, appName: info.appName,
                              kind: info.kind,
                              frame: panelAX.offsetBy(dx: 0, dy: -120),
                              identifier: info.identifier, title: info.title)
        controller.updatePosition(for: moved)
        pump(1)
        dump("panel-moved", controller: controller, panelNumber: panelNumber, panelPID: coverPID)

        controller.hide(reason: "probe done")
        monitor.stop()
        terminate(coverPID)
        echo("PROBE RESULT: DONE")
        exit(0)
    }

    // MARK: - 取证

    private struct Indices {
        let bar: Int?
        let expansion: Int?
        let panel: Int?
        let expansionVisible: Bool
    }

    private static func dump(_ label: String, controller: OverlayController,
                             panelNumber: Int, panelPID: pid_t) {
        let windows = OverlayZOrderMonitor.windowSnapshots()
        let bar = controller.overlayWindow
        let expansion = controller.expansionWindow
        let idx = Indices(
            bar: bar.flatMap { w in windows.firstIndex { $0.windowNumber == w.windowNumber } },
            expansion: expansion.flatMap { w in windows.firstIndex { $0.windowNumber == w.windowNumber } },
            panel: windows.firstIndex { $0.windowNumber == panelNumber },
            expansionVisible: expansion?.isVisible ?? false)
        let stacked = OverlayWindowStack.isStacked(expansion: idx.expansion, bar: idx.bar,
                                                   panel: idx.panel,
                                                   expansionVisible: idx.expansionVisible)
        let barFrame = bar?.frame ?? .zero
        let expFrame = expansion?.frame
        let intersects = expFrame.map { OverlayWindowStack.framesIntersect($0, barFrame) } ?? false
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        let doc = docWindow
        let docIndex = doc.flatMap { w in windows.firstIndex { $0.windowNumber == w.windowNumber } }
        echo("PROBE dump[\(label)] panelPID=\(panelPID) panelNumber=\(panelNumber)"
            + " frontPID=\(front)"
            + " docNumber=\(doc?.windowNumber ?? -1) docIndex=\(docIndex.map(String.init) ?? "-")"
            + " panelIndex=\(idx.panel.map(String.init) ?? "-")"
            + " barNumber=\(bar?.windowNumber ?? -1) barLevel=\(bar?.level.rawValue ?? -1)"
            + " barIndex=\(idx.bar.map(String.init) ?? "-") barVisible=\(bar?.isVisible ?? false)"
            + " barFrame=\(barFrame)"
            + " expNumber=\(expansion?.windowNumber ?? -1)"
            + " expLevel=\(expansion?.level.rawValue ?? -1)"
            + " expIndex=\(idx.expansion.map(String.init) ?? "-")"
            + " expVisible=\(idx.expansionVisible) expFrame=\(expFrame.map(String.init(describing:)) ?? "-")"
            + " stacked=\(stacked) intersects=\(intersects)"
            + " barAbovePanel=\(idx.bar.map { $0 < (idx.panel ?? Int.max) } ?? false)"
            + " expAbovePanel=\(idx.expansion.map { $0 < (idx.panel ?? Int.max) } ?? false)")
    }

    // MARK: - 截图

    /// 只截面板 + 横栏 + 展开窗的并集；screencapture 的 -R 原点与 AppKit 屏幕坐标有偏移，
    /// 向上多留 70pt 保证横栏落在图内（与 `OverlayBarProbe` 口径一致）。
    private static func capture(_ name: String, panelAX: CGRect, bar: CGRect?,
                                expansion: CGRect?, mainHeight: CGFloat) {
        var union = panelAX
        if let bar { union = union.union(bar) }
        if let expansion { union = union.union(expansion) }
        let region = union.insetBy(dx: -10, dy: -10)
        let png = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("artifacts").appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: png.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        tool.arguments = ["-x", "-R\(Int(region.minX)),\(Int(mainHeight - region.maxY - 70)),"
            + "\(Int(region.width)),\(Int(region.height + 70))", png.path]
        do {
            try tool.run()
            tool.waitUntilExit()
            echo("PROBE shot=\(png.path) exit=\(tool.terminationStatus)")
        } catch {
            echo("PROBE shot failed \(error.localizedDescription)")
        }
    }

    // MARK: - 文档窗

    /// 盖在展开面板上的普通窗口（模拟同层文档窗）。同进程创建，避免抢前台改变 front 判定。
    private static var docWindow: NSWindow?

    private static func showDocWindow(frame: CGRect, below barNumber: Int) {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: 0)
        window.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.85)
        window.isOpaque = false
        window.hasShadow = false
        docWindow = window
        window.order(.below, relativeTo: barNumber)
    }

    // MARK: - 子进程

    private static func spawnPanel(cocoaFrame: CGRect, level: Int, seconds: Double) -> pid_t {
        guard let executable = Bundle.main.executableURL else { return 0 }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--zorder-cover-window",
                             "\(cocoaFrame.minX),\(cocoaFrame.minY),\(cocoaFrame.width),\(cocoaFrame.height),"
                             + "\(level),\(seconds)"]
        do {
            try process.run()
            return process.processIdentifier
        } catch {
            echo("PROBE spawn error \(error)")
            return 0
        }
    }

    /// 普通层级、不激活自己的“文档窗”，排到 `above` 窗口正上方。
    private static func spawnCover(cocoaFrame: CGRect, above: Int, activate: Bool,
                                   seconds: Double) {
        guard let executable = Bundle.main.executableURL else { return }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--zorder-cover-window",
                             "\(cocoaFrame.minX),\(cocoaFrame.minY),\(cocoaFrame.width),\(cocoaFrame.height),"
                             + "0,\(seconds),\(above),\(activate ? 1 : 0)"]
        try? process.run()
    }

    private static func terminate(_ pid: pid_t) {
        kill(pid, SIGTERM)
    }

    private static func windowNumber(ofPID pid: pid_t) -> Int? {
        OverlayZOrderMonitor.windowSnapshots().first { $0.pid == pid }?.windowNumber
    }

    /// 探针不跑 `app.run()`，但窗口提交与动画仍需要主 RunLoop 转起来。
    private static func pump(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func echo(_ line: String) {
        print(line)
        fflush(stdout)
    }
}
