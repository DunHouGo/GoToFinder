import AppKit
import GoToFinderKit

/// `--probe-overlay-input`：把鼠标 / 键盘 / 跳转结果打成一条时间线。
///
/// 目的：区分三种断点——
/// 1. 事件没到浮层（`overlayWindow=false` / 没有 `mouse:` 行）；
/// 2. 到了浮层但没命中行（有 `mouse:` 行、没有 `click: hit row`）；
/// 3. 命中并请求跳转，但面板目录没变（有 `JUMP request`，`JUMP result` 失败）。
@MainActor
enum OverlayInputProbe {
    static func run(auto: Bool, seconds: TimeInterval, triggerBundleID: String?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        print("PROBE ax=\(Permissions.accessibilityTrusted) postEvent=\(Permissions.postEventTrusted) "
            + "auto=\(auto) seconds=\(Int(seconds)) trigger=\(triggerBundleID ?? "none")")

        let controller = OverlayController()
        controller.prewarm()
        controller.model.clickMode = .singleJump

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [home + "/Desktop", "/Applications", home + "/Documents",
                          home + "/Downloads", home].filter { PathKey.isExistingDirectory($0) }
        let paths = Array(candidates.prefix(4))
        let items = makeItems(paths)
        let mainHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0

        var livePanel: PanelInfo?
        var jumpRequests = 0
        var jumpCheckpoints: [String: Int] = [:]
        var coalesced = 0
        var autoScheduled = false
        /// OV-9 焦点链每一步的 `focus=`，最后汇总成 PASS/FAIL。
        var focusObservations: [String] = []
        let startedAt = CFAbsoluteTimeGetCurrent()

        func log(_ text: String) {
            let elapsed = Int(((CFAbsoluteTimeGetCurrent() - startedAt) * 1000).rounded())
            print("PROBE +\(elapsed)ms \(text)")
        }

        controller.model.onOpenSettings = {
            print("ACTION gear: settings requested")
        }
        controller.inputLog = { line in
            print("INPUT \(line)")
        }
        controller.model.onInputEvent = { event in
            if event.contains("coalesced") { coalesced += 1 }
            print("ACTION \(event)")
        }
        controller.model.onJump = { item in
            jumpRequests += 1
            let keyAge = OverlayInputClock.shared.keyToNowMs().map { "+\($0)ms" } ?? "-"
            print("JUMP request path=\(item.path) key→request=\(keyAge)")
            guard let panel = livePanel else {
                print("JUMP result SKIPPED target=\(item.path) reason=no real file panel (input path only)")
                return
            }
            Task { @MainActor in
                print("JUMP compare target=\(item.path) (panelDirBefore 见 jumper trace)")
                let jumper = DialogJumper(trace: { line in
                    print("JUMP trace: \(line)")
                })
                let result = await jumper.jump(to: item.path, panel: panel)
                let after = PanelPathReader.currentDirectory(for: panel)?.path
                switch result {
                case .success:
                    print("JUMP result SUCCESS target=\(item.path) panelDirAfter=\(after ?? "<unreadable>")")
                case .failure(let error):
                    print("JUMP result FAIL error=\(error) target=\(item.path) "
                        + "panelDirAfter=\(after ?? "<unreadable>")")
                }
            }
        }

        let fallbackPanel = PanelInfo(pid: getpid(), bundleID: "com.gotofinder.probe",
                                      appName: "Input probe", kind: .open,
                                      frame: CGRect(x: 240, y: 120, width: 620, height: 420),
                                      identifier: "probe-open", title: "Open")
        controller.show(panelInfo: fallbackPanel, items: items, reason: "probe-input-fallback")
        controller.model.clickMode = .singleJump
        log("overlay shown \(controller.visibilitySummary())")
        print("""
        PROBE 操作提示（\(Int(seconds)) 秒）：
          · 单击任意一行 = 一次跳转
          · 双击同一行   = 仍然只跳一次（第二下被合并）
          · 按一次 Return = 立即跳转（无需先按方向键）
        每一行都会打印 mouse/key/click/jump 时间线；没有真实文件面板时跳转会打印 SKIPPED。
        """)

        /// 跳转成功后面板可能立刻关闭、浮层随之隐藏；后续合成步骤必须先把浮层重新摆出来，
        /// 否则点击落在没有窗口的位置，检查点会假失败。
        func ensureOverlayVisible() {
            guard !controller.isVisible else { return }
            _ = controller.show(panelInfo: livePanel ?? fallbackPanel, items: items, reason: "probe-input-reshow")
            log("auto: overlay re-shown (previous jump closed the panel)")
        }

        func scheduleAuto() {
            guard !autoScheduled else { return }
            autoScheduled = true
            print("PROBE auto: 开始合成输入（单击 / 双击 / Return）")

            // 1) 单击跳转模式下双击第一行：只允许一次跳转。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                ensureOverlayVisible()
                controller.model.clickMode = .singleJump
                log("auto: double-click row1")
                postClicks(at: rowPoint(controller: controller, row: 0, mainHeight: mainHeight), count: 2)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) {
                jumpCheckpoints["doubleClickSingleJump"] = jumpRequests
                log("auto: after double-click jumps=\(jumpRequests) (expect 1)")
            }

            // 2) 双击模式下：单击只选中，双击才跳。
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.9) {
                ensureOverlayVisible()
                controller.model.clickMode = .doubleJump
                controller.model.selectedID = items.first(where: { $0.id == 2 })?.id
                log("auto: doubleJump mode, single-click row1")
                postClicks(at: rowPoint(controller: controller, row: 0, mainHeight: mainHeight), count: 1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                let selected = controller.model.selectedID.map(String.init) ?? "nil"
                jumpCheckpoints["singleClickDoubleJump"] = jumpRequests
                log("auto: after single-click selectedID=\(selected) jumps=\(jumpRequests) (expect select 1, jumps 1)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.3) {
                ensureOverlayVisible()
                controller.model.clickMode = .doubleJump
                log("auto: double-click row1 in doubleJump mode")
                postClicks(at: rowPoint(controller: controller, row: 0, mainHeight: mainHeight), count: 2)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.3) {
                jumpCheckpoints["doubleClickDoubleJump"] = jumpRequests
                log("auto: after double-click jumps=\(jumpRequests) (expect 2)")
            }

            // 3) 重新 show 一次，清掉 selectionUserDriven，再按一次 Return：必须立即跳。
            DispatchQueue.main.asyncAfter(deadline: .now() + 8.6) {
                controller.model.clickMode = .singleJump
                let panel = livePanel ?? fallbackPanel
                _ = controller.show(panelInfo: panel, items: items, reason: "probe-input-return")
                controller.model.clickMode = .singleJump
                log("auto: fresh overlay selectionUserDriven=false")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 9.2) {
                ensureOverlayVisible()
                log("auto: post Return (fresh selection)")
                postKey(36)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10.6) {
                // 4) 齿轮：side 模式下应命中齿轮而不是行，且不触发跳转。
                ensureOverlayVisible()
                let gear = controller.model.gearRect
                let jumpsBefore = jumpRequests
                log("auto: click gear rect=\(gear)")
                if gear.width > 0, let frame = controller.currentFrame {
                    postClicks(at: CGPoint(x: frame.minX + gear.midX,
                                           y: mainHeight - frame.maxY + gear.midY), count: 1)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    log("auto: after gear click jumps=\(jumpRequests) "
                        + "(expect \(jumpsBefore), 齿轮不跳转)")
                }
            }
            // 5) OV-9 键盘焦点链：切到横栏模式，用合成 Tab/Shift+Tab 走一圈。
            //    横栏模式才有 chip / 齿轮 / 省略号 / 展开行；输入态让展开面板可见，行才会入链。
            DispatchQueue.main.asyncAfter(deadline: .now() + 13.0) {
                controller.placementModeOverride = .bottom
                controller.model.currentFolderPath = home
                let panel = livePanel ?? fallbackPanel
                _ = controller.show(panelInfo: panel, items: items, reason: "probe-focus")
                controller.model.clickMode = .singleJump
                controller.model.focusInput()
                let chain = controller.model.focusChain
                log("focus: chain=" + chain.map(\.debugName).joined(separator: ">"))

                let forwardCount = chain.count
                for step in 0..<(forwardCount * 2) {
                    let shift = step >= forwardCount
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(step) * 0.5) {
                        if step == 0 { controller.model.focusedElement = nil }
                        postKey(48, flags: shift ? [.maskShift] : [])
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            let focus = controller.model.focusedElement?.debugName ?? "nil"
                            if !shift { focusObservations.append(focus) }
                            log("focus: step=\(step) key=\(shift ? "shiftTab" : "tab") focus=\(focus)")
                        }
                    }
                }

                let tail = 0.6 + Double(forwardCount * 2) * 0.5 + 0.4
                // 激活分派：齿轮上空格 → 设置；chip 上 Return → 只跳该 chip；展开行上 Return → 打开该行。
                DispatchQueue.main.asyncAfter(deadline: .now() + tail) {
                    controller.model.focusedElement = .gear
                    log("focus activate: gear + space")
                    postKey(49)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + tail + 0.9) {
                    if let chip = controller.model.barChips.first {
                        controller.model.focusedElement = .chip(chip.id)
                        jumpCheckpoints["focusChipJumpsBefore"] = jumpRequests
                        log("focus activate: chip(\(chip.id)) + return")
                        postKey(36)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + tail + 1.7) {
                    if !controller.model.expansionRows.isEmpty {
                        controller.model.focusedElement = .expansionRow(0)
                        log("focus activate: expansionRow(0) + return")
                        postKey(36)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + tail + 2.9) {
                    let sawSearch = focusObservations.contains("searchField")
                    let sawChip = focusObservations.contains { $0.hasPrefix("chip(") }
                    let sawGear = focusObservations.contains("gear")
                    let sawOverflow = focusObservations.contains("overflow")
                    let sawRow = focusObservations.contains { $0.hasPrefix("expansionRow(") }
                    print("---- probe focus chain result ----")
                    print("focus chain steps=\(focusObservations) "
                        + "search=\(sawSearch) chip=\(sawChip) gear=\(sawGear) "
                        + "overflow=\(sawOverflow) row=\(sawRow)")
                    print((sawSearch && sawChip && sawGear && sawOverflow)
                        ? "PASS: focus chain reaches every surface"
                        : "FAIL: focus chain missed a surface (见上方 focus: step= 行)")
                    finish(controller: controller, livePanel: livePanel, jumpRequests: jumpRequests,
                           checkpoints: jumpCheckpoints, coalesced: coalesced)
                }
            }
        }

        let monitor = PanelMonitor()
        monitor.onAppear = { panel in
            MainActor.assumeIsolated {
                guard livePanel == nil else { return }
                livePanel = panel
                _ = controller.show(panelInfo: panel, items: items, reason: "probe-input")
                controller.model.clickMode = .singleJump
                log("real panel appeared pid=\(panel.pid) app=\(panel.appName) frame=\(panel.frame)")
                if auto { scheduleAuto() }
            }
        }
        monitor.onUpdate = { panel in
            MainActor.assumeIsolated {
                livePanel = panel
                controller.updatePosition(for: panel)
            }
        }
        monitor.onClose = { _ in
            MainActor.assumeIsolated {
                livePanel = nil
                controller.hide(reason: "probe panel closed")
            }
        }
        monitor.start()

        if let bundle = triggerBundleID {
            log("trigger: activate \(bundle) and post Cmd+O")
            activateOrLaunch(bundleID: bundle)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
                    .activate(options: [.activateAllWindows])
                postKey(31, flags: [.maskCommand])
            }
        } else {
            print("PROBE 提示：现在打开任意 App 的 Open/Save 面板，浮层会自动挪到面板旁。")
        }

        if auto {
            // 触发失败也不能空着：4s 后仍在 fallback 浮层上跑输入合成。
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                if !autoScheduled { scheduleAuto() }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            finish(controller: controller, livePanel: livePanel, jumpRequests: jumpRequests,
                   checkpoints: jumpCheckpoints, coalesced: coalesced)
        }

        app.run()
    }

    private static func finish(controller: OverlayController, livePanel: PanelInfo?, jumpRequests: Int,
                               checkpoints: [String: Int], coalesced: Int) -> Never {
        print("---- probe-overlay-input result ----")
        print("jumps=\(jumpRequests) coalesced=\(coalesced) checkpoints=\(checkpoints) "
            + "realPanel=\(livePanel != nil) appActive=\(NSApp.isActive) "
            + "frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil")")
        print("overlay visible=\(controller.isVisible) frame=\(controller.currentFrame.map { "\($0)" } ?? "-") "
            + "selectedID=\(controller.model.selectedID.map(String.init) ?? "nil")")
        if livePanel == nil {
            print("RESULT: INPUT-ONLY（没有真实文件面板，跳转结果全部 SKIPPED）")
        } else if jumpRequests >= 3,
                  checkpoints["doubleClickSingleJump"] == 1,
                  checkpoints["singleClickDoubleJump"] == 1,
                  checkpoints["doubleClickDoubleJump"] == 2 {
            print("PASS: 单击/双击语义与 Return 跳转均通过")
        } else {
            print("FAIL: 见上方 ACTION / JUMP 时间线")
        }
        exit(0)
    }

    private static func makeItems(_ paths: [String]) -> [FolderSuggestion] {
        var items: [FolderSuggestion] = []
        for (index, path) in paths.enumerated() {
            let name = (path as NSString).lastPathComponent
            items.append(FolderSuggestion(id: Int64(index + 1), path: path,
                                          displayName: name.isEmpty ? path : name,
                                          score: Double(100 - index * 10),
                                          visitCount: 1, lastVisited: Date(),
                                          isFavorite: false, isAppMemory: true, isMissing: false))
        }
        return items
    }

    /// 第 N 行的屏幕坐标（CG 左上原点）。优先用 SwiftUI 上报的真实行矩形，
    /// 没有上报值时退回旧的固定几何（首行中心距窗口顶部 78pt，行距 44pt）。
    private static func rowPoint(controller: OverlayController, row: Int, mainHeight: CGFloat) -> CGPoint {
        guard let frame = controller.currentFrame else { return .zero }
        let items = controller.model.orderedItems
        var offset: CGFloat = 78 + CGFloat(row) * 44
        if row < items.count,
           let rect = controller.model.rowRects.first(where: { $0.id == items[row].id })?.rect {
            offset = rect.midY
        }
        return CGPoint(x: frame.minX + 80, y: mainHeight - frame.maxY + offset)
    }

    private static func activateOrLaunch(bundleID: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate(options: [.activateAllWindows])
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
    }

    private static func postClicks(at point: CGPoint, count: Int) {
        guard point != .zero else { return }
        let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                           mouseCursorPosition: point, mouseButton: .left)
        move?.post(tap: .cghidEventTap)
        usleep(20_000)
        for click in 1...max(1, count) {
            for isDown in [true, false] {
                let type: CGEventType = isDown ? .leftMouseDown : .leftMouseUp
                let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                    mouseCursorPosition: point, mouseButton: .left)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
                event?.post(tap: .cghidEventTap)
                usleep(isDown ? 30_000 : 55_000)
            }
        }
    }

    private static func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true)
        let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        down?.flags = flags
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        usleep(20_000)
        up?.post(tap: .cghidEventTap)
    }
}
