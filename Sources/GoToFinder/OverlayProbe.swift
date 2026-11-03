import AppKit
import GoToFinderKit

/// 无需辅助功能权限的多显示器定位探针：把每块屏幕的几何和浮层落点打印出来。
enum DisplayProbe {
    static func run(virtual: Bool = false) {
        let screens = NSScreen.screens
        guard let mainScreen = screens.first else {
            print("没有可用屏幕")
            return
        }
        let mainHeight = mainScreen.frame.height
        var geometries = screens.map { ScreenGeometry(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        if virtual {
            // 没有第二块屏时，造一块“左侧副屏”（负坐标）来验证跨屏几何；
            // 这只能证明算法，不代表真实双屏已经实测。
            let secondary = CGRect(x: -1280, y: 0, width: 1280, height: mainHeight)
            geometries.append(ScreenGeometry(frame: secondary, visibleFrame: secondary.insetBy(dx: 0, dy: 25)))
            print("virtual=1 note=真实双屏未覆盖，仅验证几何算法")
        }
        print("screens=\(screens.count) mainHeight=\(mainHeight)")
        for (index, screen) in screens.enumerated() {
            print("[\(index)] frame=\(screen.frame) visible=\(screen.visibleFrame) scale=\(screen.backingScaleFactor)")
            // 构造一个位于该屏幕可见区左上偏内的 600x400 面板（AX 全局左上原点）
            let axFrame = CGRect(x: screen.visibleFrame.minX + 20,
                                 y: mainHeight - screen.visibleFrame.maxY + 20,
                                 width: 600, height: 400)
            let origin = OverlayPlacement.origin(axPanelFrame: axFrame,
                                                 mainScreenHeight: mainHeight,
                                                 screens: geometries,
                                                 size: CGSize(width: 320, height: 348))
            let expected = CGRect(origin: origin, size: CGSize(width: 320, height: 348))
            print("    synthetic panel ax=\(axFrame)")
            print("    overlay frame=\(expected) visible=\(expected.minX >= screen.visibleFrame.minX && expected.maxX <= screen.visibleFrame.maxX && expected.minY >= screen.visibleFrame.minY && expected.maxY <= screen.visibleFrame.maxY)")
        }
        if virtual {
            let secondary = geometries.last!.frame
            let axFrame = CGRect(x: secondary.minX + 40, y: 80, width: 600, height: 400)
            let origin = OverlayPlacement.origin(axPanelFrame: axFrame,
                                                 mainScreenHeight: mainHeight,
                                                 screens: geometries,
                                                 size: CGSize(width: 320, height: 348))
            let expected = CGRect(origin: origin, size: CGSize(width: 320, height: 348))
            print("[virtual] panel ax=\(axFrame)")
            print("    overlay frame=\(expected) inside=\(secondary.insetBy(dx: 0, dy: 25).contains(expected))")
        }
    }
}

private final class ProbeContentView: NSView {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override var acceptsFirstResponder: Bool { true }
}

/// 非激活 NSPanel 收鼠标事件的探针（默认需要用户手工点一下）。
enum OverlayProbe {
    /// 自动版：真实 OverlayView + 真实单击手势；先激活 Finder，再合成一次点击，
    /// 验证「一行被单击 → 触发跳转」且「GoToFinder 不是前台 App」。
    @MainActor
    static func runAuto() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard Permissions.postEventTrusted else {
            print("BLOCKED: 缺少输入模拟权限（postEvent=false），无法合成点击。")
            return
        }

        let controller = OverlayController()
        controller.inputLog = { line in print("INPUT \(line)") }
        controller.prewarm()
        var jumpedPath: String?
        controller.model.onJump = { item in jumpedPath = item.path }

        let mainHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let axFrame = CGRect(x: 160, y: 120, width: 600, height: 400)
        let info = PanelInfo(pid: getpid(), bundleID: "com.gotofinder.app", appName: "Overlay probe",
                             kind: .open, frame: axFrame, identifier: "probe-open", title: "Open")
        let items = [
            FolderSuggestion(id: 1, path: "/Users", displayName: "Users", score: 1,
                             visitCount: 1, lastVisited: Date(), isFavorite: true,
                             isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 2, path: "/Applications", displayName: "Applications", score: 0.5,
                             visitCount: 1, lastVisited: Date(), isFavorite: false,
                             isAppMemory: true, isMissing: false),
        ]
        controller.show(panelInfo: info, items: items, reason: "probe-overlay")
        // 探针固定用单击跳转，不受用户当前设置影响。
        controller.model.clickMode = .singleJump
        guard let frame = controller.currentFrame else {
            print("FAIL: 浮层没有创建")
            return
        }

        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        let expectedFrontmost = finder?.bundleIdentifier ?? "com.apple.finder"
        finder?.activate(options: [.activateAllWindows])
        print("probe: panel frame=\(frame) mainHeight=\(mainHeight) expectedFrontmost=\(expectedFrontmost)")
        print("probe: before click appActive=\(NSApp.isActive) panelKey=\(controller.isKeyWindow) "
            + "frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil")")

        // 启动阶段（finishLaunching 前）调用 activate 可能被忽略，导致本进程留在前台；
        // 等 runloop 跑起来之后再激活一次目标 App，点击时才是真实的“别的 App 在前台”状态。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            finder?.activate(options: [.activateAllWindows])
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            // 第一行（收藏）居中；NS 坐标 → CG 左上原点的全局坐标。
            let nsY = frame.maxY - 78
            let point = CGPoint(x: frame.minX + 80, y: mainHeight - nsY)
            print("probe: clicking first row at \(point) "
                + "visible=\(controller.isVisible) frame=\(controller.currentFrame.map { "\($0)" } ?? "-") "
                + "rowRects=\(controller.model.rowRects) "
                + "appActive=\(NSApp.isActive) "
                + "frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil")")
            postClick(at: point)
        }

        var clicked = false
        var focusKept = false
        var keyboardMoved = false
        var keyboardJumped = false
        var escHidOverlay = false

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            let frontmostAfterClick = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            clicked = jumpedPath != nil
            focusKept = !NSApp.isActive && frontmostAfterClick == expectedFrontmost
            print("click: rowHit=\(clicked) path=\(jumpedPath ?? "-") "
                + "appActive=\(NSApp.isActive) panelKey=\(controller.isKeyWindow) "
                + "frontmost=\(frontmostAfterClick ?? "nil")")

            // 键盘路径：点击后浮层是 key window，↓ 应选中第二行，Return 应跳转。
            postKey(125)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.35) {
            keyboardMoved = controller.model.selectedID == 2
            print("keyboard: selectedID=\(controller.model.selectedID.map(String.init) ?? "nil") downWorked=\(keyboardMoved)")
            postKey(36) // Return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.85) {
            keyboardJumped = jumpedPath == "/Applications"
            print("keyboard: returnPath=\(jumpedPath ?? "-") worked=\(keyboardJumped)")
            postKey(53) // Esc，只关浮层
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.3) {
            escHidOverlay = !controller.isVisible
            let frontmostAfter = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            print("---- probe result ----")
            print("singleClick=\(clicked) focusKept=\(focusKept) arrowSelect=\(keyboardMoved) "
                + "returnJump=\(keyboardJumped) escHidesOverlay=\(escHidOverlay)")
            print("goToFinder.isActive=\(NSApp.isActive) expectedFrontmost=\(expectedFrontmost) "
                + "frontmostAfter=\(frontmostAfter ?? "nil")")
            if clicked && focusKept && keyboardMoved && keyboardJumped && escHidOverlay {
                print("PASS: 单击跳转不抢焦点；方向键 + Return 可用；Esc 只关浮层")
            } else {
                print("FAIL: 至少一项未通过")
            }
            NSApp.terminate(nil)
        }

        app.run()
    }

    /// 证明：浮层可见时，未带标记的合成 Return 会被自己的 tap 吞掉；
    /// 带 `CGEventPoster.syntheticMarker` 的 Return 必须放行（否则 Go to Folder 表单收不到回车）。
    @MainActor
    static func runKeyTapProbe() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard Permissions.postEventTrusted else {
            print("BLOCKED: 缺少输入模拟权限（postEvent=false）")
            return
        }

        let controller = OverlayController()
        controller.prewarm()
        var jumpCount = 0
        controller.model.onJump = { _ in jumpCount += 1 }
        let info = PanelInfo(pid: getpid(), bundleID: "com.gotofinder.app", appName: "Key tap probe",
                             kind: .open, frame: CGRect(x: 160, y: 120, width: 600, height: 400),
                             identifier: "probe-open", title: "Open")
        let items = [
            FolderSuggestion(id: 1, path: "/Users", displayName: "Users", score: 1,
                             visitCount: 1, lastVisited: Date(), isFavorite: true,
                             isAppMemory: false, isMissing: false),
            FolderSuggestion(id: 2, path: "/Applications", displayName: "Applications", score: 0.5,
                             visitCount: 1, lastVisited: Date(), isFavorite: false,
                             isAppMemory: true, isMissing: false),
        ]
        controller.show(panelInfo: info, items: items, reason: "probe-key-tap")
        guard controller.isVisible else {
            print("FAIL: 浮层没有显示")
            return
        }

        var withoutMarkerSwallowed = false
        var withMarkerPassed = false

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            postKey(125)   // ↓ 选中第一行
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            print("selectedID=\(controller.model.selectedID.map(String.init) ?? "nil")")
            jumpCount = 0
            postKey(36, marker: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            withoutMarkerSwallowed = jumpCount > 0
            print("without marker: jumpTriggered=\(withoutMarkerSwallowed) "
                + "(true = 浮层 tap 把 Return 吞掉了)")
            jumpCount = 0
            postKey(36, marker: CGEventPoster.syntheticMarker)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) {
            withMarkerPassed = jumpCount == 0
            print("with marker: jumpTriggered=\(jumpCount > 0) (false = 已放行给目标 App)")
            print("---- probe result ----")
            print("tapSwallowsUnmarkedReturn=\(withoutMarkerSwallowed) "
                + "passesMarkedReturn=\(withMarkerPassed)")
            if withoutMarkerSwallowed && withMarkerPassed {
                print("PASS: 合成 Return 不再被浮层吞掉")
            } else {
                print("FAIL")
            }
            NSApp.terminate(nil)
        }
        app.run()
    }

    private static func postKey(_ keyCode: CGKeyCode, marker: Int64? = nil) {
        let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        if let marker {
            down?.setIntegerValueField(.eventSourceUserData, value: marker)
            up?.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        down?.post(tap: .cghidEventTap)
        usleep(20_000)
        up?.post(tap: .cghidEventTap)
    }

    private static func postKey(_ keyCode: CGKeyCode) {
        postKey(keyCode, marker: nil)
    }

    private static func postClick(at point: CGPoint) {
        let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                           mouseCursorPosition: point, mouseButton: .left)
        move?.post(tap: .cghidEventTap)
        usleep(20_000)
        let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                           mouseCursorPosition: point, mouseButton: .left)
        down?.post(tap: .cghidEventTap)
        usleep(30_000)
        let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                         mouseCursorPosition: point, mouseButton: .left)
        up?.post(tap: .cghidEventTap)
    }

    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let size = CGSize(width: 380, height: 180)
        let panel = NonActivatingPanel(contentRect: NSRect(origin: .zero, size: size),
                                       styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = true
        panel.backgroundColor = .systemBlue
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.becomesKeyOnlyIfNeeded = true

        let content = ProbeContentView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.systemBlue.cgColor
        let label = NSTextField(labelWithString: "GoToFinder overlay probe\n\nClick this blue box\nwhile another app is in front.")
        label.alignment = .center
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.backgroundColor = .clear
        label.isBezeled = false
        label.isEditable = false
        label.frame = NSRect(x: 20, y: 40, width: size.width - 40, height: 100)
        content.addSubview(label)
        panel.contentView = content
        panel.center()
        panel.orderFrontRegardless()

        var clicks = 0
        var activeAfterClick: Bool?

        content.onClick = {
            clicks += 1
            activeAfterClick = NSApp.isActive
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil"
            print("click #\(clicks): goToFinder.isActive=\(NSApp.isActive) frontmost=\(front)")
        }

        print("""
        非激活浮层探针已启动（12 秒）。
        请在 12 秒内完成两步：
        1. 点击一下另一个 App 的窗口（让 GoToFinder 不是前台）。
        2. 单击这个蓝色浮层。
        结果会打印在终端；随后程序自动退出。
        """)

        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            print("---- probe result ----")
            print("clicks=\(clicks) panel.canBecomeKey=\(panel.canBecomeKey) panel.canBecomeMain=\(panel.canBecomeMain)")
            if clicks == 0 {
                print("FAIL: 浮层没有收到点击")
            } else if activeAfterClick == false {
                print("PASS: 非激活 NSPanel 收到点击，且没有抢走前台焦点")
            } else {
                print("WARN: 收到点击，但点击时 GoToFinder 处于激活态")
            }
            NSApp.terminate(nil)
        }

        app.run()
    }
}
