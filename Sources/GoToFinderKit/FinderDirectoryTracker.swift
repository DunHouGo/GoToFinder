import Foundation
import ApplicationServices
import AppKit

public struct FinderDirectoryUpdate: Equatable, Sendable {
    public let path: String
    public let source: String
    public let capturedAt: Date

    public init(path: String, source: String, capturedAt: Date) {
        self.path = path
        self.source = source
        self.capturedAt = capturedAt
    }
}

/// 持续跟踪 Finder“当前激活目录”。
///
/// 主路径：AXObserver 订阅 Finder 应用元素的聚焦窗口变化/激活/新窗口，
/// 以及聚焦窗口的 destroyed / titleChanged / selectedChildren（多标签切换）。
/// 兜底：1.5s 低频轮询；AX 读不到路径时用 AppleScript（Automation 权限）读取
/// `target of front window`，日志里的 source 会标明具体来源。
/// 目录来源按顺序尝试 AXDocument → AXURL / AXPathField → 路径栏按钮 → AXTitle → AppleScript。
public final class FinderDirectoryTracker {
    public static let finderBundleID = "com.apple.finder"
    public static let pollInterval: TimeInterval = 1.5
    public static let debounceInterval: TimeInterval = 0.15
    /// Finder 窗口默认不暴露 AXDocument/AXURL（实测 noValue/attributeUnsupported），
    /// 路径栏/TabGroup 也常常读不到，因此保留 AppleScript 作为最终兜底。
    public static let appleScriptThrottle: TimeInterval = 2.0

    public var onUpdate: ((FinderDirectoryUpdate) -> Void)?

    private var finderPID: pid_t?
    private var observer: AXObserver?
    private var timer: Timer?
    private var pending: DispatchWorkItem?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var last: FinderDirectoryUpdate?
    private var lastUnresolvedSignature: String?
    private var lastAppleScriptAt = Date.distantPast
    private var lastAppleScriptError: String?
    private var isStarted = false

    /// AX 深度遍历只在串行队列上跑；主线程只负责入队与展示。
    private let queue = DispatchQueue(label: "com.gotofinder.finder-directory", qos: .utility)
    private var busy = false
    private var pendingTouch = false
    private var pendingAllowFallback = false
    /// 已挂过窗口通知的窗口元素：Finder 窗口不常变，避免每 1.5s 在主线程重复挂 80 个节点。
    private var registeredWindow: AXUIElement?
    /// 上一次深度扫描的窗口与标题：轮询时若两者都没变就跳过（通知触发仍强制扫描）。
    private var lastScannedWindow: AXUIElement?
    private var lastScannedTitle = ""
    private var lastScanResolved = false
    /// 面板出现时短暂让路，避免 Finder 的深度 AX 扫描与面板 AX 读取争用。
    private var suspendedUntil = Date.distantPast

    private static let appNotifications: [String] = [
        kAXFocusedWindowChangedNotification as String,
        kAXApplicationActivatedNotification as String,
        kAXWindowCreatedNotification as String,
    ]

    private static let windowNotifications: [String] = [
        kAXUIElementDestroyedNotification as String,
        kAXTitleChangedNotification as String,
        kAXSelectedChildrenChangedNotification as String,
    ]

    public init() {}

    deinit { stop() }

    public var currentPath: String? { last?.path }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        installWorkspaceObservers()
        if timer == nil {
            let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
                self?.tick()
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        attachIfPossible()
        scheduleEvaluate(touch: true, after: 0.2)
        Diagnostics.shared.log("finder tracker started interval=\(Self.pollInterval)s")
    }

    public func stop() {
        isStarted = false
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        pending = nil
        detachObserver()
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(center.removeObserver)
        workspaceObservers.removeAll()
    }

    public func restart() {
        stop()
        start()
    }

    private func installWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == Self.finderBundleID else { return }
            self?.attachIfPossible()
            self?.scheduleEvaluate(touch: true, after: Self.debounceInterval)
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier == self?.finderPID else { return }
            self?.detachObserver()
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                     object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == Self.finderBundleID else { return }
            self?.attachIfPossible()
            self?.scheduleEvaluate(touch: true, after: Self.debounceInterval)
        })
    }

    private func attachIfPossible() {
        // 未授权时静默等待：授权后 tick() 会再次尝试，不需要用户重启 App。
        guard Permissions.accessibilityTrusted else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.finderBundleID).first
        else { return }
        let pid = app.processIdentifier
        if pid == finderPID, observer != nil { return }

        detachObserver()

        var created: AXObserver?
        let rc = AXObserverCreate(pid, finderTrackerCallback, &created)
        guard rc == .success, let created else {
            Diagnostics.shared.log("finder tracker AXObserverCreate failed pid=\(pid) rc=\(rc.rawValue)")
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in Self.appNotifications {
            let add = AXObserverAddNotification(created, appElement, name as CFString, refcon)
            if add != .success, add != .notificationAlreadyRegistered {
                Diagnostics.shared.log("finder tracker add app notification \(name) rc=\(add.rawValue)")
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        observer = created
        finderPID = pid
        Diagnostics.shared.log("finder tracker attached pid=\(pid)")
    }

    private func detachObserver() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        finderPID = nil
        registeredWindow = nil
    }

    private func tick() {
        if observer == nil { attachIfPossible() }
        let finderFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderBundleID
        evaluate(touch: false, allowFallback: finderFrontmost)
    }

    private func scheduleEvaluate(touch: Bool, after delay: TimeInterval) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.evaluate(touch: touch, allowFallback: true) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 主线程只做“取 pid + 入队”；深度 AX 遍历（最贵的部分）全部在串行队列上，
    /// 避免面板出现时的浮层展示被 Finder 目录扫描拖住。
    /// 面板出现 / 浮层布局期间调用：这段时间内跳过 Finder 目录扫描。
    public func suspend(for seconds: TimeInterval) {
        suspendedUntil = max(suspendedUntil, Date().addingTimeInterval(seconds))
    }

    private func evaluate(touch: Bool, allowFallback: Bool) {
        guard Permissions.accessibilityTrusted else { return }
        guard Date() >= suspendedUntil else { return }
        if observer == nil { attachIfPossible() }
        guard let pid = finderPID else { return }
        queue.async { [weak self] in
            self?.evaluateOnQueue(pid: pid, touch: touch, allowFallback: allowFallback)
        }
    }

    private func evaluateOnQueue(pid: pid_t, touch: Bool, allowFallback: Bool) {
        // 串行队列：同一时刻只有一次扫描，避免通知风暴叠加。
        if busy {
            pendingTouch = pendingTouch || touch
            pendingAllowFallback = pendingAllowFallback || allowFallback
            return
        }
        busy = true
        defer {
            busy = false
            if pendingTouch || pendingAllowFallback {
                let nextTouch = pendingTouch
                let nextFallback = pendingAllowFallback
                pendingTouch = false
                pendingAllowFallback = false
                evaluateOnQueue(pid: pid, touch: nextTouch, allowFallback: nextFallback)
            }
        }

        let started = Date()
        let focused = AXSupport.focusedWindow(of: pid)
        let windows = AXSupport.windows(of: pid)
        guard let window = focused ?? windows.first else { return }

        let windowTitle = AXSupport.string(window, kAXTitleAttribute as String) ?? ""
        if !touch, lastScanResolved,
           let lastScannedWindow, CFEqual(lastScannedWindow, window),
           windowTitle == lastScannedTitle {
            return
        }
        lastScannedWindow = window
        lastScannedTitle = windowTitle
        lastScanResolved = false

        DispatchQueue.main.async { [weak self] in
            self?.registerWindowNotificationsIfNeeded(window)
        }

        let title = windowTitle
        let candidates = AXPathReader.candidates(in: window)
        var resolved = AXPathResolver.resolve(candidates)
        if resolved == nil, allowFallback {
            resolved = appleScriptDirectory().map { (path: $0, source: "AppleScript") }
        }
        lastScanResolved = resolved != nil
        let elapsed = Date().timeIntervalSince(started)
        if elapsed > 0.2 {
            Diagnostics.shared.log(String(format: "finder tracker slow scan %.0fms (serial queue, off main)", elapsed * 1000))
        }

        guard let resolved else {
            let signature = "\(title)|" + candidates.map { "\($0.source)=\($0.raw)" }.joined(separator: ",")
            DispatchQueue.main.async { [weak self] in
                self?.logUnresolved(signature: signature, title: title, candidates: candidates)
            }
            return
        }

        let update = FinderDirectoryUpdate(path: resolved.path, source: resolved.source,
                                           capturedAt: Date())
        DispatchQueue.main.async { [weak self] in
            self?.publish(update, title: title, touch: touch)
        }
    }

    /// 主线程：更新快照、打日志、回调（onUpdate 必须在主线程）。
    private func publish(_ update: FinderDirectoryUpdate, title: String, touch: Bool) {
        lastUnresolvedSignature = nil
        let changed = last?.path != update.path
        last = update
        if changed {
            Diagnostics.shared.log("finder directory path=\(update.path) source=\(update.source) "
                + "title=\"\(title)\"")
        }
        if changed || touch {
            onUpdate?(update)
        }
    }

    private func logUnresolved(signature: String, title: String, candidates: [AXPathCandidate]) {
        guard signature != lastUnresolvedSignature else { return }
        lastUnresolvedSignature = signature
        Diagnostics.shared.log("finder directory unresolved title=\"\(title)\" "
            + "candidates=[\(candidates.map { "\($0.source)=\"\($0.raw)\"" }.joined(separator: ", "))]")
    }

    /// AppleScript 兜底：读取 Finder 前台窗口的 target。
    /// 需要“自动化 → Finder”权限；首次调用会弹一次系统授权，之后签名不变就不再询问。
    /// `NSAppleScript` 必须在主线程执行，因此这里从串行队列同步切到主线程（主线程从不等待本队列，不会死锁）。
    private func appleScriptDirectory() -> String? {
        let now = Date()
        guard now.timeIntervalSince(lastAppleScriptAt) >= Self.appleScriptThrottle else { return nil }
        lastAppleScriptAt = now

        var outcome: (path: String?, error: String?) = (nil, nil)
        if Thread.isMainThread {
            outcome = Self.runAppleScript()
        } else {
            DispatchQueue.main.sync { outcome = Self.runAppleScript() }
        }

        if let error = outcome.error {
            if error != lastAppleScriptError {
                lastAppleScriptError = error
                Diagnostics.shared.log("finder tracker AppleScript failed: \(error)")
            }
            return nil
        }
        lastAppleScriptError = nil
        return outcome.path
    }

    private static func runAppleScript() -> (path: String?, error: String?) {
        let script = NSAppleScript(source: """
        tell application "Finder"
            if (count of windows) is 0 then return ""
            try
                return POSIX path of (target of front window as alias)
            on error
                return ""
            end try
        end tell
        """)
        var error: NSDictionary?
        let result = script?.executeAndReturnError(&error).stringValue ?? ""
        if let error {
            let message = (error[NSAppleScript.errorMessage] as? String)
                ?? error.description
            return (nil, message)
        }
        let path = result.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        guard !path.isEmpty, path.hasPrefix("/") else { return (nil, nil) }
        return (path, nil)
    }

    /// 窗口级通知必须挂在窗口元素上；多标签切换订阅 AXTabGroup 的选中变化。
    /// 同一窗口只挂一次：实测每 1.5s 重复挂载会在主线程耗 12ms。
    private func registerWindowNotificationsIfNeeded(_ window: AXUIElement) {
        if let registeredWindow, CFEqual(registeredWindow, window) { return }
        let started = Date()
        let result = registerWindowNotifications(window)
        // 一个通知都没挂上就把窗口记为“已注册”会导致永远不再重试，必须回滚。
        registeredWindow = result.shouldRememberWindow ? window : nil
        let elapsed = Date().timeIntervalSince(started) * 1000
        if !result.shouldRememberWindow || result.firstFailure != nil {
            Diagnostics.shared.log("finder tracker window notifications \(result.describe)"
                + (result.shouldRememberWindow ? " (retry on next scan for the missing ones)"
                                               : " (will retry on next scan)"))
        }
        if elapsed > 2 {
            Diagnostics.shared.log(String(format: "finder tracker notification pass %.0fms (main thread)",
                                          elapsed))
        }
    }

    private func registerWindowNotifications(_ window: AXUIElement) -> WindowNotificationRegistration {
        guard let observer else {
            return WindowNotificationRegistration(added: 0, firstFailure: nil)
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        var added = 0
        var firstFailure: AXError?
        for name in Self.windowNotifications {
            let rc = AXObserverAddNotification(observer, window, name as CFString, refcon)
            if rc == .success || rc == .notificationAlreadyRegistered {
                added += 1
            } else if firstFailure == nil {
                firstFailure = rc
            }
        }
        var budget = 80
        registerTabGroupNotifications(in: window, depth: 0, budget: &budget,
                                      observer: observer, refcon: refcon,
                                      added: &added, firstFailure: &firstFailure)
        return WindowNotificationRegistration(added: added, firstFailure: firstFailure)
    }

    private func registerTabGroupNotifications(in element: AXUIElement, depth: Int,
                                               budget: inout Int, observer: AXObserver,
                                               refcon: UnsafeMutableRawPointer,
                                               added: inout Int,
                                               firstFailure: inout AXError?) {
        guard depth <= 4, budget > 0 else { return }
        budget -= 1
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        if role.contains("Tab") {
            let rc = AXObserverAddNotification(observer, element,
                                               kAXSelectedChildrenChangedNotification as CFString, refcon)
            if rc == .success || rc == .notificationAlreadyRegistered {
                added += 1
            } else if firstFailure == nil {
                firstFailure = rc
            }
        }
        for child in AXSupport.children(element) {
            registerTabGroupNotifications(in: child, depth: depth + 1, budget: &budget,
                                          observer: observer, refcon: refcon,
                                          added: &added, firstFailure: &firstFailure)
        }
    }

    fileprivate func handle(notification name: String) {
        switch name {
        case kAXFocusedWindowChangedNotification,
             kAXApplicationActivatedNotification,
             kAXWindowCreatedNotification,
             kAXTitleChangedNotification,
             kAXSelectedChildrenChangedNotification:
            scheduleEvaluate(touch: true, after: Self.debounceInterval)
        default:
            scheduleEvaluate(touch: false, after: Self.debounceInterval)
        }
    }
}

/// 一次窗口通知挂载的结果。
///
/// 之前只要走到这里就把窗口记为“已注册”，即使一个通知都没挂上也不会再重试，
/// Finder 窗口通知就永久失效（多标签切换/标题变化都不再触发扫描）。
public struct WindowNotificationRegistration: Equatable, Sendable {
    public let added: Int
    public let firstFailure: AXError?

    public init(added: Int, firstFailure: AXError?) {
        self.added = added
        self.firstFailure = firstFailure
    }

    /// 至少挂上一个才值得记住；全失败必须回滚，下次扫描重试。
    public var shouldRememberWindow: Bool { added > 0 }

    public var describe: String {
        guard let firstFailure else { return "registered count=\(added)" }
        return "registered count=\(added) firstError=\(firstFailure.rawValue)"
    }
}

private func finderTrackerCallback(_ observer: AXObserver,
                                   _ element: AXUIElement,
                                   _ notification: CFString,
                                   _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let tracker = Unmanaged<FinderDirectoryTracker>.fromOpaque(refcon).takeUnretainedValue()
    tracker.handle(notification: notification as String)
}
