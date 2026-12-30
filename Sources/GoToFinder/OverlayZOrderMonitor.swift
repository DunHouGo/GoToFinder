import AppKit
import GoToFinderKit

/// 面板浮层的层级跟随器（150ms 一轮）。
///
/// 不按“遮挡”隐藏浮层：别的 App 在前台时浮层与面板同层，别的窗口盖住面板时浮层一起被盖住；
/// 面板所在 App 在前台时浮层比面板高一层，点击面板不会盖住它。
/// 只有面板消失 / 最小化 / 离开屏幕才 hide。
@MainActor
final class OverlayZOrderMonitor {
    /// 浮层窗口的执行端（由 AppCoordinator 持有）。
    weak var overlay: OverlayController?
    /// 判定为 hide 且去抖到期时回调一次；之后自动停止，直到下一次面板出现。
    var onHide: ((OverlayVisibilityDecision.HideReason) -> Void)?

    private var timer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var panelPID: pid_t = 0
    private var panelFrame: CGRect = .zero
    private var pending: OverlayVisibilityDecision.HideReason?
    private var pendingSince: CFAbsoluteTime = 0
    private var fired = false
    private var lastLevelLog = ""

    func start(panel: PanelInfo) {
        panelPID = panel.pid
        panelFrame = panel.frame
        pending = nil
        fired = false
        lastLevelLog = ""
        // 面板刚出现就对齐一次，避免浮层先用 .floating 闪一下。
        tick()
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // 切到别的 App 时立即降层，不等下一轮轮询。
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func update(panel: PanelInfo) {
        panelPID = panel.pid
        panelFrame = panel.frame
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
        pending = nil
        fired = false
    }

    private func tick() {
        guard !fired, panelPID != 0, let window = overlay?.overlayWindow else { return }
        // 设置页打开时浮层被刻意降到 normal；此时不要把它拉回面板层级。
        guard !(overlay?.zOrderSuppressed ?? false) else { return }

        let onScreen = Self.windowSnapshots()
        let onScreenPanel = OverlayZOrderPolicy.locatePanel(panelFrame: panelFrame,
                                                           panelPID: panelPID, windows: onScreen)
        // 常规定位一次 dump 就够；只有面板不在 onscreen 列表（最小化/换 Space）时才查全量，
        // 用来区分“面板还在”与“面板已销毁”。
        let alivePanel = onScreenPanel ?? OverlayZOrderPolicy.locatePanel(
            panelFrame: panelFrame, panelPID: panelPID,
            windows: Self.windowSnapshots(option: [.optionAll, .excludeDesktopElements]))
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // 自己是前台（例如设置页）时按“面板 App 在前”处理，避免浮层掉到面板后面。
        let frontOwner = frontPID == getpid() ? panelPID : frontPID
        let minimized = alivePanel != nil && onScreenPanel == nil
            && Self.isPanelMinimized(pid: panelPID, frame: panelFrame)
        let decision = OverlayZOrderPolicy.decide(OverlayZOrderInput(
            panelWindowNumber: onScreenPanel?.windowNumber ?? alivePanel?.windowNumber,
            panelLevel: (onScreenPanel ?? alivePanel)?.layer ?? NSWindow.Level.floating.rawValue,
            panelPID: panelPID,
            overlayWindowNumber: window.windowNumber,
            overlayLevel: window.level.rawValue,
            panelAlive: alivePanel != nil,
            panelMinimized: minimized,
            panelOnScreen: onScreenPanel != nil,
            frontWindowOwner: frontOwner))

        switch decision.order {
        case .hide(let reason):
            handleHide(reason)
        case .abovePanel, .sameLevelRestack:
            pending = nil
            alignLevel(decision.level, window: window)
            if decision.restackAfterLowering {
                overlay?.orderOverlayAbovePanel(relativeTo: onScreenPanel?.windowNumber)
            }
            let barIndex = onScreen.firstIndex(where: { $0.windowNumber == window.windowNumber })
            let expansion = overlay?.expansionWindow
            let expansionVisible = expansion?.isVisible ?? false
            let expansionIndex = expansion.flatMap { window in
                onScreen.firstIndex(where: { $0.windowNumber == window.windowNumber })
            }
            // 组内顺序：展开窗必须在横栏之上。别的 App 在前台时也成立（只是整组仍在该 App 之下），
            // 否则展开窗被面板/文档窗压住、横栏却还在最上面，就会出现交叉覆盖。
            if expansionVisible, let barIndex, (expansionIndex ?? Int.max) >= barIndex {
                overlay?.orderExpansionAboveBar()
                Diagnostics.shared.log("zorder expansion restacked above bar "
                    + "bar=\(barIndex) exp=\(expansionIndex.map(String.init) ?? "-")")
            }
            guard case .abovePanel = decision.order else { return }
            // 横栏与展开面板都已在面板上方才收手；只看横栏会漏掉展开窗掉队的情况。
            let panelIndex = onScreenPanel.flatMap { panel in
                onScreen.firstIndex(where: { $0.windowNumber == panel.windowNumber })
            }
            // 横栏已就位时只修组内顺序（上面已处理），不再把横栏重插到面板正上方：
            // 那样会让夹在横栏和面板之间的文档窗跑到横栏前面，反而压住展开面板。
            if let barIndex, let panelIndex, barIndex < panelIndex {
                return
            }
            if OverlayWindowStack.isStacked(expansion: expansionIndex, bar: barIndex,
                                            panel: panelIndex,
                                            expansionVisible: expansionVisible) {
                return
            }
            overlay?.orderOverlayAbovePanel(relativeTo: onScreenPanel?.windowNumber)
            Diagnostics.shared.log("zorder restack overlay above panel pid=\(panelPID) "
                + "panelNumber=\(onScreenPanel?.windowNumber ?? -1) "
                + "panelLevel=\(decision.level) overlayNumber=\(window.windowNumber)")
        }
    }

    private func alignLevel(_ level: Int, window: NSWindow) {
        if window.level.rawValue != level {
            overlay?.setOverlayLevel(level)
            Diagnostics.shared.log("zorder level->\(level) overlay=\(window.windowNumber) pid=\(panelPID)")
        }
        let text = "zorder aligned level=\(level) panelPID=\(panelPID)"
        if text != lastLevelLog {
            lastLevelLog = text
            Diagnostics.shared.log(text)
        }
    }

    private func handleHide(_ reason: OverlayVisibilityDecision.HideReason) {
        if pending != reason {
            pending = reason
            pendingSince = CFAbsoluteTimeGetCurrent()
            return
        }
        guard CFAbsoluteTimeGetCurrent() - pendingSince >= OverlayVisibilityPolicy.debounce else {
            return
        }
        fired = true
        Diagnostics.shared.log("overlay hidden because \(reason.text)")
        onHide?(reason)
    }

    /// 面板不在 onscreen 列表时才查 AX，确认是“最小化”还是“换 Space/全屏”。
    private static func isPanelMinimized(pid: pid_t, frame: CGRect) -> Bool {
        for window in AXSupport.windows(of: pid) {
            guard let windowFrame = AXSupport.frame(of: window),
                  OverlayVisibilityPolicy.panelsMatch(windowFrame, frame) else { continue }
            if let value = AXSupport.copyValue(window, kAXMinimizedAttribute as String) as? Bool {
                return value
            }
        }
        return false
    }

    /// 前 → 后（`CGWindowListCopyWindowInfo` 的顺序）。
    static func windowSnapshots(
        option: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    ) -> [WindowSnapshot] {
        guard let raw = CGWindowListCopyWindowInfo(option, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return raw.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            // 0 号窗口是 Dock/桌面层；只要尺寸可读就参与判定。
            let frame = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                               width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            guard frame.width > 1, frame.height > 1 else { return nil }
            return WindowSnapshot(pid: pid,
                                  ownerName: info[kCGWindowOwnerName as String] as? String ?? "pid-\(pid)",
                                  layer: info[kCGWindowLayer as String] as? Int ?? 0,
                                  frame: frame,
                                  alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                                  windowNumber: info[kCGWindowNumber as String] as? Int ?? 0)
        }
    }
}

extension OverlayVisibilityDecision.HideReason {
    var text: String {
        switch self {
        case .panelGone: return "panel gone"
        case .panelMinimized: return "panel minimized"
        case .panelOffScreen: return "panel off screen"
        }
    }
}
