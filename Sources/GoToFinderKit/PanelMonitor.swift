import Foundation
import ApplicationServices
import AppKit

/// 监听普通 App 的 AX 窗口/Sheet 通知，识别 Open/Save 面板。
///
/// 生命周期策略（事件为主，轮询只兜底）：
/// - 窗口元素：`destroyed` / `moved` / `resized` / `miniaturized`；
/// - 应用元素：`windowCreated` / `sheetCreated` / `applicationHidden` / `applicationDeactivated` / `applicationActivated`；
/// - 0.25s 轮询只做两件事：面板是否还存在、frame 是否变化。远程 XPC 面板或通知丢失时才会用到它。
public final class PanelMonitor {
    public var onAppear: ((PanelInfo) -> Void)?
    public var onUpdate: ((PanelInfo) -> Void)?
    public var onClose: ((pid_t) -> Void)?

    public static let pollInterval: TimeInterval = 0.25

    private struct Session {
        let element: AXUIElement
        var info: PanelInfo
        var lastSeen: Date
        var windowNotificationsRegistered: Bool
    }

    /// 注册在应用元素上的通知。
    private static let appNotifications: [String] = [
        kAXWindowCreatedNotification as String,
        kAXSheetCreatedNotification as String,
        kAXApplicationHiddenNotification as String,
        kAXApplicationDeactivatedNotification as String,
        kAXApplicationActivatedNotification as String,
    ]

    /// 注册在面板窗口元素上的通知。窗口级事件必须挂在窗口上，挂在应用元素上不会触发。
    private static let windowNotifications: [String] = [
        kAXUIElementDestroyedNotification as String,
        kAXWindowMovedNotification as String,
        kAXWindowResizedNotification as String,
        kAXWindowMiniaturizedNotification as String,
    ]

    private var observers: [pid_t: AXObserver] = [:]
    /// 需要轮询评估的进程。即使 AXObserver 创建失败，仍能靠轮询兜底。
    private var trackedPIDs: Set<pid_t> = []
    private var sessions: [pid_t: Session] = [:]
    private var timer: Timer?
    /// 目标 App 正在搭建面板时，一次 AX 读取会一直等到超时（0.25s），不能占着主线程。
    /// 每个进程一条队列：某个 App 卡住不拖慢别的 App 的面板识别。
    private var scanQueues: [pid_t: DispatchQueue] = [:]
    private var scanGate = PanelScanGate()
    private var scanCoalescer = PanelScanCoalescer()
    private var workspaceObservers: [NSObjectProtocol] = []

    public init() {}

    deinit { stop() }

    public func start() {
        // 注意：未授权时也必须启动轮询。否则自进程测试面板关闭/移动永远检测不到。
        installWorkspaceObservers()
        if timer == nil {
            let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
                self?.tick()
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            attach(pid: app.processIdentifier)
        }
        // 启动时可能已经有打开着的面板。
        scheduleEvaluation()
        Diagnostics.shared.log("panel monitor started ax=\(Permissions.accessibilityTrusted) poll=\(Self.pollInterval)s")
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        for obs in observers.values {
            let source = AXObserverGetRunLoopSource(obs)
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        observers.removeAll()
        trackedPIDs.removeAll()
        sessions.removeAll()
        scanQueues.removeAll()
        scanCoalescer = PanelScanCoalescer()
        scanGate.invalidateAll()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(center.removeObserver)
        workspaceObservers.removeAll()
    }

    /// 授权后重新开始监听。
    public func restart() {
        stop()
        start()
    }

    /// 手动监听某个进程（用于测试面板；正常流程由 start() 自动覆盖 regular App）。
    public func observe(pid: pid_t) {
        attach(pid: pid)
        // 面板可能已经先于 observer 出现，立即补一次评估。
        scheduleEvaluation()
    }

    private func installWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.attach(pid: app.processIdentifier)
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.detach(pid: app.processIdentifier)
        })
    }

    private func attach(pid: pid_t) {
        guard pid > 0, !trackedPIDs.contains(pid) else { return }
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular || pid == getpid() else { return }
        // 其它进程的 AX 读取与通知都需要辅助功能授权；本进程（测试面板）不受此限。
        guard pid == getpid() || Permissions.accessibilityTrusted else {
            Diagnostics.shared.log("skip attach pid=\(pid)：未授予辅助功能权限")
            return
        }
        trackedPIDs.insert(pid)

        var observer: AXObserver?
        let rc = AXObserverCreate(pid, panelMonitorCallback, &observer)
        guard rc == .success, let observer else {
            Diagnostics.shared.log("AXObserverCreate failed pid=\(pid) rc=\(rc.rawValue)；仅靠轮询兜底")
            return
        }
        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.appNotifications {
            let add = AXObserverAddNotification(observer, appElement, name as CFString, refcon)
            if add != .success {
                Diagnostics.shared.log("AXObserverAddNotification app pid=\(pid) name=\(name) rc=\(add.rawValue)")
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    private func detach(pid: pid_t) {
        closeSession(pid: pid)
        trackedPIDs.remove(pid)
        scanQueues.removeValue(forKey: pid)
        scanCoalescer.reset(pid)
        scanGate.invalidate(pid)
        if let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }

    /// 面板窗口级的通知必须挂在窗口元素上。
    private func registerWindowNotifications(for element: AXUIElement, pid: pid_t) -> Bool {
        guard let observer = observers[pid] else { return false }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var registered = false
        for name in Self.windowNotifications {
            let add = AXObserverAddNotification(observer, element, name as CFString, refcon)
            if add == .success {
                registered = true
            } else {
                Diagnostics.shared.log("AXObserverAddNotification window pid=\(pid) name=\(name) rc=\(add.rawValue)")
            }
        }
        return registered
    }

    private func unregisterWindowNotifications(for element: AXUIElement, pid: pid_t) {
        guard let observer = observers[pid] else { return }
        for name in Self.windowNotifications {
            AXObserverRemoveNotification(observer, element, name as CFString)
        }
    }

    /// 仅回收进程会话（不发 `onClose`），供 z 序监控在面板最小化/切 Space 隐藏后重置，
    /// 以便面板回到当前桌面或恢复时能再次触发 `onAppear`。
    public func dropSession(pid: pid_t) {
        scanGate.invalidate(pid)
        guard let session = sessions.removeValue(forKey: pid) else { return }
        if session.windowNotificationsRegistered {
            unregisterWindowNotifications(for: session.element, pid: pid)
        }
    }

    private func closeSession(pid: pid_t) {
        // 先作废在途扫描：面板可能在第一次扫描返回前就关了，那时还没有会话。
        scanGate.invalidate(pid)
        guard let session = sessions.removeValue(forKey: pid) else { return }
        if session.windowNotificationsRegistered {
            unregisterWindowNotifications(for: session.element, pid: pid)
        }
        Diagnostics.shared.log("panel closed pid=\(pid)")
        onClose?(pid)
    }

    /// 面板事件到达后立即评估，不再固定等 120ms；延迟评估只作为“按钮还没长出来”的兜底。
    /// `pid` 为空时评估所有被跟踪进程（启动 / 授权重启场景）。
    fileprivate func scheduleEvaluation(pid: pid_t? = nil) {
        let targets = pid.map { [$0] } ?? Array(trackedPIDs)
        let triggeredAt = CFAbsoluteTimeGetCurrent()
        for delay in [0.0, 0.12, 0.45, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                for target in targets where self.trackedPIDs.contains(target) {
                    // 已经识别到面板时，后续重试没有意义，避免重复全量 AX 读取。
                    if delay > 0, self.sessions[target] != nil { continue }
                    self.evaluate(pid: target, triggeredAt: triggeredAt, isRetry: delay > 0)
                }
            }
        }
    }

    private func evaluate(pid: pid_t, triggeredAt: CFAbsoluteTime, isRetry: Bool) {
        // 读本进程的 AX 会在调用线程直接执行 AppKit 代码，只能留在主线程。
        guard pid != getpid() else {
            if let found = Self.scan(pid: pid, triggeredAt: triggeredAt) { apply(found) }
            return
        }
        let request = PanelScanRequest(triggeredAt: triggeredAt, isRetry: isRetry)
        if let start = scanCoalescer.submit(request, for: pid) {
            runScan(pid: pid, request: start)
        }
    }

    private func runScan(pid: pid_t, request: PanelScanRequest) {
        let ticket = scanGate.ticket(for: pid)
        let queue = scanQueues[pid] ?? DispatchQueue(label: "com.gotofinder.panel-scan.\(pid)",
                                                     qos: .userInteractive)
        scanQueues[pid] = queue
        queue.async { [weak self] in
            let found = Self.scan(pid: pid, triggeredAt: request.triggeredAt)
            let alive = found.map {
                AXSupport.isAlive($0.window) && (AXSupport.frame(of: $0.window)?.width ?? 0) > 1
            } ?? false
            DispatchQueue.main.async {
                guard let self else { return }
                if let found, self.trackedPIDs.contains(pid),
                   self.scanGate.accepts(ticket, pid: pid, isRetry: request.isRetry,
                                         hasSession: self.sessions[pid] != nil, windowAlive: alive) {
                    self.apply(found)
                }
                var next = self.scanCoalescer.finished(pid)
                while let queued = next, queued.isRetry, self.sessions[pid] != nil {
                    next = self.scanCoalescer.finished(pid)
                }
                if let next, self.trackedPIDs.contains(pid) { self.runScan(pid: pid, request: next) }
            }
        }
    }

    /// 只做 AX 读取，不碰监视器状态。
    private static func scan(pid: pid_t, triggeredAt: CFAbsoluteTime)
        -> (window: AXUIElement, info: PanelInfo)? {
        var candidates = AXSupport.windows(of: pid)
        // NSSavePanel 在 macOS 上常以 AXSheet 挂在普通窗口里（id=save-panel），
        // 不会出现在 AXWindows 列表；必须显式把 Sheet / Dialog 子元素纳入候选。
        for window in candidates {
            for child in AXSupport.children(window) {
                let role = AXSupport.string(child, kAXRoleAttribute as String) ?? ""
                if role == "AXSheet" || role == "AXDialog" {
                    candidates.append(child)
                }
            }
        }
        for window in candidates {
            let identifier = AXSupport.string(window, kAXIdentifierAttribute as String)
            let title = AXSupport.string(window, kAXTitleAttribute as String) ?? ""
            let subrole = AXSupport.string(window, kAXSubroleAttribute as String)
            let role = AXSupport.string(window, kAXRoleAttribute as String) ?? ""
            guard role == "AXWindow" || role == "AXSheet" else { continue }

            // 快速排除：词表与 PanelClassifier 保持同源；AXSheet 一律放行以支持无标题兜底。
            guard PanelClassifier.maybePanel(identifier: identifier, title: title, role: role) else {
                continue
            }

            let buttons = AXSupport.buttonTitles(in: window)
            let attrs = PanelAttributes(identifier: identifier, title: title, subrole: subrole, buttonTitles: buttons)
            guard let kind = PanelClassifier.classify(attrs) else {
                Diagnostics.shared.log("panel? rejected pid=\(pid) role=\(role) subrole=\(subrole ?? "") id=\(identifier ?? "") title=\(title) buttons=\(buttons)")
                continue
            }
            guard let frame = AXSupport.frame(of: window), frame.width > 240, frame.height > 120 else { continue }

            let app = NSRunningApplication(processIdentifier: pid)
            let bundle = app?.bundleIdentifier ?? "pid.\(pid)"
            let name = app?.localizedName ?? bundle
            let info = PanelInfo(pid: pid, bundleID: bundle, appName: name, kind: kind,
                                 frame: frame, identifier: identifier, title: title,
                                 appearedAt: triggeredAt,
                                 infoReadyAt: CFAbsoluteTimeGetCurrent())

            return (window, info)
        }
        return nil
    }

    private func apply(_ found: (window: AXUIElement, info: PanelInfo)) {
        let (window, info) = found
        let pid = info.pid
        if var session = sessions[pid] {
            if CFEqual(session.element, window) {
                let oldFrame = session.info.frame
                session.info = info
                session.lastSeen = Date()
                if !session.windowNotificationsRegistered {
                    session.windowNotificationsRegistered = registerWindowNotifications(for: session.element, pid: pid)
                }
                sessions[pid] = session
                // 面板已经识别过：元素直接进读路径缓存，后续读目录不再遍历 AXWindows。
                PanelPathReader.prime(info, window: window)
                if oldFrame != info.frame {
                    onUpdate?(info)
                }
                return
            }
            // 同一进程换了面板：旧浮层必须先销毁。
            closeSession(pid: pid)
        }

        let registered = registerWindowNotifications(for: window, pid: pid)
        sessions[pid] = Session(element: window, info: info, lastSeen: Date(),
                                windowNotificationsRegistered: registered)
        // 窗口创建通知一到达就预热：把窗口元素直接交给读路径缓存。
        PanelPathReader.prime(info, window: window)
        onAppear?(info)
    }

    /// 兜底轮询：只检查面板是否还存在、frame 是否变化。主路径是 AX 通知。
    private func tick() {
        for pid in Array(sessions.keys) {
            guard let session = sessions[pid] else { continue }
            let frame: CGRect
            switch AXSupport.probePanel(session.element) {
            case .present(let current): frame = current
            case .busy: continue
            case .gone:
                closeSession(pid: pid)
                continue
            }
            var updated = session
            updated.lastSeen = Date()
            if frame != session.info.frame {
                updated.info = session.info.withFrame(frame)
                sessions[pid] = updated
                onUpdate?(updated.info)
            } else {
                sessions[pid] = updated
            }
        }
    }

    fileprivate func handle(notification name: String, element: AXUIElement) {
        guard let action = PanelNotificationRouter.action(for: name) else { return }
        var elementPID: pid_t = 0
        if AXUIElementGetPid(element, &elementPID) != .success || elementPID <= 0 {
            elementPID = sessions.first { CFEqual($0.value.element, element) }?.key ?? 0
        }
        let pid = elementPID

        switch action {
        case .hide:
            guard pid > 0, let session = sessions[pid] else {
                // 目标 App 整个隐藏了：在途扫描的结果不能再显示。
                if pid > 0, name == (kAXApplicationHiddenNotification as String) {
                    scanGate.invalidate(pid)
                }
                return
            }
            let sameElement = CFEqual(session.element, element)
            // 读超时只说明目标 App 忙：面板仍按在屏处理。
            let alive = AXSupport.probePanel(session.element) != .gone
            let onScreen = alive
            let close = PanelHidePolicy.shouldClose(notification: name, sameElement: sameElement,
                                                    panelAlive: alive, panelOnScreen: onScreen)
            Diagnostics.shared.log("panel hide event name=\(name) pid=\(pid) sameElement=\(sameElement) "
                + "alive=\(alive) onScreen=\(onScreen) -> \(close ? "hide overlay" : "keep overlay")")
            if close {
                closeSession(pid: pid)
            }
        case .refreshFrame:
            guard pid > 0, let session = sessions[pid], CFEqual(session.element, element) else {
                scheduleEvaluation(pid: pid > 0 ? pid : nil)
                return
            }
            refreshFrame(pid: pid, element: element, session: session)
        case .reevaluate:
            scheduleEvaluation(pid: pid > 0 ? pid : nil)
        }
    }

    private func refreshFrame(pid: pid_t, element: AXUIElement, session: Session) {
        guard let frame = AXSupport.frame(of: element), frame.width > 1 else { return }
        var updated = session
        updated.info = session.info.withFrame(frame)
        updated.lastSeen = Date()
        sessions[pid] = updated
        onUpdate?(updated.info)
        Diagnostics.shared.log("panel moved pid=\(pid) frame=\(frame)")
    }

}

private func panelMonitorCallback(_ observer: AXObserver,
                                  _ element: AXUIElement,
                                  _ notification: CFString,
                                  _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let monitor = Unmanaged<PanelMonitor>.fromOpaque(refcon).takeUnretainedValue()
    monitor.handle(notification: notification as String, element: element)
}
