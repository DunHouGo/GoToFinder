import Carbon
import GoToFinderKit

/// 全局热键：Carbon `RegisterEventHotKey`。不依赖辅助功能授权，系统级生效。
/// 只在主线程注册/注销。
///
/// 多个实例共用应用事件目标：回调必须核对 `EventHotKeyID`，否则按 ⌥Space 会同时
/// 触发无面板浮层（两个 handler 都收到事件）。`id` 区分不同热键。
final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?
    private let signatureValue = OSType(0x47544F46) // 'GTOF'
    private let identifier: EventHotKeyID
    private let label: String

    private(set) var registered: QuickSearchHotkey?
    private(set) var registeredOverlay: GlobalOverlayHotkey?
    private(set) var status = HotKeyRegistrationStatus()

    init(id: UInt32, label: String) {
        self.identifier = EventHotKeyID(signature: signatureValue, id: id)
        self.label = label
    }

    func register(_ preset: QuickSearchHotkey, action: @escaping () -> Void) {
        register(keyCode: preset.keyCode, carbonModifiers: preset.carbonModifiers,
                 display: preset.displayName, preset: preset, overlayPreset: nil, action: action)
    }

    func register(_ preset: GlobalOverlayHotkey, action: @escaping () -> Void) {
        register(keyCode: preset.keyCode, carbonModifiers: preset.carbonModifiers,
                 display: preset.displayName, preset: nil, overlayPreset: preset, action: action)
    }

    private func register(keyCode: UInt32, carbonModifiers: UInt32, display: String,
                          preset: QuickSearchHotkey?, overlayPreset: GlobalOverlayHotkey?,
                          action: @escaping () -> Void) {
        unregister()
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData, let event else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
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
            guard readStatus == noErr,
                  eventID.signature == hotKey.signatureValue,
                  eventID.id == hotKey.identifier.id else { return noErr }
            hotKey.action?()
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)

        let registerStatus = RegisterEventHotKey(keyCode, carbonModifiers, identifier,
                                                 GetApplicationEventTarget(), 0, &hotKeyRef)
        if registerStatus == noErr {
            registered = preset
            registeredOverlay = overlayPreset
        }
        status = HotKeyRegistrationStatus(handlerStatus: installStatus,
                                          registerStatus: registerStatus)
        Diagnostics.shared.log("\(label) hotkey \(display) \(status.summary)")
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        registered = nil
        registeredOverlay = nil
        action = nil
    }

    deinit { unregister() }
}
