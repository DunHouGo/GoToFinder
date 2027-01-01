import AppKit
import SwiftUI
import GoToFinderKit

/// 平时是非激活非 key 浮层；用户显式进入输入态时临时允许成为 key window（仍保持 `.nonactivatingPanel`），
/// 让 macOS 输入法（中文拼音等 `NSTextInputClient`）可以把组词与选词直接投递到浮层。
final class NonActivatingPanel: NSPanel {
    var allowKeyForInput = false
    override var canBecomeKey: Bool { allowKeyForInput }
    override var canBecomeMain: Bool { false }
}

/// 承载 `NSTextInputClient` 的隐藏输入视图：在非激活面板成为 key window 时接收 `interpretKeyEvents`，
/// 把中文输入法组词 (`markedText`) 与上屏文本 (`insertText`) 同步给 `OverlayModel`。
@MainActor
final class OverlayIMEInputView: NSView, NSTextInputClient {
    var onInsertText: ((String) -> Void)?
    var onMarkedText: ((String) -> Void)?
    var onDeleteBackward: (() -> Void)?
    var inputScreenRectProvider: (() -> NSRect)?

    private var markedString = ""

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        interpretKeyEvents([event])
    }

    override func doCommand(by selector: Selector) {
        if selector == #selector(NSResponder.deleteBackward(_:)) {
            onDeleteBackward?()
        }
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        markedString = ""
        onMarkedText?("")
        if !text.isEmpty {
            onInsertText?(text)
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let text = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        markedString = text
        onMarkedText?(text)
    }

    func unmarkText() {
        guard !markedString.isEmpty else { return }
        markedString = ""
        onMarkedText?("")
    }

    func selectedRange() -> NSRange {
        NSRange(location: markedString.utf16.count, length: 0)
    }

    func markedRange() -> NSRange {
        markedString.isEmpty
            ? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: 0, length: markedString.utf16.count)
    }

    func hasMarkedText() -> Bool {
        !markedString.isEmpty
    }

    func attributedSubstring(forProposedRange range: NSRange,
                             actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        []
    }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        inputScreenRectProvider?() ?? window?.frame ?? .zero
    }

    func characterIndex(for point: NSPoint) -> Int {
        0
    }
}

/// 非激活 App + 非 key 窗口的第一次点击默认会被 AppKit 吞掉（只用于激活窗口）。
/// `NSHostingView` 继承自 `NSView`，默认 `acceptsFirstMouse == false`，
/// 于是浮层里的单击/双击第一下永远不触发。这里显式接受首击，并在 AppKit 层处理点击。
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var onFirstMouse: ((NSEvent?) -> Void)?
    var onMouseDown: ((NSEvent) -> Void)?
    var onClick: ((CGPoint, Int) -> Void)?
    private var downInView: CGPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        onFirstMouse?(event)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(event)
        downInView = convert(event.locationInWindow, from: nil)
        super.mouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        let up = convert(event.locationInWindow, from: nil)
        if let down = downInView, hypot(up.x - down.x, up.y - down.y) <= 4 {
            // `NSHostingView` 是 flipped 的：convert 出来的 y 已经是“从顶部往下”。
            // 非 flipped 的视图需要再翻一次，保证和 SwiftUI 的行矩形坐标一致。
            let topLeft = isFlipped
                ? up
                : CGPoint(x: up.x, y: bounds.height - up.y)
            // 合成点击（CGEvent 不设 clickState）会给出 clickCount=0，按一次单击处理。
            onClick?(topLeft, max(1, event.clickCount))
        }
        downInView = nil
        super.mouseUp(with: event)
    }
}

@MainActor
final class OverlayController {
    private var window: NonActivatingPanel?
    private var imeView: OverlayIMEInputView?
    private let keyTap = OverlayKeyTap()
    /// 单击跳转后的一段“防漏”窗口：跳转可能让文件面板立刻关闭，
    /// 若不拖住浮层，双击的第二下会落到面板/其他窗口上（误点“打开”）。
    private var clickGuardUntil: CFAbsoluteTime = 0
    /// 延迟 hide 的令牌：每轮显示都会换新，避免旧的延迟隐藏关掉刚唤出的浮层。
    private var hideGate = LatestRequestGate()
    /// 二次面板淡出动画的令牌：重新展开时作废旧淡出回调，避免新面板被误隐藏。
    private var expansionHideGate = LatestRequestGate()
    /// 横栏一次性状态提示的自动回收令牌。
    private var statusGate = LatestRequestGate()
    /// Return 长按/重复只跳一次。
    private var returnGate = ReturnPressGate(window: 0.4)
    /// 最近一次文本输入时间：这之后的一小段静默期内 Tab 让给对话框（保护“输入即搜”）。
    private var lastTextInputAt: CFAbsoluteTime = -.greatestFiniteMagnitude
    /// 文本键前的 AX 焦点探测限频：命名框一出现，第一次按键就要把键盘还回去。
    private var lastTextTargetProbeAt: CFAbsoluteTime = -.greatestFiniteMagnitude
    private static let textTargetProbeInterval: CFAbsoluteTime = 0.25
    /// 用户显式点进浮层输入区时，底层面板原本持有的 AX 文本框签名（如 Save 面板文件名框）。
    private var inputFocusBaselineField: String?
    let model = OverlayModel()
    /// 输入事件日志（探针用）；正式运行时只写 Diagnostics。
    var inputLog: ((String) -> Void)?
    /// 截图探针用：强制横栏/侧栏形态；正式运行恒为 nil，仍按用户设置解析。
    var placementModeOverride: OverlayPlacementMode?
    /// 截图探针用：临时覆盖横栏与对话框的间距；正式运行恒为 nil（固定 6pt）。
    var dialogGapOverride: Int?
    /// HIG：开启「减弱动态效果」时，展开/收起面板直接落位。
    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    /// 双击 Ctrl（可选）触发的快速搜索入口，由 AppCoordinator 接线。
    var onQuickSearch: (() -> Void)?
    /// 撤销自动跳转：AppCoordinator 把面板跳回原目录。
    var onUndoAutoJump: ((String) -> Void)?
    /// 浮层收起后的回调：AppCoordinator 用它结束对应会话。
    /// 否则「点外部关闭」只收窗口不收会话，下一次 ⌥G 会被残留会话吞掉。
    var onHide: ((OverlaySessionMode) -> Void)?
    /// 设置窗口成为 key window 时置 true：键盘交给设置页，浮层不再吞键。
    var passthroughKeys = false
    /// 设置页打开期间暂停“浮层跟随面板层级”，否则 150ms 校正会把浮层重新抬回面板之上。
    private(set) var zOrderSuppressed = false
    /// 无面板浮层的“点击外部关闭”监听。
    private var outsideClickMonitors: [Any] = []
    /// 无面板浮层：⌘Tab 或点击切换前台 App 时立即关闭浮层。
    private var appSwitchObserver: NSObjectProtocol?
    /// NSMenu 是同步弹出的；持有 target 直到菜单关闭。
    private var barMenuTargets: [MenuActionTarget] = []

    private let panelSearch = PanelSearchBridge()
    private var panelSearchState = PanelSearchSyncState()
    private var panelSearchWork: DispatchWorkItem?
    private var pathCompletionTask: Task<Void, Never>?
    /// 查询非空时从横栏展开的二次结果面板（独立的非 key 窗口）。
    /// 非 private：探针需要把面板提到 screenSaver 层拍截图。
    var expansionWindow: NonActivatingPanel?
    private var expansionHost: ExpansionClickHostView?

    /// 探针/调试用：二次面板当前 frame。
    var currentExpansionFrame: CGRect? {
        guard let expansionWindow, expansionWindow.isVisible else { return nil }
        return expansionWindow.frame
    }

    init() {
        model.onQueryChanged = { [weak self] query in
            self?.syncPanelSearch(query)
        }
        model.onQueryChangedForPaths = { [weak self] query in
            self?.schedulePathCompletion(query)
        }
        model.onUndoAutoJump = { [weak self] path in
            self?.onUndoAutoJump?(path)
        }
        model.onResultsChanged = { [weak self] in
            self?.refreshExpansion()
        }
    }

    private func schedulePathCompletion(_ query: String) {
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
        guard PathCompletion.isPathQuery(query) else { return }
        let exclusions = ExclusionStore().rules
        pathCompletionTask = Task { [weak self] in
            let suggestions = await Task.detached(priority: .userInitiated) {
                PathCompletion.folderSuggestions(for: query, exclusions: exclusions, limit: 30)
            }.value
            guard !Task.isCancelled else { return }
            self?.model.setPathSuggestions(suggestions, for: query)
        }
    }

    static let size = CGSize(width: 320, height: 348)

    var isVisible: Bool { window?.isVisible ?? false }
    var isKeyWindow: Bool { window?.isKeyWindow ?? false }
    var currentFrame: CGRect? { window?.frame }
    var overlayWindow: NSWindow? { window }
    /// 当前可见的是否是无面板（全局）浮层。
    var isGlobalSession: Bool { isVisible && model.sessionMode == .global }

    private func note(_ message: String) {
        let ms = Int((CFAbsoluteTimeGetCurrent() * 1000).rounded())
        let line = "t=\(ms) \(message)"
        Diagnostics.shared.log("input: \(line)")
        inputLog?(line)
    }

    func visibilitySummary() -> String {
        "visible=\(isVisible) frame=\(window.map { "\($0.frame)" } ?? "-")"
    }

    @discardableResult
    func show(panelInfo: PanelInfo, items: [FolderSuggestion], isLoading: Bool = false,
              reason: String = "panel appeared",
              trace: LatencyTrace? = nil) -> String {
        let latency = trace ?? LatencyTrace(label: "panel", start: panelInfo.appearedAt)
        model.clickMode = AppSettings().overlayClickMode
        model.surfaceOpacity = OverlaySurfaceOpacity.opacity(
            percent: AppSettings().overlaySurfaceOpacityPercent)
        model.sessionMode = .panel
        model.globalAppName = nil
        model.panel = panelInfo
        model.failure = nil
        model.status = nil
        model.statusProgress = false
        model.clearUndo()
        model.query = ""
        model.clearMarkedTextSilently()
        model.inputFocused = false
        resignOverlayKeyForInput(reactivatePanel: false, notifyQuery: false)
        inputFocusBaselineField = nil
        lastTextTargetProbeAt = -.greatestFiniteMagnitude
        panelSearchWork?.cancel()
        panelSearchState.markWritten(nil)
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
        model.pathSuggestions = []
        model.isLoading = isLoading
        model.selectionUserDriven = false
        model.resetClickCoalescer()
        returnGate.reset()
        clickGuardUntil = 0
        // 新一轮显示：作废任何在途的延迟 hide。
        _ = hideGate.begin()
        hideExpansion(animated: false)
        if model.items != items {
            model.items = items
        }
        let visible = model.visibleItems
        if model.selectedID == nil || !visible.contains(where: { $0.id == model.selectedID }) {
            model.selectedID = visible.first?.id
        }

        let panel = ensureWindow()
        latency.mark("window")
        position(panel, beside: panelInfo.frame)
        latency.mark("layout")
        panel.orderFrontRegardless()
        installFocusMonitor()
        latency.mark("show")
        latency.mark("visible")
        Diagnostics.shared.log("overlay show reason=\(reason) pid=\(panelInfo.pid) "
            + "kind=\(panelInfo.kind.rawValue) fingerprint=\(panelInfo.fingerprint) "
            + "items=\(items.count) loading=\(isLoading) \(visibilitySummary())")
        return "\(visibilitySummary()) \(latency.summary)"
    }

    /// 候选读取完成：从 loading 切到 empty/ready，不重建窗口。
    func setItems(_ items: [FolderSuggestion]) {
        model.setItems(items)
    }

    /// 无面板时的全局浮层：同一套窗口与键盘 tap，只是内容与动作不同。
    @discardableResult
    func showGlobal(appName: String?, items: [FolderSuggestion]) -> String {
        model.clickMode = AppSettings().overlayClickMode
        model.surfaceOpacity = OverlaySurfaceOpacity.opacity(
            percent: AppSettings().overlaySurfaceOpacityPercent)
        // 无面板浮层不贴任何对话框，始终保持旧的居中列表布局。
        model.placementMode = .side
        model.resolvedPlacement = .side
        model.currentFolderPath = nil
        model.sessionMode = .global
        model.globalAppName = appName
        model.panel = nil
        model.failure = nil
        model.status = nil
        model.statusProgress = false
        model.clearUndo()
        model.query = ""
        model.clearMarkedTextSilently()
        // 从无面板唤出时直接进入输入态：光标可见，查询非空时立即展开结果。
        model.inputFocused = true
        inputFocusBaselineField = nil
        lastTextTargetProbeAt = -.greatestFiniteMagnitude
        panelSearchWork?.cancel()
        panelSearchWork = nil
        panelSearchState.markWritten(nil)
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
        model.pathSuggestions = []
        model.isLoading = false
        model.selectionUserDriven = false
        model.resetClickCoalescer()
        returnGate.reset()
        clickGuardUntil = 0
        // 新一轮显示：作废任何在途的延迟 hide。
        _ = hideGate.begin()
        hideExpansion(animated: false)
        if model.items != items {
            model.items = items
        }
        let visible = model.visibleItems
        if model.selectedID == nil || !visible.contains(where: { $0.id == model.selectedID }) {
            model.selectedID = visible.first?.id
        }

        let panel = ensureWindow()
        // 无面板浮层不跟随任何对话框，始终用 floating 层。
        panel.level = .floating
        positionGlobally(panel)
        panel.orderFrontRegardless()
        activateOverlayKeyForInput()
        installOutsideClickMonitor()
        installFocusMonitor()
        Diagnostics.shared.log("global overlay show app=\(appName ?? "-") "
            + "items=\(items.count) \(visibilitySummary())")
        return visibilitySummary()
    }

    /// 启动时预创建浮层窗口并完成一次离屏布局，把 `NSHostingView` 的首次构建成本
    /// 从“面板出现”路径上挪走。以 alpha=0 显示一帧再收回，不会闪现。
    func prewarm() {
        installKeyTapIfNeeded()
        let panel = ensureWindow()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        panel.orderOut(nil)
        panel.alphaValue = 1
        Diagnostics.shared.log("overlay prewarmed \(visibilitySummary())")
    }

    func updatePosition(for panelInfo: PanelInfo) {
        guard let window else { return }
        position(window, beside: panelInfo.frame)
        refreshExpansion()
    }

    func hide(reason: String) {
        // 浮层关闭前先清空面板搜索框；否则面板会一直停在过滤状态（最容易漏的副作用）。
        clearPanelSearch()
        // 双击的第二下必须被浮层吞掉（即使是“跳转成功 → 面板关闭”导致的隐藏）。
        // 到点再隐藏，正常路径下延迟 ≤ JumpClickCoalescer.defaultWindow。
        let remaining = clickGuardUntil - CFAbsoluteTimeGetCurrent()
        if remaining > 0 {
            clickGuardUntil = 0
            // 期间若浮层又被唤出（新一轮 show），这次延迟隐藏必须作废，否则刚显示就被关掉。
            let hideToken = hideGate.begin()
            Diagnostics.shared.log("overlay hide deferred \(Int((remaining * 1000).rounded()))ms "
                + "reason=\(reason) guard=double-click")
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self] in
                guard let self, self.hideGate.isCurrent(hideToken) else { return }
                self.hide(reason: "\(reason) (deferred)")
            }
            return
        }
        let wasVisible = window?.isVisible ?? false
        let pid = model.panel?.pid
        let mode = model.sessionMode
        removeOutsideClickMonitor()
        removeFocusMonitor()
        hideExpansion(animated: false)
        resignOverlayKeyForInput(reactivatePanel: false, notifyQuery: false)
        model.inputFocused = false
        model.focusedElement = nil
        inputFocusBaselineField = nil
        pathCompletionTask?.cancel()
        pathCompletionTask = nil
        model.pathSuggestions = []
        model.setFileItems([])
        window?.orderOut(nil)
        model.panel = nil
        Diagnostics.shared.log("overlay hide reason=\(reason) pid=\(pid.map(String.init) ?? "-") "
            + "wasVisible=\(wasVisible) nowVisible=\(isVisible)")
        if wasVisible { onHide?(mode) }
    }

    /// 设置窗口打开时把浮层降到普通层级：仍然保持打开，但不盖住设置页。
    /// 降低期间暂停 z 序跟随，避免 150ms 校正又把它抬回面板层级。
    func lowerForSettings(_ lowered: Bool) {
        zOrderSuppressed = lowered
        let targetLevel: NSWindow.Level = lowered ? .normal : .floating
        window?.level = targetLevel
        if let expansion = expansionWindow, expansion.isVisible {
            expansion.level = targetLevel
        }
    }

    /// 面板会话：浮层（以及展开面板）的窗口层级对齐面板窗口。
    func setOverlayLevel(_ level: Int) {
        let target = NSWindow.Level(rawValue: level)
        if let window, window.level != target {
            window.level = target
        }
        if let expansion = expansionWindow, expansion.isVisible, expansion.level != target {
            expansion.level = target
        }
        orderExpansionAboveBar()
    }

    /// 展开面板始终压在横栏之上；两窗几何上不相交，这里只决定跨 App 的叠层。
    func orderExpansionAboveBar() {
        guard let window, let expansion = expansionWindow, expansion.isVisible else { return }
        expansion.order(.above, relativeTo: window.windowNumber)
    }

    /// 面板所在 App 在前台：把浮层排到面板窗口正上方。
    /// `--probe-overlay-zorder` 实测跨进程 `order(.above, relativeTo:)` 有效
    /// （overlayIndex 12 → 4，紧挨 panelIndex 4 → 5），所以优先用它；
    /// 拿不到窗口编号时才退回同层 `orderFrontRegardless()`。
    func orderOverlayAbovePanel(relativeTo panelWindowNumber: Int?) {
        guard let window else { return }
        if let panelWindowNumber, panelWindowNumber > 0 {
            window.order(.above, relativeTo: panelWindowNumber)
        } else {
            window.orderFrontRegardless()
        }
        if let expansion = expansionWindow, expansion.isVisible {
            expansion.order(.above, relativeTo: window.windowNumber)
        }
    }

    /// 权限运行中被撤销：浮层降级为只读。`nil` 表示恢复可跳。
    func setReadOnly(message: String?) {
        guard model.readOnlyMessage != message else { return }
        model.readOnlyMessage = message
        Diagnostics.shared.log("overlay read-only=\(message ?? "off")")
    }

    func showStatus(_ message: String, isError: Bool, progress: Bool = false) {
        if isError {
            // 旧的错误入口统一收敛到失败态（红色横幅 + Retry 由状态机决定）。
            showFailure(message: message, path: nil, retryable: false)
        } else {
            let token = statusGate.begin()
            model.isLoading = false
            model.failure = nil
            model.status = message
            model.statusProgress = progress
            model.clearUndo()
            // 横栏没有独立页脚：非进行中的一次性提示 2.2 秒后自动收起，把位置还给快捷 chips。
            if !progress {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
                    guard let self, self.statusGate.isCurrent(token),
                          self.model.undo == nil, !self.model.statusProgress,
                          self.model.status == message else { return }
                    self.model.status = nil
                }
            }
        }
    }

    /// 自动跳转成功后的 3 秒撤销提示。读不到原目录时调用方不应调用这里。
    func showAutoJumpUndo(message: String, previous: String, target: String, now: Date = Date()) {
        guard let undo = AutoJumpUndo.make(previous: previous, target: target, now: now) else { return }
        _ = statusGate.begin()
        model.showUndo(undo, message: message)
        let token = undo
        DispatchQueue.main.asyncAfter(deadline: .now() + AutoJumpUndo.window) { [weak self] in
            guard let self, self.model.undo == token else { return }
            self.model.clearUndo()
            if self.model.status == message {
                self.model.status = nil
            }
            Diagnostics.shared.log("auto jump undo expired")
        }
        Diagnostics.shared.log("auto jump undo offered previous=\(previous) target=\(target) window=\(Int(AutoJumpUndo.window))s")
    }

    /// 跳转未生效：红色“未生效” + Retry + 复制路径。
    func showFailure(message: String, path: String?, retryable: Bool) {
        model.showFailure(JumpFailureInfo(message: message, path: path, isRetryable: retryable))
        Diagnostics.shared.log("overlay failure path=\(path ?? "-") retryable=\(retryable) message=\(message)")
    }

    // MARK: - 面板搜索框同步（输入即搜）

    /// 输入变化 → 去抖 100ms 写入面板；清空立即写（Esc 第一下要马上看到列表恢复）。
    /// 任何 AX 失败都静默降级，只过滤我们自己的候选列表。
    private func syncPanelSearch(_ query: String) {
        guard AppSettings().typeToFilterPanel else { return }
        guard let pid = model.panel?.pid else { return }
        panelSearchWork?.cancel()
        panelSearchWork = nil
        if query.isEmpty {
            writePanelSearch("", pid: pid)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.writePanelSearch(query, pid: pid)
        }
        panelSearchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(PanelSearchSync.debounceMilliseconds),
                                      execute: work)
    }

    private func writePanelSearch(_ query: String, pid: pid_t) {
        guard let value = panelSearchState.plan(for: query) else { return }
        let ok = panelSearch.write(value, to: pid, panel: model.panel)
        if ok { panelSearchState.markWritten(value) }
        note("panel search write=\"\(value)\" pid=\(pid) ok=\(ok)")
    }

    /// 浮层关闭：只有我们真的写过非空关键字时才清空，避免误删用户自己在面板里输入的内容。
    private func clearPanelSearch() {
        panelSearchWork?.cancel()
        panelSearchWork = nil
        defer { panelSearchState.markWritten(nil) }
        guard let pid = model.panel?.pid,
              let last = panelSearchState.lastWritten, !last.isEmpty,
              let value = PanelSearchSync.onHideWrite else { return }
        let ok = panelSearch.write(value, to: pid, panel: model.panel)
        note("panel search clear pid=\(pid) ok=\(ok)")
    }

    // MARK: - 键盘

    private func captureInputFocusBaseline() {
        lastTextTargetProbeAt = -.greatestFiniteMagnitude
        guard model.sessionMode == .panel,
              let focused = AXSystemBridge().focusedField() else {
            inputFocusBaselineField = nil
            return
        }
        inputFocusBaselineField = Self.fieldSignature(focused)
    }

    private static func fieldSignature(_ field: AXFieldSnapshot) -> String {
        "\(field.role)|\(field.identifier ?? "")|\(field.title ?? "")"
    }

    /// 面板里出现了“别的文本框”（新建文件夹命名框、另存为文件名框）时，键盘归它。
    /// AX 查询限频 0.25s：命名框一出现，第一次按键就足以把浮层踢出输入态。
    private func panelOwnsTypedText() -> Bool {
        guard model.sessionMode == .panel else { return false }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastTextTargetProbeAt >= Self.textTargetProbeInterval else { return false }
        lastTextTargetProbeAt = now
        guard let focused = AXSystemBridge().focusedField() else { return false }
        guard PanelSearchSync.shouldYieldText(focusedRole: focused.role,
                                              focusedIdentifier: focused.identifier) else {
            return false
        }
        // 用户显式点进浮层输入区时，Save 面板的文件名框本来就持有 AX 焦点；
        // 只有后续焦点切到了新的文本框（如新建文件夹命名框）才让出键盘。
        if let baseline = inputFocusBaselineField, Self.fieldSignature(focused) == baseline {
            return false
        }
        return true
    }

    /// 事件 tap 的回调（主 RunLoop）：浮层不可见时一律放行。
    /// Return 的消费边界见 `OverlayKeyPolicy.consumesReturn`：
    /// 用户已经选过行 → 一次即跳；否则只有面板焦点不在文本输入框时才接管。
    /// Esc 两段式：先清空过滤，过滤已空才关浮层。
    func handleKey(_ command: OverlayKeyCommand) -> Bool {
        // 设置窗口是 key window 时，键盘归设置页；浮层只是“陪看”，不能吞键。
        guard !passthroughKeys else {
            note("key: \(command) passthrough settings-window")
            return false
        }
        let visible = isVisible
        let items = model.visibleItems
        let hasItems = !items.isEmpty
        // 焦点链激活：空格/Return 只作用于当前焦点元素，绝不回落到列表选中项。
        // 搜索框返回 .beginTextInput（置输入态）后继续走既有 jump/preview 语义，
        // 所以 Return 在搜索框上仍是“立即跳转”，在 chip 上只跳该 chip。
        if let focus = model.focusedElement,
           let action = OverlayFocusActivation.action(for: focus, command: command) {
            let consumed = performFocusAction(action)
            note("key: \(command) focus=\(focus.debugName) action=\(action) consumed=\(consumed)")
            if consumed { return true }
        }
        switch command {
        case .moveUp, .moveDown:
            if model.inputFocused, !OverlayFocusChain.allowsListMovement(focusedElement: model.focusedElement) {
                note("key: \(command) suppressed on focus=\(model.focusedElement?.debugName ?? "-")")
                return true
            }
            // 二次面板只属于输入态：失焦后仍保留查询时，方向键要还给目标 App。
            if model.inputFocused, model.isExpansionVisible {
                model.moveExpansion(by: command == .moveUp ? -1 : 1)
                note("key: \(command) expansion index=\(model.expansionIndex) rows=\(model.expansionRows.count)")
                return true
            }
            let consumed = OverlayKeyPolicy.consumesMovement(isVisible: visible, hasItems: hasItems,
                                                             isInputActive: model.inputFocused)
            note("key: \(command) consumed=\(consumed) visible=\(visible) items=\(hasItems) "
                + "inputActive=\(model.inputFocused)")
            guard consumed else { return false }
            moveSelection(by: command == .moveUp ? -1 : 1)
            return true
        case .moveLeft, .moveRight:
            guard visible, model.inputFocused else { return false }
            guard !panelOwnsTypedText() else {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                return false
            }
            model.moveCaret(by: command == .moveLeft ? -1 : 1)
            note("key: \(command) caret=\(model.caretIndex)/\(model.query.count)")
            return true
        case .selectAll:
            guard visible, model.inputFocused else { return false }
            model.selectAllQuery()
            note("key: selectAll query=\"\(model.query)\"")
            return true
        case .paste:
            guard visible, model.inputFocused else { return false }
            guard !panelOwnsTypedText() else {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                return false
            }
            if let pasted = NSPasteboard.general.string(forType: .string)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty {
                let singleLine = pasted.components(separatedBy: .newlines).first ?? pasted
                lastTextInputAt = CFAbsoluteTimeGetCurrent()
                model.insertQueryText(singleLine)
                note("key: paste=\"\(singleLine)\" query=\"\(model.query)\"")
            }
            return true
        case .home, .end, .pageUp, .pageDown, .nextGroup, .previousGroup:
            let consumed = OverlayKeyPolicy.consumesMovement(isVisible: visible, hasItems: hasItems,
                                                             isInputActive: model.inputFocused)
            note("key: \(command) consumed=\(consumed) visible=\(visible) items=\(hasItems)")
            guard consumed else { return false }
            let current = model.selectedID.flatMap { id in items.firstIndex(where: { $0.id == id }) }
            guard let index = OverlayKeyboard.targetIndex(command, current: current, count: items.count,
                                                          pageSize: 6, groupStarts: groupStarts) else {
                return true
            }
            model.select(items[index])
            return true
        case .text(let text):
            if text == "/",
               visible, model.isBarMode, !model.inputFocused,
               model.sessionMode == .panel, model.readOnlyMessage == nil,
               AXSystemBridge().focusedField() == nil {
                model.focusedElement = .searchField
                model.focusInput()
                captureInputFocusBaseline()
                activateOverlayKeyForInput()
                note("key: / focused bar search")
                return true
            }
            guard OverlayKeyPolicy.consumesText(isVisible: visible,
                                                isInputActive: model.inputFocused) else { return false }
            guard !panelOwnsTypedText() else {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                note("key: text=\(text) yields to panel text field")
                return false
            }
            lastTextInputAt = CFAbsoluteTimeGetCurrent()
            model.appendQuery(text)
            note("key: text=\(text) query=\(model.query) visible=\(model.visibleItems.count)")
            return true
        case .deleteBackward:
            guard OverlayKeyPolicy.consumesBackspace(isVisible: visible,
                                                     isInputActive: model.inputFocused) else { return false }
            guard !panelOwnsTypedText() else {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                note("key: backspace yields to panel text field")
                return false
            }
            guard !model.query.isEmpty else {
                note("key: backspace swallowed (empty focused input)")
                return true
            }
            lastTextInputAt = CFAbsoluteTimeGetCurrent()
            model.deleteBackward()
            note("key: backspace query=\(model.query) visible=\(model.visibleItems.count)")
            return true
        case .focusNext, .focusPrevious:
            // Tab 只在一段“空闲窗口”里接管：浮层可见、没在输入、不是只读浮层。
            // 用户一旦打过字（查询非空或刚按过键），Tab 立刻让回给对话框，保护输入即搜。
            let recentlyTyped = CFAbsoluteTimeGetCurrent() - lastTextInputAt < OverlayFocusGate.typingGrace
            let typing = model.isSearching || recentlyTyped
            let consumes = OverlayFocusGate.consumesTab(isVisible: visible,
                                                        isTextInputActive: typing,
                                                        isReadOnly: model.readOnlyMessage != nil,
                                                        isKeyboardActive: model.inputFocused)
            note("key: \(command) consumed=\(consumes) visible=\(visible) typing=\(typing) "
                + "query=\"\(model.query)\"")
            guard consumes else { return false }
            let chain = model.focusChain
            guard let next = OverlayFocusChain.advance(from: model.focusedElement,
                                                       forward: command == .focusNext, in: chain) else {
                return false
            }
            model.focusedElement = next
            note("focus=\(next.debugName) chain=\(chain.map(\.debugName).joined(separator: ">"))")
            return true
        case .jumpFinder:
            guard visible, model.sessionMode == .panel else { return false }
            note("key: jump to Finder directory")
            model.onJumpFinder?()
            return true
        case .favorite(let index):
            guard visible, model.sessionMode == .panel else { return false }
            note("key: favorite index=\(index)")
            model.onFavorite?(index)
            return true
        case .preview:
            // 空格也是普通字符：浮层没进入输入态时放行，别把别的 App 里的空格吃掉。
            guard OverlayKeyPolicy.consumesText(isVisible: visible,
                                                isInputActive: model.inputFocused) else { return false }
            guard !panelOwnsTypedText() else {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                note("key: preview yields to panel text field")
                return false
            }
            if model.isBarMode, model.inputFocused {
                lastTextInputAt = CFAbsoluteTimeGetCurrent()
                model.appendQuery(" ")
                note("key: space appended in bar search")
                return true
            }
            if let item = model.selectedItem {
                let info = L10n.format(.overlayPreviewFormat,
                                       (item.path as NSString).abbreviatingWithTildeInPath)
                showStatus(info, isError: false)
                note("key: preview path=\(item.path)")
            } else {
                showStatus(L10n.t(.overlayPreviewEmpty), isError: false)
                note("key: preview empty")
            }
            return true
        case .jump:
            // 只读浮层不接管 Return：不查焦点、不发键，让按键继续落到面板。
            if model.sessionMode == .panel, let notice = model.readOnlyMessage {
                note("key: Return not consumed (read-only overlay: \(notice))")
                return false
            }
            // 从这里开始计时：key→⌘⇧G 必须包含焦点判断的开销，否则数字会假快。
            OverlayInputClock.shared.markKey()
            // 浮层收起时 Return 不归浮层，AX 查询纯属白等（面板卡住会把主线程一起冻住）。
            let focusedField = visible ? AXSystemBridge().focusedField() : nil
            // 命名框/文件名框（不是面板搜索框）持有焦点且不是输入基线时，Return 属于它。
            if let focusedField,
               PanelSearchSync.shouldYieldText(focusedRole: focusedField.role,
                                               focusedIdentifier: focusedField.identifier),
               inputFocusBaselineField == nil || Self.fieldSignature(focusedField) != inputFocusBaselineField {
                inputFocusBaselineField = nil
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                note("key: Return yields to panel text field \(focusedField.summary)")
                return false
            }
            // 查询非空或输入态展开：Return 执行二次面板里选中的行（文件夹跳转 / 文件跳父目录）。
            if model.isExpansionVisible, let row = model.selectedExpansionRow {
                note("key: Return expansion row=\(row.name) kind=\(row.kind.rawValue)")
                activateExpansion(row)
                return true
            }
            let focusIsTextEntry = focusedField != nil
            let consumed = OverlayKeyPolicy.consumesReturn(isVisible: visible, hasItems: hasItems,
                                                            selectionUserDriven: model.selectionUserDriven,
                                                            focusIsTextEntry: focusIsTextEntry)
            note("key: Return consumed=\(consumed) visible=\(visible) items=\(hasItems) "
                + "userDriven=\(model.selectionUserDriven) focusText=\(focusIsTextEntry)")
            guard consumed else { return false }
            // 同一时间窗内只接受一次，避免长按 Return 连跳。
            guard returnGate.accept(at: CFAbsoluteTimeGetCurrent()) else {
                note("key: Return ignored (repeat within gate)")
                return true
            }
            guard let item = model.selectedItem ?? items.first else { return false }
            if item.isMissing {
                model.showUnavailable(item)
                return true
            }
            resignOverlayKeyForInput(reactivatePanel: true)
            model.jump(item)
            return true
        case .closeOverlay:
            guard visible else { return false }
            switch OverlayEscape.outcome(query: model.query) {
            case .clearQuery:
                note("key: Esc cleared query \"\(model.query)\"")
                model.clearQuery()
                // Esc 先收二级面板：退出输入态后，失焦且查询为空 → 面板收起。
                resignOverlayKeyForInput(reactivatePanel: true)
                model.blurInput()
                return true
            case .closeOverlay:
                note("key: Esc closes overlay")
                hide(reason: "esc from overlay (file panel stays open)")
                return true
            }
        }
    }

    /// 焦点链激活的落点。返回 true 表示按键已被消费；
    /// 返回 false 表示置完输入态后继续走既有语义（搜索框上的 Return 仍立即跳转）。
    @discardableResult
    private func performFocusAction(_ action: OverlayFocusAction) -> Bool {
        switch action {
        case .beginTextInput:
            model.focusedElement = .searchField
            model.focusInput()
            captureInputFocusBaseline()
            activateOverlayKeyForInput()
            return false
        case .openSettings:
            model.onOpenSettings?()
            return true
        case .showOverflowMenu:
            showBarMenu()
            return true
        case .showMoreChipsMenu:
            showOverflowMenu()
            return true
        case .jumpChip(let id):
            // 只读浮层不接管激活键：让按键继续落到面板。
            if model.sessionMode == .panel, let notice = model.readOnlyMessage {
                note("focus jump not consumed (read-only overlay: \(notice))")
                return false
            }
            guard let item = model.jumpItem(forOverlayID: id) else { return false }
            if item.isMissing {
                model.showUnavailable(item)
            } else {
                resignOverlayKeyForInput(reactivatePanel: true)
                model.jump(item)
            }
            return true
        case .openRow(let index):
            guard model.expansionRows.indices.contains(index) else { return false }
            if model.sessionMode == .panel, let notice = model.readOnlyMessage {
                note("focus row not consumed (read-only overlay: \(notice))")
                return false
            }
            model.expansionIndex = index
            activateExpansion(model.expansionRows[index])
            return true
        }
    }

    /// 键盘 tab 切换用的分组起点（与界面分组一致）。
    private var groupStarts: [Int] {
        let sections = model.sections
        var starts: [Int] = []
        var offset = 0
        for group in [sections.finderSidebar, sections.favorites, sections.app, sections.recent]
        where !group.isEmpty {
            starts.append(offset)
            offset += group.count
        }
        return starts
    }

    private func installKeyTapIfNeeded() {
        guard !keyTap.isInstalled else { return }
        keyTap.onEvent = { [weak self] line in
            self?.note(line)
        }
        keyTap.onDoubleControl = { [weak self] in
            self?.onQuickSearch?()
        }
        keyTap.isFilterEmpty = { [weak self] in
            self?.model.query.isEmpty ?? false
        }
        keyTap.shouldPassThroughToIME = { [weak self] keyCode, flags in
            guard let self else { return false }
            guard self.isVisible, !self.passthroughKeys, self.model.inputFocused else { return false }
            guard let window = self.window, window.isKeyWindow else { return false }
            let commandKeys: CGEventFlags = [.maskCommand, .maskControl]
            guard flags.intersection(commandKeys).isEmpty else { return false }
            if self.imeView?.hasMarkedText() == true {
                return true
            }
            let reservedKeyCodes: Set<UInt16> = [126, 125, 123, 124, 36, 76, 53, 48, 51, 115, 119, 116, 121, 117]
            if reservedKeyCodes.contains(keyCode) { return false }
            if keyCode == 49, !self.model.isBarMode, self.model.query.isEmpty { return false }
            if self.panelOwnsTypedText() {
                self.inputFocusBaselineField = nil
                self.resignOverlayKeyForInput(reactivatePanel: true)
                self.model.blurInput()
                return false
            }
            return true
        }
        keyTap.start { [weak self] command in
            self?.handleKey(command) ?? false
        }
    }

    private func activateOverlayKeyForInput() {
        guard let window, window.isVisible else { return }
        window.allowKeyForInput = true
        window.makeKey()
        if let imeView {
            window.makeFirstResponder(imeView)
        }
    }

    private func resignOverlayKeyForInput(reactivatePanel: Bool, notifyQuery: Bool = true) {
        if notifyQuery {
            imeView?.unmarkText()
            model.setMarkedText("")
        } else {
            // 隐藏/重置路径：静默清空组词，避免把旧查询重新写回面板或触发文件搜索。
            model.clearMarkedTextSilently()
            imeView?.unmarkText()
        }
        window?.allowKeyForInput = false
        if window?.isKeyWindow == true {
            window?.resignKey()
        }
        if reactivatePanel, model.sessionMode == .panel, let pid = model.panel?.pid {
            NSRunningApplication(processIdentifier: pid)?.activate()
        }
    }

    private func moveSelection(by delta: Int) {
        let items = model.visibleItems
        let current = model.selectedID.flatMap { id in items.firstIndex(where: { $0.id == id }) }
        guard let next = SelectionStepper.move(current: current, count: items.count, delta: delta) else {
            return
        }
        model.select(items[next])
    }

    // MARK: - 窗口

    private func ensureWindow() -> NonActivatingPanel {
        if let window { return window }
        let panel = NonActivatingPanel(contentRect: CGRect(origin: .zero, size: Self.size),
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.worksWhenModal = true
        panel.isMovable = false

        let host = FirstMouseHostingView(rootView: OverlayView(model: model))
        host.onFirstMouse = { [weak self] event in
            let clickCount = event?.clickCount ?? 0
            let location = event.map { "\($0.locationInWindow)" } ?? "-"
            self?.note("mouse: acceptsFirstMouse=true clickCount=\(clickCount) loc=\(location)")
        }
        host.onMouseDown = { [weak self] event in
            guard let self else { return }
            let isOverlayWindow = event.window === self.window
            self.note("mouse: down clickCount=\(event.clickCount) loc=\(event.locationInWindow) "
                + "overlayWindow=\(isOverlayWindow) appActive=\(NSApp.isActive) "
                + "panelKey=\(self.window?.isKeyWindow ?? false)")
        }
        host.onClick = { [weak self] point, clickCount in
            self?.handleOverlayClick(at: point, clickCount: clickCount)
        }
        host.wantsLayer = true
        host.layer?.cornerRadius = BarOverlayVisualStyle.panelCornerRadius
        host.layer?.masksToBounds = true

        let ime = OverlayIMEInputView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        ime.onInsertText = { [weak self] text in
            guard let self else { return }
            self.lastTextInputAt = CFAbsoluteTimeGetCurrent()
            self.model.appendQuery(text)
            self.note("ime: insert=\"\(text)\" query=\"\(self.model.query)\"")
        }
        ime.onMarkedText = { [weak self] marked in
            self?.model.setMarkedText(marked)
        }
        ime.onDeleteBackward = { [weak self] in
            guard let self, !self.model.query.isEmpty else { return }
            self.lastTextInputAt = CFAbsoluteTimeGetCurrent()
            self.model.deleteBackward()
        }
        ime.inputScreenRectProvider = { [weak self, weak panel] in
            guard let self, let panel else { return .zero }
            let rect = self.model.barInputRect
            guard rect.width > 0, rect.height > 0, let content = panel.contentView else {
                return panel.frame
            }
            let localY = content.isFlipped ? rect.minY : content.bounds.height - rect.maxY
            let viewRect = CGRect(x: rect.minX, y: localY, width: rect.width, height: rect.height)
            let windowRect = content.convert(viewRect, to: nil)
            return panel.convertToScreen(windowRect)
        }
        host.addSubview(ime)
        imeView = ime

        panel.contentView = host
        window = panel
        return panel
    }

    // MARK: - 二次展开面板

    /// 查询非空时把结果面板贴在横栏外侧；查询清空/浮层隐藏立即收起。
    private func refreshExpansion() {
        guard isVisible, model.isExpansionVisible, let bar = window else {
            hideExpansion(animated: true)
            return
        }
        let screen = NSScreen.screens.first {
            $0.frame.contains(CGPoint(x: bar.frame.midX, y: bar.frame.midY))
        } ?? NSScreen.main
        guard let screen else { return }
        let top = screen.frame.maxY
        let barTL = CGRect(x: bar.frame.minX - screen.frame.minX,
                           y: top - bar.frame.maxY,
                           width: bar.frame.width, height: bar.frame.height)
        let screenTL = CGRect(origin: .zero, size: screen.frame.size)
        let mainHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? screen.frame.height
        let panelTL = model.panel.map { info in
            BarExpansionLayout.panelLocalFrame(axFrame: info.frame,
                                               screenFrame: screen.frame,
                                               mainScreenHeight: mainHeight)
        }
        let layout = BarExpansionLayout.layout(barFrame: barTL, screenFrame: screenTL,
                                               panelFrame: panelTL,
                                               gap: CGFloat(dialogGapOverride ?? OverlayPlacement.dialogGap),
                                               rowCount: model.expansionRows.count,
                                               sectionCount: model.expansionSections.count)
        guard layout.frame.height > 1 else {
            hideExpansion(animated: true)
            return
        }
        let target = CGRect(x: screen.frame.minX + layout.frame.minX,
                            y: top - layout.frame.maxY,
                            width: layout.frame.width, height: layout.frame.height)
        _ = expansionHideGate.begin()
        let expansion = ensureExpansionWindow()
        if expansion.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = OverlayMotion.duration(BarSearchFeedback.panelTransitionDuration,
                                                          reduceMotion: reduceMotion)
                expansion.animator().setFrame(target, display: true)
                expansion.animator().alphaValue = 1
            }
        } else {
            expansion.setFrame(target, display: true)
            expansion.alphaValue = 0
            expansion.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = OverlayMotion.duration(BarSearchFeedback.panelTransitionDuration,
                                                          reduceMotion: reduceMotion)
                expansion.animator().alphaValue = 1
            }
        }
        orderExpansionAboveBar()
        note("expansion show rows=\(model.expansionRows.count) "
            + "direction=\(layout.direction) frame=\(target) visibleRows=\(layout.visibleRows)")
    }

    private func ensureExpansionWindow() -> NonActivatingPanel {
        if let expansionWindow { return expansionWindow }
        let panel = NonActivatingPanel(contentRect: .zero,
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // 跟随横栏当前层级：面板被覆盖时展开面板也要一起被覆盖。
        panel.level = window?.level ?? .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.worksWhenModal = true
        panel.isMovable = false

        let host = ExpansionClickHostView()
        host.wantsLayer = true
        host.layer?.cornerRadius = BarExpansionLayout.cornerRadius
        host.layer?.masksToBounds = true
        host.rowRectsProvider = { [weak self] in self?.model.expansionRowFrames ?? [] }
        host.onRowClick = { [weak self] index in self?.activateExpansionRow(at: index) }
        host.onRowHover = { [weak self] index in
            guard let self, self.model.hoveredExpansionIndex != index else { return }
            // 鼠标第一次进入展开面板时把它重新抬到横栏之上，不等 150ms 轮询。
            let entering = self.model.hoveredExpansionIndex == nil
            self.model.hoveredExpansionIndex = index
            if entering { self.orderExpansionAboveBar() }
        }
        panel.acceptsMouseMovedEvents = true
        let hosting = NSHostingView(rootView: BarExpansionView(model: model))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: host.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        panel.contentView = host
        expansionWindow = panel
        expansionHost = host
        return panel
    }

    private func hideExpansion(animated: Bool) {
        model.hoveredExpansionIndex = nil
        let token = expansionHideGate.begin()
        guard let expansion = expansionWindow, expansion.isVisible else { return }
        guard animated else {
            expansion.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = OverlayMotion.duration(BarSearchFeedback.panelTransitionDuration,
                                                      reduceMotion: reduceMotion)
            expansion.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.expansionHideGate.isCurrent(token) else { return }
                expansion.orderOut(nil)
            }
        })
    }

    private func activateExpansion(_ row: BarResultRow) {
        switch row {
        case .folder(let item):
            if item.isMissing {
                model.showUnavailable(item)
            } else {
                resignOverlayKeyForInput(reactivatePanel: true)
                model.jumpFromClick(item)
            }
        case .file(let item):
            resignOverlayKeyForInput(reactivatePanel: true)
            model.onOpenFile?(item)
        }
    }

    private func activateExpansionRow(at index: Int) {
        let rows = model.expansionRows
        guard rows.indices.contains(index) else { return }
        model.expansionIndex = index
        model.focusedElement = .expansionRow(index)
        // 点击展开行时顺手把二次面板重新抬到横栏之上，不等 150ms 轮询。
        orderExpansionAboveBar()
        note("mouse: expansion row=\(index) name=\(rows[index].name)")
        activateExpansion(rows[index])
    }

    // MARK: - 鼠标

    /// AppKit 层的唯一点击入口（`FirstMouseHostingView.mouseUp`）。
    /// 三种结果都能在日志里区分：没有行命中 / 命中但未处理 / 命中并请求跳转。
    private func handleOverlayClick(at point: CGPoint, clickCount: Int) {
        let rows = model.rowRects
        let hasFeedbackBanner = model.isBarMode
            && BarFeedbackPolicy.resolve(readOnlyMessage: model.readOnlyMessage,
                                         failure: model.failure,
                                         status: model.status,
                                         statusProgress: model.statusProgress,
                                         hasUndo: model.undo != nil) != .none
        let clearEnabled = OverlayChromeHitTesting.shouldEnableClearQuery(
            query: model.query, markedText: model.markedText)
        // 撤销 → 重试 → 复制 → 关闭提示 → 清空过滤 → 齿轮 → 次级菜单 → `+N` 溢出按钮 → 输入区 → 行：
        // 顺序由 Kit 里的纯函数保证，避免命中互相覆盖；反馈横幅显示时屏蔽旧的 `+N` 命中矩形。
        let hit = OverlayChromeHitTesting.hit(
            point: point,
            rows: hasFeedbackBanner ? [] : rows,
            gear: model.gearRect,
            menu: model.isBarMode ? model.barMenuRect : nil,
            undo: model.undo != nil ? model.undoRect : nil,
            input: model.barInputRect,
            retry: model.failure != nil ? model.retryRect : nil,
            copyPath: model.failure?.path != nil ? model.copyPathRect : nil,
            dismissFeedback: model.failure != nil ? model.dismissFeedbackRect : nil,
            clearQuery: clearEnabled ? model.clearQueryRect : nil,
            openSettings: model.readOnlyMessage != nil ? model.readOnlySettingsRect : nil,
            overflow: (model.isBarMode && !hasFeedbackBanner && !model.barOverflowChips.isEmpty) ? model.barOverflowRect : nil)
        switch hit {
        case .overflow:
            note("mouse: click point=\(point) hitBarOverflow=true")
            model.focusedElement = .moreChips
            showOverflowMenu()
            return
        case .menu:
            note("mouse: click point=\(point) hitBarMenu=true")
            model.focusedElement = .overflow
            showBarMenu()
            return
        case .undo:
            note("mouse: click point=\(point) clickCount=\(clickCount) hitUndo=true")
            model.requestUndo()
            return
        case .retry:
            note("mouse: click point=\(point) hitRetry=true")
            model.retry()
            return
        case .copyPath:
            note("mouse: click point=\(point) hitCopyPath=true")
            if let path = model.failure?.path {
                model.onCopyPath?(path)
                showStatus(L10n.t(.overlayCopyPath), isError: false)
            }
            return
        case .dismissFeedback:
            note("mouse: click point=\(point) hitDismissFeedback=true")
            model.dismissFeedback()
            return
        case .clearQuery:
            note("mouse: click point=\(point) hitClearQuery=true")
            imeView?.unmarkText()
            model.markedText = ""
            model.clearQuery()
            return
        case .gear:
            note("mouse: click point=\(point) clickCount=\(clickCount) hitGear=true")
            model.focusedElement = .gear
            model.onOpenSettings?()
            return
        case .input:
            // 点输入区：进入输入态并立即展开二级面板，绝不触发 chip/行跳转。
            note("mouse: click point=\(point) hitInput=true")
            model.focusedElement = .searchField
            model.focusInput()
            captureInputFocusBaseline()
            activateOverlayKeyForInput()
            return
        case .row, .none:
            break
        }
        guard case .row(let id) = hit,
              let item = model.jumpItem(forOverlayID: id) else {
            note("mouse: click point=\(point) clickCount=\(clickCount) hitRow=nil rows=\(rows.count)")
            return
        }
        // 点击 chip 后焦点落到该 chip（点击即落焦），Tab 从这里继续走。
        if model.isBarMode, model.barChips.contains(where: { $0.id == id }) {
            model.focusedElement = .chip(id)
        }
        if model.sessionMode == .panel, let notice = model.readOnlyMessage {
            note("mouse: click ignored (read-only overlay: \(notice)) item=\(item.id)")
            return
        }
        note("mouse: click point=\(point) clickCount=\(clickCount) hitRow=\(item.id) "
            + "path=\(item.path) mode=\(model.clickMode)")
        if item.isMissing {
            model.showUnavailable(item)
            return
        }
        // 单击跳转：从这一下起拖住浮层，确保双击的第二下落在浮层上而不是面板里。
        // 无面板浮层不拖：那一下要马上交给 Finder，遮住 Finder 反而更碍事。
        if model.clickMode == .singleJump, model.sessionMode == .panel {
            clickGuardUntil = CFAbsoluteTimeGetCurrent() + JumpClickCoalescer.defaultWindow
        }
        model.handleClick(item, mode: model.clickMode, clickCount: clickCount)
    }

    /// 无面板浮层居中所属屏幕（略高于正中），不跟随任何面板。
    private func positionGlobally(_ panel: NSPanel) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        let origin = CGPoint(x: visible.midX - Self.size.width / 2,
                             y: visible.midY - Self.size.height / 2 + 30)
        panel.setFrame(CGRect(origin: origin, size: Self.size), display: false)
    }

    /// 无面板浮层：点击浮层外部（左/右键）或切换前台 App（如 ⌘Tab）即关闭。
    private func installOutsideClickMonitor() {
        if outsideClickMonitors.isEmpty {
            let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideIfClickOutside() }
            }
            if let global { outsideClickMonitors.append(global) }
            let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                MainActor.assumeIsolated { self?.hideIfClickOutside() }
                return event
            }
            if let local { outsideClickMonitors.append(local) }
        }
        if appSwitchObserver == nil {
            appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let ownBundle = Bundle.main.bundleIdentifier
                MainActor.assumeIsolated {
                    guard let self, self.isGlobalSession else { return }
                    guard app?.bundleIdentifier != ownBundle else { return }
                    self.hide(reason: "global overlay app switched")
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        for monitor in outsideClickMonitors {
            NSEvent.removeMonitor(monitor)
        }
        outsideClickMonitors.removeAll()
        if let appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver)
            self.appSwitchObserver = nil
        }
    }

    private var focusMonitors: [Any] = []

    /// 点击其他 App 或本 App 其他窗口（如设置页、文件列表）即退出输入态。
    private func installFocusMonitor() {
        guard focusMonitors.isEmpty else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, self.model.inputFocused else { return }
                self.inputFocusBaselineField = nil
                self.resignOverlayKeyForInput(reactivatePanel: false)
                self.model.blurInput()
            }
        }
        if let global { focusMonitors.append(global) }
        let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, self.model.inputFocused else { return }
                if event.window !== self.window && event.window !== self.expansionWindow {
                    self.inputFocusBaselineField = nil
                    self.resignOverlayKeyForInput(reactivatePanel: false)
                    self.model.blurInput()
                }
            }
            return event
        }
        if let local { focusMonitors.append(local) }
    }

    private func removeFocusMonitor() {
        for monitor in focusMonitors {
            NSEvent.removeMonitor(monitor)
        }
        focusMonitors.removeAll()
    }

    private func hideIfClickOutside() {
        guard isGlobalSession, let frame = window?.frame else { return }
        guard !frame.contains(NSEvent.mouseLocation) else { return }
        hide(reason: "global overlay click outside")
    }

    private func position(_ panel: NSPanel, beside axFrame: CGRect) {
        guard axFrame.width > 1 else { return }
        let mainHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let screens = NSScreen.screens.map {
            ScreenGeometry(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        let mode = placementModeOverride ?? AppSettings().overlayPlacementMode
        let gap = CGFloat(dialogGapOverride ?? OverlayPlacement.dialogGap)
        let placement = OverlayPlacement.barFrame(mode: mode, axPanelFrame: axFrame,
                                                  mainScreenHeight: mainHeight,
                                                  screens: screens, gap: gap)
        model.placementMode = mode
        // 先更新渲染模式，再定窗口尺寸：SwiftUI 在下一帧按横栏/侧栏重排。
        model.resolvedPlacement = placement.resolvedMode
        // 移动时不做重绘，内容本身没有变化。
        // 尺寸变化（面板最大化/缩放、bottom↔top 翻转）由同一份 frame 实时跟随。
        panel.setFrame(placement.frame, display: false)
        // 侧栏与横栏共用同一套圆角，避免窗口层和 SwiftUI 层两次裁剪不一致。
        panel.contentView?.layer?.cornerRadius = placement.resolvedMode == .side
            ? BarOverlayVisualStyle.panelCornerRadius : 0
        Diagnostics.shared.log("overlay placement mode=\(mode.rawValue) "
            + "resolved=\(placement.resolvedMode.rawValue) frame=\(placement.frame)")
    }

    // MARK: - 横栏溢出菜单

    /// 非 key 浮层里 SwiftUI Menu 不可靠，统一弹原生 NSMenu。
    func showBarMenu() {
        let context = model.barMenuContext
        let groups = OverlayBarLayout.menuGroups(context: context)
        let menu = NSMenu()
        barMenuTargets = []
        for (index, group) in groups.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for action in group {
                let target = MenuActionTarget { [weak self] in self?.performBarMenu(action) }
                barMenuTargets.append(target)
                let item = NSMenuItem(title: action.title(language: L10n.currentLanguage(),
                                                          context: context),
                                      action: #selector(MenuActionTarget.fire),
                                      keyEquivalent: "")
                item.target = target
                menu.addItem(item)
            }
        }
        popUp(menu)
    }

    /// `+N` 溢出入口：原生 NSMenu 列出被裁切的 chip，不做横向滚动条。
    private func showOverflowMenu() {
        let chips = model.barOverflowChips
        guard !chips.isEmpty else { return }
        let menu = NSMenu()
        barMenuTargets = []
        for chip in chips {
            let target = MenuActionTarget { [weak self] in
                guard let self, let item = self.model.jumpItem(forOverlayID: chip.id) else { return }
                // 原生 NSMenu 无法双击，点选菜单项属于明确动作，直接跳转。
                self.model.jump(item)
            }
            barMenuTargets.append(target)
            let item = NSMenuItem(title: chip.title,
                                  action: #selector(MenuActionTarget.fire),
                                  keyEquivalent: "")
            item.target = target
            item.toolTip = chip.path
            menu.addItem(item)
        }
        popUp(menu)
    }

    private func popUp(_ menu: NSMenu) {
        guard let window, let contentView = window.contentView else { return }
        let point = contentView.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        menu.popUp(positioning: nil, at: point, in: contentView)
        barMenuTargets = []
    }

    private func performBarMenu(_ action: OverlayBarMenuAction) {
        switch action {
        case .settings:
            model.onOpenSettings?()
        case .pinCurrentFolder, .unpinCurrentFolder:
            guard let item = model.currentFolderSuggestion() else { return }
            model.onToggleFavorite?(item)
        case .setCurrentAsDefault:
            guard let item = model.currentFolderSuggestion() else { return }
            model.onSetDefaultForApp?(item)
        case .copyPath:
            guard let path = model.currentFolderPath else { return }
            model.onCopyPath?(path)
        case .closeOverlay:
            hide(reason: "overflow menu")
        }
    }
}

/// NSMenu 的闭包 target：非 key 浮层里统一用 AppKit 菜单。
private final class MenuActionTarget: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func fire() { handler() }
}

/// `--watch-panels` 的浮层驱动：走和正式版相同的 OverlayController，只是数据为空，
/// 用来证明“面板出现 → 浮层可见”这一段真的跑通了，并带出耗时打点。
@MainActor
final class WatchOverlayDriver: OverlayDriver {
    private let controller = OverlayController()

    init() {
        // 与正式版一致：把首次窗口构建成本挪到启动阶段。
        controller.prewarm()
    }

    func showOverlay(for panel: PanelInfo) -> String {
        controller.show(panelInfo: panel, items: [], reason: "watch-panels")
    }

    func updateOverlay(for panel: PanelInfo) -> String {
        controller.updatePosition(for: panel)
        return controller.visibilitySummary()
    }

    func hideOverlay(pid: pid_t) -> String {
        controller.hide(reason: "watch-panels panel closed pid=\(pid)")
        return controller.visibilitySummary()
    }
}
