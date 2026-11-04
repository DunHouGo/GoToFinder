import Foundation

/// 热键生效路径。同一组合只允许一条路径生效，避免 Carbon + 监听双触发。
public enum HotkeyMechanism: String, Equatable, Sendable {
    case carbon
    case eventMonitor
    case none

    public var isActive: Bool { self != .none }
}

/// Carbon 热键身份：signature 固定，id 区分不同热键。相同 signature + 相同 id 会互相覆盖。
public struct HotkeyIdentity: Equatable, Hashable, Sendable {
    /// 'GTOF'
    public static let defaultSignature: UInt32 = 0x47544F46

    public let signature: UInt32
    public let id: UInt32

    public init(id: UInt32, signature: UInt32 = HotkeyIdentity.defaultSignature) {
        self.signature = signature
        self.id = id
    }
}

public enum HotkeyRegistrationPolicy {
    /// `RegisterEventHotKey` 返回该值表示组合已被其他应用注册。
    public static let eventHotKeyExistsErr: Int32 = -9868

    /// 只有寄存器与事件处理器都成功才走 Carbon；否则一律转事件监听，不能静默失效。
    public static func mechanism(handlerStatus: Int32, registerStatus: Int32) -> HotkeyMechanism {
        registerStatus == 0 && handlerStatus == 0 ? .carbon : .eventMonitor
    }

    /// 设置页 / 日志用的可读原因；未知码原样给出。
    public static func osStatusReason(_ status: Int32) -> String {
        switch status {
        case 0: return "noErr"
        case eventHotKeyExistsErr: return "eventHotKeyExistsErr（该组合已被其他应用占用/注册）"
        case -9878: return "eventHandlerAlreadyInstalledErr（事件处理器重复安装）"
        case -50: return "paramErr（参数不合法）"
        case -10810: return "eventInternalErr（系统事件队列异常）"
        default: return "OSStatus \(status)"
        }
    }

    /// 设置变更必须注销后重新注册；同一个预设不重复折腾。
    public static func shouldReRegister(currentPreset: String?, desiredPreset: String) -> Bool {
        currentPreset != desiredPreset
    }

    public static func identitiesAreUnique(_ identities: [HotkeyIdentity]) -> Bool {
        duplicateIdentityIndex(identities) == nil
    }

    public static func duplicateIdentityIndex(_ identities: [HotkeyIdentity]) -> Int? {
        var seen: Set<String> = []
        for (index, identity) in identities.enumerated() {
            let key = "\(identity.signature)-\(identity.id)"
            if seen.contains(key) { return index }
            seen.insert(key)
        }
        return nil
    }
}

/// 双实例保护：第二个实例注册必然失败且会静默抢注，直接拒绝启动。
public enum SingleInstancePolicy {
    public static func shouldTerminateSecondInstance(ownBundleID: String?,
                                                    otherRunningBundleIDs: [String]) -> Bool {
        guard let ownBundleID, !ownBundleID.isEmpty else { return false }
        return otherRunningBundleIDs.contains(ownBundleID)
    }
}

/// 与 Carbon 无关的修饰键集合，事件监听与预设共用，便于纯逻辑测试。
public struct HotkeyModifierSet: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let option = HotkeyModifierSet(rawValue: 1 << 0)
    public static let control = HotkeyModifierSet(rawValue: 1 << 1)
    public static let shift = HotkeyModifierSet(rawValue: 1 << 2)
    public static let command = HotkeyModifierSet(rawValue: 1 << 3)

    /// Carbon 旧常量：cmd=256, shift=512, option=2048, control=4096。
    public var carbonValue: UInt32 {
        var value: UInt32 = 0
        if contains(.command) { value += 256 }
        if contains(.shift) { value += 512 }
        if contains(.option) { value += 2048 }
        if contains(.control) { value += 4096 }
        return value
    }
}

public enum HotkeyEventMatch {
    /// 事件监听兜底只匹配「键位 + 精确修饰键」，避免 ⌥⇧G 误触发 ⌥G。
    public static func matches(keyCode: UInt16, modifiers: HotkeyModifierSet,
                               expectedKeyCode: UInt32, required: HotkeyModifierSet) -> Bool {
        UInt32(keyCode) == expectedKeyCode && modifiers == required
    }
}

/// 无面板浮层热键按下后的动作决策。残留会话（浮层已被点外关闭）必须能再次打开。
public enum GlobalOverlayToggle {
    public enum Action: String, Equatable, Sendable {
        case open
        case close
        case ignored
    }

    public static func decide(isOverlayVisible: Bool,
                              overlayMode: OverlaySessionMode?,
                              sessionActive: OverlaySessionState.Session?) -> Action {
        if isOverlayVisible {
            guard let overlayMode else { return .ignored }
            return overlayMode == .global ? .close : .ignored
        }
        if sessionActive == .panel { return .ignored }
        return .open
    }
}
