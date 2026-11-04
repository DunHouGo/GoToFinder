import AppKit
import GoToFinderKit

/// 面板可见性轮询：面板失活不算消失，只有被别的窗口挡住（或面板本身不在屏幕上）才收起浮层。
/// 判定口径变化后要连续保持 300ms 才执行，避免切换 App 的瞬间闪一下。
@MainActor
final class OcclusionMonitor {
    /// 判定为 hide 且去抖到期时回调一次；之后自动停止，直到下一次面板出现。
    var onHide: ((OverlayVisibilityDecision.HideReason) -> Void)?

    private var timer: Timer?
    private var panelPID: pid_t = 0
    private var panelFrame: CGRect = .zero
    private var pending: OverlayVisibilityDecision.HideReason?
    private var pendingSince: CFAbsoluteTime = 0
    private var fired = false

    func start(panel: PanelInfo) {
        panelPID = panel.pid
        panelFrame = panel.frame
        pending = nil
        fired = false
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func update(panel: PanelInfo) {
        panelPID = panel.pid
        panelFrame = panel.frame
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pending = nil
        fired = false
    }

    private func tick() {
        guard !fired, panelPID != 0 else { return }
        let windows = Self.windowSnapshots()
        let onScreen = windows.contains {
            $0.pid == panelPID
                && abs($0.frame.minX - panelFrame.minX) <= 2
                && abs($0.frame.minY - panelFrame.minY) <= 2
        }
        let decision = OverlayVisibilityPolicy.decide(
            panelFrame: panelFrame, panelPID: panelPID,
            overlayPID: getpid(), windows: windows, panelOnScreen: onScreen)
        switch decision {
        case .keep:
            pending = nil
        case .hide(let reason):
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
    }

    /// 前 → 后（`CGWindowListCopyWindowInfo` 的顺序）。
    static func windowSnapshots() -> [WindowSnapshot] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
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
                                  alpha: info[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }
}

extension OverlayVisibilityDecision.HideReason {
    var text: String {
        switch self {
        case .panelGone: return "panel gone"
        case .occluded(let owner, let layer): return "occluded by \(owner) layer=\(layer)"
        }
    }
}
