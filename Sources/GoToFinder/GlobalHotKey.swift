import AppKit
import Carbon
import GoToFinderKit

/// 应用内唯一的 Carbon 热键事件处理器。
///
/// 关键教训：不能每个热键各自 `InstallEventHandler`。实测（见 `--probe-hotkeys`）后安装的
/// 处理器会顶掉前一个，表现为“只有最后注册的热键会响”，其余全部静默失效。
/// 因此这里只装一次处理器，再按 `EventHotKeyID`（signature + id）路由。
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var handlerRef: EventHandlerRef?
    private var routes: [HotkeyIdentity: () -> Void] = [:]
    private(set) var installStatus: Int32 = -1

    private init() {}

    func installIfNeeded() {
        guard handlerRef == nil else {
            installStatus = 0
            return
        }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return noErr }
            var eventID = EventHotKeyID()
            let readStatus = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &eventID
            )
            guard readStatus == noErr else { return noErr }
            let identity = HotkeyIdentity(id: eventID.id, signature: eventID.signature)
            // Carbon 应用目标回调在主线程；热键路由本身必须留在主线程。
            MainActor.assumeIsolated {
                HotKeyCenter.shared.dispatch(identity)
            }
            return noErr
        }, 1, &eventType, nil, &handlerRef)
        if installStatus != 0, let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    func add(_ identity: HotkeyIdentity, action: @escaping () -> Void) {
        routes[identity] = action
    }

    func remove(_ identity: HotkeyIdentity) {
        routes.removeValue(forKey: identity)
    }

    fileprivate func dispatch(_ identity: HotkeyIdentity) {
        routes[identity]?()
    }
}

/// 任意组合的注册参数（诊断探针用；正式入口仍走两个强类型预设）。
struct HotkeySpec {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let modifiers: HotkeyModifierSet
    let displayName: String
}

/// 全局热键：优先 Carbon `RegisterEventHotKey`；注册失败或被占用时自动降级到
/// `NSEvent.addGlobalMonitorForEvents`（我们本来就有辅助功能授权）。
/// 同一热键只允许一条路径生效，由 `mechanism` 标记保证，不会双触发。
/// 只在主线程注册/注销。
@MainActor
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventMonitor: Any?
    private var action: (() -> Void)?
    private let identity: HotkeyIdentity
    private let label: String

    private(set) var registered: QuickSearchHotkey?
    private(set) var registeredOverlay: GlobalOverlayHotkey?
    private(set) var status = HotKeyRegistrationStatus()
    /// 当前实际生效的路径：carbon / eventMonitor / none。
    private(set) var mechanism: HotkeyMechanism = .none

    init(id: UInt32, label: String, signature: UInt32 = HotkeyIdentity.defaultSignature) {
        self.identity = HotkeyIdentity(id: id, signature: signature)
        self.label = label
    }

    func register(_ preset: QuickSearchHotkey, action: @escaping () -> Void) {
        register(keyCode: preset.keyCode, carbonModifiers: preset.carbonModifiers,
                 modifiers: preset.requiredModifiers,
                 display: preset.displayName, preset: preset, overlayPreset: nil, action: action)
    }

    func register(_ preset: GlobalOverlayHotkey, action: @escaping () -> Void) {
        register(keyCode: preset.keyCode, carbonModifiers: preset.carbonModifiers,
                 modifiers: preset.requiredModifiers,
                 display: preset.displayName, preset: nil, overlayPreset: preset, action: action)
    }

    /// 诊断探针入口：任意组合。
    func register(_ spec: HotkeySpec, action: @escaping () -> Void) {
        register(keyCode: spec.keyCode, carbonModifiers: spec.carbonModifiers,
                 modifiers: spec.modifiers, display: spec.displayName,
                 preset: nil, overlayPreset: nil, action: action)
    }

    private func register(keyCode: UInt32, carbonModifiers: UInt32, modifiers: HotkeyModifierSet,
                          display: String, preset: QuickSearchHotkey?,
                          overlayPreset: GlobalOverlayHotkey?, action: @escaping () -> Void) {
        unregister()
        self.action = action

        let center = HotKeyCenter.shared
        center.installIfNeeded()
        center.add(identity) { [weak self] in self?.fire() }

        let eventID = EventHotKeyID(signature: OSType(identity.signature), id: identity.id)
        let registerStatus = RegisterEventHotKey(keyCode, carbonModifiers, eventID,
                                                 GetApplicationEventTarget(), 0, &hotKeyRef)
        let resolved = HotkeyRegistrationPolicy.mechanism(handlerStatus: center.installStatus,
                                                          registerStatus: registerStatus)
        status = HotKeyRegistrationStatus(handlerStatus: center.installStatus,
                                          registerStatus: registerStatus)
        registered = preset
        registeredOverlay = overlayPreset

        switch resolved {
        case .carbon:
            mechanism = .carbon
        case .eventMonitor, .none:
            // 注册失败不能让热键静默失效：换一条可靠的监听路径，并在日志里写明原因。
            if let hotKeyRef {
                UnregisterEventHotKey(hotKeyRef)
                self.hotKeyRef = nil
            }
            center.remove(identity)
            installEventMonitor(keyCode: keyCode, modifiers: modifiers)
        }

        let detail = "\(label) hotkey \(display) \(status.summary) "
            + "identity=\(identifierText) mechanism=\(mechanism.rawValue)"
        if mechanism == .carbon {
            Diagnostics.shared.log(detail)
        } else {
            Diagnostics.shared.error(detail
                + " reason=\(HotkeyRegistrationPolicy.osStatusReason(registerStatus)) "
                + "-> fallback=event monitor")
        }
    }

    private var identifierText: String { "\(identity.signature)-\(identity.id)" }

    /// 二级路径：Carbon 失败/被占用时用全局监听。只匹配精确键位与修饰键，
    /// 与 Carbon 互斥（carbon 成功时不会安装）。
    private func installEventMonitor(keyCode: UInt32, modifiers: HotkeyModifierSet) {
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return }
            guard event.keyCode == UInt16(keyCode) else { return }
            let flags = HotkeyModifierSet.from(nsFlags: event.modifierFlags)
            guard HotkeyEventMatch.matches(keyCode: event.keyCode, modifiers: flags,
                                           expectedKeyCode: keyCode, required: modifiers) else {
                return
            }
            self.fire()
        }
        mechanism = eventMonitor == nil ? .none : .eventMonitor
        if eventMonitor == nil {
            Diagnostics.shared.error("\(label) hotkey fallback monitor unavailable "
                + "(ax=\(Permissions.accessibilityTrusted))")
        }
    }

    /// 唯一触发口：日志里能确认“到底有没有被打到”。
    private func fire() {
        Diagnostics.shared.log("\(label) hotkey fired mechanism=\(mechanism.rawValue)")
        action?()
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        HotKeyCenter.shared.remove(identity)
        hotKeyRef = nil
        eventMonitor = nil
        registered = nil
        registeredOverlay = nil
        mechanism = .none
        action = nil
    }
}

extension HotkeyModifierSet {
    static func from(nsFlags: NSEvent.ModifierFlags) -> HotkeyModifierSet {
        var set: HotkeyModifierSet = []
        if nsFlags.contains(.option) { set.insert(.option) }
        if nsFlags.contains(.control) { set.insert(.control) }
        if nsFlags.contains(.shift) { set.insert(.shift) }
        if nsFlags.contains(.command) { set.insert(.command) }
        return set
    }
}
