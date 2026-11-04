import Foundation
import ApplicationServices
import AppKit

/// 一个文本类 AX 元素的快照，用于判断“Go to Folder 表单是否就绪”并打印诊断信息。
public struct AXFieldSnapshot {
    public let token: AnyObject
    public let role: String
    public let subrole: String?
    public let identifier: String?
    public let title: String?
    public let value: String?
    public let valueSettable: Bool
    /// 该控件是否真的持有 AXFocused（写入前必须确认，否则 Return 会落到别处）。
    public let focused: Bool?

    public init(token: AnyObject, role: String, subrole: String?, identifier: String?,
                title: String?, value: String?, valueSettable: Bool, focused: Bool? = nil) {
        self.token = token
        self.role = role
        self.subrole = subrole
        self.identifier = identifier
        self.title = title
        self.value = value
        self.valueSettable = valueSettable
        self.focused = focused
    }

    public var summary: String {
        let shownValue: String
        if let value {
            shownValue = value.count > 80 ? String(value.prefix(80)) + "…" : value
        } else {
            shownValue = "<unreadable>"
        }
        return "role=\(role) subrole=\(subrole ?? "-") id=\(identifier ?? "-") "
            + "title=\(title ?? "-") settable=\(valueSettable) "
            + "focused=\(focused.map { $0 ? "true" : "false" } ?? "-") "
            + "value=\"\(shownValue)\""
    }
}

public protocol DialogAXBridge {
    var isTrusted: Bool { get }
    /// 系统焦点元素；仅当它是文本类控件时返回快照。
    func focusedField() -> AXFieldSnapshot?
    func readValue(_ token: AnyObject) -> String?
    /// 返回 raw AXError.rawValue（0 表示成功）。
    func setValue(_ value: String, token: AnyObject) -> Int32
    /// 返回 raw AXError.rawValue（0 表示成功）。
    func focus(_ token: AnyObject) -> Int32
    /// 尝试对最近的 AXSheet 祖先执行 AXConfirm；不支持时返回 nil。
    func confirm(_ token: AnyObject) -> Int32?
}

public extension DialogAXBridge {
    func confirm(_ token: AnyObject) -> Int32? { nil }
}

public struct AXSystemBridge: DialogAXBridge {
    public init() {}

    public var isTrusted: Bool { Permissions.accessibilityTrusted }

    private static let textRoles: Set<String> = ["AXTextField", "AXComboBox", "AXTextArea"]

    public func focusedField() -> AXFieldSnapshot? {
        let system = AXUIElementCreateSystemWide()
        guard let focused = AXSupport.copyValue(system, kAXFocusedUIElementAttribute as String),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        let role = AXSupport.string(element, kAXRoleAttribute as String) ?? ""
        guard Self.textRoles.contains(role) else { return nil }

        var settable = DarwinBoolean(false)
        AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable)
        return AXFieldSnapshot(element: element, role: role, settable: settable.boolValue)
    }

    public func readValue(_ token: AnyObject) -> String? {
        guard CFGetTypeID(token as CFTypeRef) == AXUIElementGetTypeID() else { return nil }
        return AXSupport.string(token as! AXUIElement, kAXValueAttribute as String)
    }

    public func setValue(_ value: String, token: AnyObject) -> Int32 {
        guard CFGetTypeID(token as CFTypeRef) == AXUIElementGetTypeID() else { return -25201 }
        let element = token as! AXUIElement
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value as CFString).rawValue
    }

    public func focus(_ token: AnyObject) -> Int32 {
        guard CFGetTypeID(token as CFTypeRef) == AXUIElementGetTypeID() else { return -25201 }
        let element = token as! AXUIElement
        return AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue).rawValue
    }

    /// 有的 sheet 不响应 Return，只认 AXConfirm：向上找到最近的 AXSheet 再执行动作。
    public func confirm(_ token: AnyObject) -> Int32? {
        guard CFGetTypeID(token as CFTypeRef) == AXUIElementGetTypeID() else { return nil }
        var element = token as! AXUIElement
        for _ in 0..<8 {
            guard let parent = AXSupport.parent(of: element) else { return nil }
            element = parent
            guard AXSupport.string(element, kAXRoleAttribute as String) == "AXSheet" else { continue }
            guard AXSupport.actionNames(element).contains("AXConfirm") else { return nil }
            return AXUIElementPerformAction(element, "AXConfirm" as CFString).rawValue
        }
        return nil
    }
}

private extension AXFieldSnapshot {
    init(element: AXUIElement, role: String, settable: Bool) {
        let focused = AXSupport.copyValue(element, kAXFocusedAttribute as String) as? Bool
        self.init(token: element,
                  role: role,
                  subrole: AXSupport.string(element, kAXSubroleAttribute as String),
                  identifier: AXSupport.string(element, kAXIdentifierAttribute as String),
                  title: AXSupport.string(element, kAXTitleAttribute as String),
                  value: AXSupport.string(element, kAXValueAttribute as String),
                  valueSettable: settable,
                  focused: focused)
    }
}

public protocol JumpEventPoster {
    var isTrusted: Bool { get }
    var modifiersHeld: Bool { get }
    func pressCommandShiftG() -> Bool
    func pressReturn() -> Bool
    func pressSelectAll() -> Bool
    func pressEsc() -> Bool
    func typeUnicode(_ text: String) -> Bool
}

public struct CGEventPoster: JumpEventPoster {
    /// 合成事件的身份标记：浮层自己的 CGEvent tap 看到这个标记就放行，
    /// 否则我们的 Return/Esc 会被自己的 tap 吞掉（表单永远收不到回车）。
    public static let syntheticMarker: Int64 = 0x47544F46

    public init() {}

    public var isTrusted: Bool { Permissions.postEventTrusted }

    public var modifiersHeld: Bool {
        // 用 CGEventSource 而不是 NSEvent：jump 在后台任务里执行，CG 的查询线程安全。
        let flags = CGEventSource.flagsState(.combinedSessionState)
        return flags.contains(.maskCommand) || flags.contains(.maskShift)
            || flags.contains(.maskAlternate) || flags.contains(.maskControl)
    }

    private func post(_ key: CGKeyCode, flags: CGEventFlags) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            return false
        }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    public func pressCommandShiftG() -> Bool {
        post(5, flags: [.maskCommand, .maskShift])
    }

    public func pressCommandO() -> Bool {
        post(31, flags: [.maskCommand])
    }

    public func pressCommandS() -> Bool {
        post(1, flags: [.maskCommand])
    }

    public func pressReturn() -> Bool {
        post(36, flags: [])
    }

    public func pressEsc() -> Bool {
        post(53, flags: [])
    }

    public func pressSelectAll() -> Bool {
        post(0, flags: [.maskCommand])
    }

    public func typeUnicode(_ text: String) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            var end = min(index + 20, units.count)
            // 不要把代理对拆到两个事件里，否则输入法/面板会丢弃半个字符
            if end < units.count, (0xD800...0xDBFF).contains(units[end - 1]) {
                end -= 1
            }
            if end <= index { end = min(index + 20, units.count) }
            let chunk = Array(units[index..<end])
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                return false
            }
            chunk.withUnsafeBufferPointer { buf in
                down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress!)
                up.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress!)
            }
            down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            index = end
        }
        return true
    }
}

/// 跳转引擎：⌘⇧G → 轮询“表单已就绪且路径字段可读” → AX 写值 → 回读校验 → Return。
/// AX 写不进去或回读不一致时，回退到 Unicode 键入（同样回读校验后才回车）。
public final class DialogJumper {
    private let ax: DialogAXBridge
    private let events: JumpEventPoster
    private let frontmostPID: () -> pid_t?
    private let panelDirectory: (PanelInfo) -> String?
    /// NSSavePanel 的“位置”显示名，用于完整路径读不到时的导航确认。
    private let panelDirectoryLabel: (PanelInfo) -> String?
    private let formPresent: (PanelInfo) -> Bool
    /// 安全输入开启时，合成按键会被系统丢弃，必须在发任何键之前跳过。
    private let secureInputActive: () -> Bool
    /// 新请求到来后旧请求立即作废：在发 Return 前停下，避免两次跳转交错。
    private let shouldAbort: @Sendable () -> Bool
    private let wait: @Sendable (TimeInterval) async -> Void
    private let settings: AppSettings
    private let trace: (@Sendable (String) -> Void)?

    /// 表单等待上限仍约 3s；关闭地址栏时先密集检查，尽量缩短可见时间。
    private static let formPollCount = 40
    private static let fastFormPollCount = 6
    private static let fastFormPollInterval: TimeInterval = 0.015
    private static let formPollInterval: TimeInterval = 0.075
    /// 写入后的回读校验：8 × 50ms。
    private static let verifyPollCount = 8
    private static let verifyPollInterval: TimeInterval = 0.05
    private static let fastValueCommitDelay: TimeInterval = 0.02
    private static let normalValueCommitDelay: TimeInterval = 0.04
    /// Return 之后确认“面板真的换了目录”的上限：12 × 100ms ≈ 1.2s。
    private static let settlePollCount = 12
    private static let settlePollInterval: TimeInterval = 0.1

    /// 本次跳转的时间线起点（日志每行带 `t=+Nms`）。
    private var started: CFAbsoluteTime

    public init(ax: DialogAXBridge = AXSystemBridge(),
                events: JumpEventPoster = CGEventPoster(),
                frontmostPID: @escaping () -> pid_t? = {
                    NSWorkspace.shared.frontmostApplication?.processIdentifier
                },
                panelDirectory: @escaping (PanelInfo) -> String? = {
                    PanelPathReader.currentDirectory(for: $0)?.path
                },
                panelDirectoryLabel: @escaping (PanelInfo) -> String? = {
                    PanelPathReader.directoryLabel(for: $0)
                },
                formPresent: @escaping (PanelInfo) -> Bool = {
                    GoToFolderForm.isPresent(in: $0)
                },
                secureInputActive: @escaping () -> Bool = { SecureInput.isEnabled },
                shouldAbort: @escaping @Sendable () -> Bool = { false },
                wait: @escaping @Sendable (TimeInterval) async -> Void = { seconds in
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                },
                settings: AppSettings = AppSettings(),
                trace: (@Sendable (String) -> Void)? = nil) {
        self.ax = ax
        self.events = events
        self.frontmostPID = frontmostPID
        self.panelDirectory = panelDirectory
        self.panelDirectoryLabel = panelDirectoryLabel
        self.formPresent = formPresent
        self.secureInputActive = secureInputActive
        self.shouldAbort = shouldAbort
        self.wait = wait
        self.settings = settings
        self.trace = trace
        self.started = CFAbsoluteTimeGetCurrent()
    }

    public func jump(to path: String, panel: PanelInfo,
                     shouldAbort once: (@Sendable () -> Bool)? = nil) async -> Result<Void, JumpFailure> {
        let isAborted = once ?? shouldAbort
        started = CFAbsoluteTimeGetCurrent()
        guard ax.isTrusted else { return .failure(.accessibilityNotTrusted) }
        guard events.isTrusted else { return .failure(.postEventNotTrusted) }
        guard frontmostPID() == panel.pid else {
            return .failure(.panelGone)
        }
        // 安全输入开启时合成按键会被系统丢弃，绝不发键，直接交给 UI 提示。
        if secureInputActive() {
            trace?("secure input enabled; skip jump")
            return .failure(.secureInput)
        }
        if let aborted = abortIfSuperseded(isAborted) { return aborted }

        // 1. 等用户松开物理修饰键，避免与合成事件叠加
        var tries = 0
        while events.modifiersHeld && tries < 18 {
            await wait(0.05)
            tries += 1
        }
        if let aborted = abortIfSuperseded(isAborted) { return aborted }

        // 2. 只要面板没有自己的地址栏，就先走侧边栏零表单（完全不弹地址栏）。
        //    白名单已移除：用户自己加进 Finder 侧边栏的目录也必须能被识别。
        if SidebarAttemptPolicy.shouldTrySidebar(jumpShowsAddressBar: settings.jumpShowsAddressBar) {
            let names = SidebarSelector.displayNames(for: path)
            let appKey = panel.bundleID.isEmpty ? panel.appName : panel.bundleID

            /// 侧边栏选中后目录变化是异步的：轮询到命中或超时，避免“刚好慢一点”就误回退表单。
            func waitForPanelDir(maxWaitMs: Int = 400) async -> (hit: Bool, dir: String?) {
                var waited = 0
                var last: String?
                while waited <= maxWaitMs {
                    await wait(0.05)
                    waited += 50
                    if let directory = panelDirectory(panel) {
                        last = directory
                        if PathCanonical.isSame(directory, path) { return (true, directory) }
                    }
                }
                return (false, last)
            }

            // 先查学习缓存：曾经验证过的 label → 目录，同 App 同 label 直接走零表单。
            let learnedLabel = names.first { name in
                guard let learned = SidebarLabelCacheStore.shared.lookup(app: appKey, label: name)
                else { return false }
                return PathCanonical.isSame(learned, path)
            }
            if let learnedLabel {
                let learnedSelection = SidebarSelector.selectRow(matching: [learnedLabel],
                                                                 panel: panel, target: path)
                if learnedSelection.selected {
                    log("sidebar select label=\"\(learnedLabel)\" reason=zeroForm/learned")
                    let reached = await waitForPanelDir()
                    if reached.hit {
                        SidebarLabelCacheStore.shared.learn(app: appKey, label: learnedLabel,
                                                            path: path)
                        log("sidebar jump confirmed target=\"\(path)\" panelDir=\"\(reached.dir ?? "-")\" learned=true")
                        return .success(())
                    }
                    log("sidebar learned label did not reach target readback=\"\(reached.dir ?? "-")\" -> normal path")
                }
            }

            // AX 树可能还没建好：短轮询到行出现（≤400ms），就绪后的失败才回退表单。
            let readiness = await SidebarReadiness.waitForRows(
                read: { SidebarSelector.rowsProbe(panel: panel) },
                sleep: { ms in await wait(Double(ms) / 1000) },
                nowMs: { Int(CFAbsoluteTimeGetCurrent() * 1000) })
            log("sidebar ready wait=\(readiness.waitedMs)ms hit=\(readiness.rowsAvailable)")

            let selection = SidebarSelector.selectRow(matching: names, panel: panel, target: path)
            if selection.selected {
                let candidates = selection.candidates.isEmpty
                    ? [SidebarSelector.Candidate(label: selection.label ?? "", path: nil)]
                    : selection.candidates
                var reachedTarget = false
                for (index, candidate) in candidates.prefix(SidebarCandidateTrial.maxRows).enumerated() {
                    let attempt: SidebarSelector.Selection
                    if index == 0 {
                        attempt = selection
                        log("sidebar select label=\"\(selection.label ?? "-")\" reason=\(selection.reason) names=\(names)")
                    } else {
                        attempt = SidebarSelector.selectCandidate(candidate, panel: panel)
                        guard attempt.selected else {
                            log("sidebar candidate \(index + 1) not selectable label=\"\(candidate.label)\"")
                            continue
                        }
                        log("sidebar candidate \(index + 1)/\(candidates.count) label=\"\(candidate.label)\" reason=\(attempt.reason)")
                    }
                    guard attempt.selected else { continue }
                    let reached = await waitForPanelDir()
                    if reached.hit {
                        if !candidate.label.isEmpty {
                            SidebarLabelCacheStore.shared.learn(app: appKey, label: candidate.label,
                                                                path: path)
                        }
                        log("sidebar jump confirmed target=\"\(path)\" panelDir=\"\(reached.dir ?? "-")\"")
                        reachedTarget = true
                        break
                    }
                    log("sidebar candidate \(index + 1) did not reach target readback=\"\(reached.dir ?? "-")\"")
                }
                if reachedTarget { return .success(()) }
                log("sidebar select did not reach target -> fallback to ⌘⇧G")
            } else {
                log("sidebar skip reason=\(selection.reason) target=\"\(path)\" names=\(names) -> fallback to ⌘⇧G")
            }
        }

        // 3. 快捷键前只记录焦点快照（一次 AX 读取，量小）。
        let baseline = ax.focusedField()
        let baselineSignature = baseline.map(Self.signature(of:))

        guard events.pressCommandShiftG() else { return .failure(.shortcutPostFailed) }
        let keyAge = OverlayInputClock.shared.keyToNowMs().map { " key→shortcut=+\($0)ms" } ?? ""
        log("⌘⇧G issued\(keyAge) baseline=\(baseline?.summary ?? "<no focused text field>")")
        if let aborted = abortIfSuperseded(isAborted) { return aborted }

        // “跳转前目录 / Save 的 where 标签”单次读取实测 300ms+，且只用于日志与失败诊断。
        // 它的取值在按 Return 前已经固定，这里省略这次读取，把表单可见时间压到最短。
        let directoryBefore: String? = nil

        // 4. 状态驱动：轮询到“焦点是 Go to Folder 的路径字段、元素连续两次保持同一签名、值可读”
        //    才认为表单就绪。AXUIElement 的指针身份不可靠，用签名判断是同一个控件。
        var candidate: AXFieldSnapshot?
        var lastSignature: String?
        var stableCount = 0
        var lastSeen: AXFieldSnapshot?

        for poll in 0..<Self.formPollCount {
            let pollInterval = !settings.jumpShowsAddressBar && poll < Self.fastFormPollCount
                ? Self.fastFormPollInterval : Self.formPollInterval
            await wait(pollInterval)
            if let aborted = abortIfSuperseded(isAborted) { return aborted }
            guard let field = ax.focusedField() else {
                lastSignature = nil
                stableCount = 0
                continue
            }
            lastSeen = field
            // 搜索框也可能有焦点；只接受路径字段（identifier=PathTextField 或值像绝对路径）。
            let looksLikePathField = field.identifier == "PathTextField"
                || (field.value?.hasPrefix("/") == true)
            guard looksLikePathField else {
                lastSignature = nil
                stableCount = 0
                continue
            }
            let signature = Self.signature(of: field)
            // 焦点还停在按键前的控件上：表单还没接管焦点，不能往里写。
            if let baselineSignature, signature == baselineSignature {
                lastSignature = nil
                stableCount = 0
                continue
            }
            if let lastSignature, signature == lastSignature {
                stableCount += 1
            } else {
                lastSignature = signature
                stableCount = 0
            }
            log("poll[\(poll)] stable=\(stableCount) \(field.summary)")
            // 系统给出精确路径字段且它已持有焦点时，单次 AX 样本足以安全写入。
            let focusedPathField = field.identifier == "PathTextField" && field.focused == true
            if !settings.jumpShowsAddressBar, focusedPathField, field.value != nil {
                candidate = field
                break
            }
            // 连续两次看到同一控件，且 AXValue 可读 → 表单已完成布局、字段可写
            if stableCount >= 1, field.value != nil {
                candidate = field
                break
            }
        }

        guard let target = candidate else {
            let detail = lastSeen?.summary ?? "未观察到任何文本焦点（Go to Folder 路径字段未出现）"
            log("go-to-folder form not ready: \(detail)")
            return .failure(.goToFolderFormNotFound(field: detail))
        }
        log("form ready field=[\(target.summary)]")
        if let aborted = abortIfSuperseded(isAborted) { return aborted }
        if target.focused != true {
            // 只写 value 但焦点不在字段上时，Return 会落到面板的默认按钮，表单不会关。
            let code = ax.focus(target.token)
            log("field not focused -> AXFocused set \(code) \(AXErrorNames.name(code))")
        }

        // 4. 优先 AX 写值；写完必须回读确认，否则视为失败
        var axWrite: (code: Int32, observed: String?)?
        if target.valueSettable {
            let code = ax.setValue(path, token: target.token)
            let observed = await waitForValue(path, token: target.token)
            axWrite = (code, observed)
            log("AXSetValue -> \(code) \(AXErrorNames.name(code)) field=[\(target.summary)] "
                + "readback=\"\(observed ?? "<unreadable>")\"")
            // 逐字比对，日志里不留省略号：定位“code=0 但值没进去”的假成功。
            log("compareAXWrite target=\"\(path)\" readback=\"\(observed ?? "<unreadable>")\" "
                + "equal=\(observed == path)")
            if code == 0, observed == path {
                // 值已回读确认落进控件；关闭地址栏时只留一个很短的编辑事件窗口。
                let commitDelay = settings.jumpShowsAddressBar
                    ? Self.normalValueCommitDelay : Self.fastValueCommitDelay
                await wait(commitDelay)
                if let aborted = abortIfSuperseded(isAborted) { return aborted }
                guard events.pressReturn() else { return .failure(.returnKeyFailed) }
                log("Return issued (after AX value)")
                return await confirmNavigation(path: path, panel: panel, field: target,
                                               directoryBefore: directoryBefore, isAborted: isAborted)
            }
            if code == 0 {
                log("AXSetValue reported success but readback mismatch -> treat as FAIL, use typing fallback")
            }
        } else {
            log("field is not AXValue-settable, skip AX write: \(target.summary)")
        }

        // 5. Unicode 键入回退（同样先校验回读，再回车）
        let fallback = await fallbackTyping(path: path, panel: panel, target: target,
                                            axWrite: axWrite, directoryBefore: directoryBefore,
                                            isAborted: isAborted)
        return fallback
    }

    /// Return 之后以“面板真实目录”为准判定成败，并给表单残留补一次终止动作。
    /// 只有「panelDir == target 且表单已关闭」才算成功；表单残留一律判失败，避免假成功。
    private func confirmNavigation(path: String, panel: PanelInfo, field: AXFieldSnapshot,
                                   directoryBefore: String?,
                                   isAborted: @Sendable () -> Bool) async -> Result<Void, JumpFailure> {
        let targetBase = (path as NSString).lastPathComponent
        let afterReturn = panelDirectory(panel)
        let labelAfterReturn = panelDirectoryLabel(panel)
        log("panelDir before=\"\(directoryBefore ?? "<unreadable>")\" "
            + "afterReturn=\"\(afterReturn ?? "<unreadable>")\" "
            + "saveWhereAfterReturn=\"\(labelAfterReturn ?? "-")\"")
        var lastDir: String?
        var lastLabel: String?
        var lastForm = false
        for poll in 0..<Self.settlePollCount {
            await wait(Self.settlePollInterval)
            if let aborted = abortIfSuperseded(isAborted) { return aborted }
            let directory = panelDirectory(panel)
            let label = panelDirectoryLabel(panel)
            let form = formPresent(panel)
            lastDir = directory
            lastLabel = label
            lastForm = form
            let matches = directory.map { PathKey.normalize($0) == PathKey.normalize(path) } ?? false
            // Save 面板拿不到完整路径，只能拿“位置”显示名；同名即认为目录已切换。
            let labelMatches = panel.kind == .save && label != nil && label == targetBase
            // 逐字打印参与比较的两个值，不再用省略号，便于核对 B/A 不会看错。
            log("verify[\(poll)] compare target=\"\(path)\" "
                + "panelDirBefore=\"\(directoryBefore ?? "<unreadable>")\" "
                + "panelDirAfter=\"\(directory ?? "<unreadable>")\" equal=\(matches) "
                + "saveWhere=\"\(label ?? "-")\" labelEqual=\(labelMatches) form=\(form)")
            guard matches || labelMatches else { continue }

            if form {
                // 导航成功但表单未关：补一次终止动作。不要用 Esc，否则可能把目录退回去。
                log("navigation ok but form still present -> terminate")
                if !events.pressReturn() { log("terminate Return post failed") }
                await wait(0.2)
                var stillForm = formPresent(panel)
                if stillForm, let code = ax.confirm(field.token) {
                    log("AXConfirm -> \(code) \(AXErrorNames.name(code))")
                    await wait(0.25)
                    stillForm = formPresent(panel)
                }
                let dirAfterTerminate = panelDirectory(panel)
                let labelAfterTerminate = panelDirectoryLabel(panel)
                log("form after terminate=\(stillForm) panelDir=\"\(dirAfterTerminate ?? "<unreadable>")\" "
                    + "saveWhere=\"\(labelAfterTerminate ?? "-")\"")
                // 终止动作不能把目录退回去；若退回，继续轮询而不是报成功。
                let stillMatches = dirAfterTerminate.map {
                    PathKey.normalize($0) == PathKey.normalize(path)
                } ?? (panel.kind == .save && labelAfterTerminate == targetBase)
                guard stillMatches else {
                    log("terminate moved panelDir away from target -> keep polling")
                    continue
                }
                guard !stillForm else {
                    let detail = "panelDir 已到 \"\(path)\" 但 Go to Folder 表单仍在；"
                        + "before=\"\(directoryBefore ?? "<unreadable>")\""
                    log("jump not confirmed: \(detail)")
                    return .failure(.jumpNotConfirmed(detail: detail))
                }
            }
            if matches {
                let after = panelDirectory(panel) ?? "<unreadable>"
                log("jump confirmed target=\"\(path)\" panelDir=\"\(after)\" form=\(formPresent(panel))")
            } else {
                let label = panelDirectoryLabel(panel) ?? "<unreadable>"
                log("jump confirmed via saveWhere target=\"\(path)\" "
                    + "targetBase=\"\(targetBase)\" saveWhere=\"\(label)\" form=\(formPresent(panel))")
            }
            return .success(())
        }
        let detail = "panelDir=\"\(lastDir ?? "<unreadable>")\" saveWhere=\"\(lastLabel ?? "-")\" "
            + "期望=\"\(path)\" before=\"\(directoryBefore ?? "<unreadable>")\" form=\(lastForm)"
        log("jump not confirmed: \(detail)")
        return .failure(.jumpNotConfirmed(detail: detail))
    }

    private func fallbackTyping(path: String, panel: PanelInfo, target: AXFieldSnapshot,
                                axWrite: (code: Int32, observed: String?)?,
                                directoryBefore: String?,
                                isAborted: @Sendable () -> Bool) async -> Result<Void, JumpFailure> {
        if let aborted = abortIfSuperseded(isAborted) { return aborted }
        let focusCode = ax.focus(target.token)
        if focusCode != 0 {
            log("AXFocused set -> \(focusCode) \(AXErrorNames.name(focusCode))（继续尝试键入）")
        }
        _ = events.pressSelectAll()
        await wait(0.05)
        guard events.typeUnicode(path) else {
            return .failure(.fallbackTypingFailed(detail: "CGEvent Unicode 键入失败；\(axWriteDetail(axWrite, target))"))
        }
        let observed = await waitForValue(path, token: target.token)
        log("Unicode fallback typed, readback=\"\(observed ?? "<unreadable>")\" "
            + "field=[\(target.summary)]")
        log("compareTypedValue target=\"\(path)\" readback=\"\(observed ?? "<unreadable>")\" "
            + "equal=\(observed == path)")
        guard observed == path else {
            return .failure(.fallbackTypingFailed(
                detail: "键入后回读不一致（读到 \(observed.map { "\"\($0)\"" } ?? "<unreadable>")）；"
                    + axWriteDetail(axWrite, target)))
        }
        await wait(0.04)
        if let aborted = abortIfSuperseded(isAborted) { return aborted }
        guard events.pressReturn() else { return .failure(.returnKeyFailed) }
        log("Return issued (after Unicode typing)")
        return await confirmNavigation(path: path, panel: panel, field: target,
                                       directoryBefore: directoryBefore, isAborted: isAborted)
    }

    /// 轮询回读，直到值等于期望值（或超时）。
    private func waitForValue(_ expected: String, token: AnyObject) async -> String? {
        var observed = ax.readValue(token)
        for _ in 0..<Self.verifyPollCount {
            if observed == expected { return observed }
            await wait(Self.verifyPollInterval)
            observed = ax.readValue(token)
        }
        return observed
    }

    private func axWriteDetail(_ axWrite: (code: Int32, observed: String?)?,
                               _ target: AXFieldSnapshot) -> String {
        guard let axWrite else { return "未尝试 AX 写值（字段不可写）；元素 [\(target.summary)]" }
        return "AXSetValue=\(axWrite.code) \(AXErrorNames.name(axWrite.code))；元素 [\(target.summary)]"
    }

    /// 新请求已取代本次请求：停在这里，绝不按 Return（避免两个请求交错改面板）。
    private func abortIfSuperseded(_ isAborted: @Sendable () -> Bool) -> Result<Void, JumpFailure>? {
        guard isAborted() else { return nil }
        log("jump aborted: superseded by a newer request")
        return .failure(.cancelled)
    }

    private func log(_ message: String) {
        let elapsed = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
        let line = "t=+\(elapsed)ms \(message)"
        Diagnostics.shared.log(line)
        trace?(line)
    }

    /// 同一控件的稳定签名：AXUIElement 的 Swift 包装每次都是新对象，不能用 `===`。
    private static func signature(of field: AXFieldSnapshot) -> String {
        var frame = ""
        if CFGetTypeID(field.token as CFTypeRef) == AXUIElementGetTypeID(),
           let rect = AXSupport.frame(of: field.token as! AXUIElement) {
            frame = "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
        }
        return "\(field.role)|\(field.subrole ?? "")|\(field.identifier ?? "")|"
            + "\(field.title ?? "")|\(frame)"
    }
}

public enum AXErrorNames {
    public static func name(_ code: Int32) -> String {
        switch code {
        case 0: return "success"
        case -25200: return "kAXErrorFailure"
        case -25201: return "kAXErrorIllegalArgument"
        case -25202: return "kAXErrorInvalidUIElement"
        case -25203: return "kAXErrorInvalidUIElementObserver"
        case -25204: return "kAXErrorCannotComplete"
        case -25205: return "kAXErrorAttributeUnsupported"
        case -25206: return "kAXErrorActionUnsupported"
        case -25207: return "kAXErrorNotificationUnsupported"
        case -25208: return "kAXErrorNotImplemented"
        case -25209: return "kAXErrorNotificationAlreadyRegistered"
        case -25210: return "kAXErrorNotificationNotRegistered"
        case -25211: return "kAXErrorAPIDisabled"
        case -25212: return "kAXErrorNoValue"
        case -25213: return "kAXErrorParameterizedAttributeUnsupported"
        default: return "unknownAXError"
        }
    }
}
