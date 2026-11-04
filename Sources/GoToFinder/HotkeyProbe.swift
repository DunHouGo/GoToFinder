import AppKit
import ApplicationServices
import GoToFinderKit

/// `--probe-hotkeys`：在本进程真实注册热键，再用 CGEvent 从会话层合成按键
///（marker=0，不带 syntheticMarker），打印注册码、实际生效路径、handler 是否被打到与耗时，
/// 同时验证 NSEvent 全局监听这条兜底路径是否能看到同一个按键。
/// 退出码 0 表示两条正式热键（⌥G / ⌥Space）都能被打到；非 0 表示至少一条没通。
@MainActor
enum HotkeyProbe {
    private static let outputPath = "/tmp/gotofinder-probe-hotkeys.txt"
    private static var lines: [String] = []
    private static var keepAlive: [GlobalHotKey] = []
    private static var monitor: Any?
    private static var hitAt: [String: Double] = [:]
    private static var monitorHitAt: [String: Double] = [:]
    private static var postedAt: [String: Double] = [:]

    private struct Candidate {
        let key: String
        let display: String
        let id: UInt32
        let signature: UInt32
        let spec: HotkeySpec
    }

    /// `--post-hotkeys`：本进程不注册热键，只从外部进程合成 ⌥G / ⌥Space，
    /// 用真实运行的实例日志确认 handler 有没有被打到。
    static func postOnly() {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        print("post-hotkeys start pid=\(getpid()) permissions: postEvent=\(Permissions.postEventTrusted)")
        let steps: [(Double, String, UInt32)] = [
            (0.8, "⌥Space", 49),
            (1.8, "⌥G", 5),
        ]
        for (delay, name, keyCode) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let source = CGEventSource(stateID: .hidSystemState)
                let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true)
                down?.flags = .maskAlternate
                let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false)
                up?.flags = .maskAlternate
                down?.post(tap: .cghidEventTap)
                up?.post(tap: .cghidEventTap)
                print("post-hotkeys posted \(name) keyCode=\(keyCode)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { exit(0) }
        application.run()
    }

    private static let candidates: [Candidate] = [
        Candidate(key: "overlay", display: "⌥G", id: 2, signature: HotkeyIdentity.defaultSignature,
                  spec: HotkeySpec(keyCode: 5, carbonModifiers: HotkeyModifierSet.option.carbonValue,
                                   modifiers: .option, displayName: "⌥G")),
        Candidate(key: "quick", display: "⌥Space", id: 1, signature: HotkeyIdentity.defaultSignature,
                  spec: HotkeySpec(keyCode: 49, carbonModifiers: HotkeyModifierSet.option.carbonValue,
                                   modifiers: .option, displayName: "⌥Space")),
        Candidate(key: "optionF", display: "⌥F", id: 5, signature: 0x47540005,
                  spec: HotkeySpec(keyCode: 3, carbonModifiers: HotkeyModifierSet.option.carbonValue,
                                   modifiers: .option, displayName: "⌥F")),
        Candidate(key: "controlG", display: "⌃G", id: 6, signature: 0x47540006,
                  spec: HotkeySpec(keyCode: 5, carbonModifiers: HotkeyModifierSet.control.carbonValue,
                                   modifiers: .control, displayName: "⌃G")),
        Candidate(key: "optionShiftSpace", display: "⌥⇧Space", id: 4, signature: 0x47540004,
                  spec: HotkeySpec(keyCode: 49,
                                   carbonModifiers: HotkeyModifierSet([.option, .shift]).carbonValue,
                                   modifiers: [.option, .shift], displayName: "⌥⇧Space")),
    ]

    static func run() {
        try? "".write(toFile: outputPath, atomically: true, encoding: .utf8)

        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)

        emit("probe-hotkeys start pid=\(getpid())")
        emit("permissions: ax=\(Permissions.accessibilityTrusted) "
            + "postEvent=\(Permissions.postEventTrusted) "
            + "preflightPostEvent=\(CGPreflightPostEventAccess())")
        emit("identities unique=\(HotkeyRegistrationPolicy.identitiesAreUnique(candidates.map { HotkeyIdentity(id: $0.id) }))")

        for candidate in candidates {
            let hotKey = GlobalHotKey(id: candidate.id, label: "probe \(candidate.display)",
                                      signature: candidate.signature)
            keepAlive.append(hotKey)
            hotKey.register(candidate.spec) { hitAt[candidate.key] = CFAbsoluteTimeGetCurrent() }
            emit("register \(candidate.display) signature=\(candidate.signature) id=\(candidate.id) "
                + "\(hotKey.status.summary) "
                + "mechanism=\(hotKey.mechanism.rawValue) "
                + "reason=\(HotkeyRegistrationPolicy.osStatusReason(hotKey.status.registerStatus))")
        }

        // 兜底路径验证：Carbon 没打到时，全局监听能不能看到 ⌥Space？
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { event in
            let flags = HotkeyModifierSet.from(nsFlags: event.modifierFlags)
            guard HotkeyEventMatch.matches(keyCode: event.keyCode, modifiers: flags,
                                           expectedKeyCode: 49, required: .option) else { return }
            monitorHitAt["quick"] = CFAbsoluteTimeGetCurrent()
        }
        emit("monitor installed=\(monitor != nil) target=⌥Space")

        for (index, candidate) in candidates.enumerated() {
            let base = 1.0 + Double(index) * 1.2
            DispatchQueue.main.asyncAfter(deadline: .now() + base) {
                post(key: candidate.key, keyCode: candidate.spec.keyCode,
                     flags: flags(for: candidate.spec.modifiers))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + base + 0.7) {
                emitResult(candidate)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 + Double(candidates.count) * 1.2) {
            finish()
        }

        application.run()
    }

    private static func flags(for modifiers: HotkeyModifierSet) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    private static func post(key: String, keyCode: UInt32, flags: CGEventFlags) {
        postedAt[key] = CFAbsoluteTimeGetCurrent()
        emit("post \(key) keyCode=\(keyCode) flags=\(flags.rawValue)")
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true)
        down?.flags = flags
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false)
        up?.flags = flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    private static func emitResult(_ candidate: Candidate) {
        let hit = hitAt[candidate.key] != nil
        let monitorHit = monitorHitAt[candidate.key] != nil
        let elapsed: String
        if let posted = postedAt[candidate.key], let fired = hitAt[candidate.key] {
            elapsed = String(format: "%.1fms", (fired - posted) * 1000)
        } else {
            elapsed = "-"
        }
        emit("result \(candidate.display) handlerHit=\(hit) elapsed=\(elapsed) "
            + "monitorHit=\(monitorHit)")
    }

    private static func finish() {
        let overlayOK = hitAt["overlay"] != nil
        let quickOK = hitAt["quick"] != nil
        let quickMonitorOK = monitorHitAt["quick"] != nil
        let alternatives = candidates.dropFirst(2)
            .map { "\($0.display)=\(hitAt[$0.key] != nil ? "HIT" : "MISS")" }
            .joined(separator: " ")
        emit("summary overlay=\(overlayOK ? "HIT" : "MISS") "
            + "quick=\(quickOK ? "HIT" : "MISS") "
            + "quickMonitor=\(quickMonitorOK ? "HIT" : "MISS")")
        emit("alternatives \(alternatives)")
        let passed = quickOK && overlayOK
        emit(passed ? "PROBE PASSED" : "PROBE FAILED")
        exit(passed ? 0 : 1)
    }

    private static func emit(_ line: String) {
        // 通过 `open -n` 启动时 stdout 不可见，同时落盘一份，保证有真实输出可贴。
        let stamped = "\(String(format: "%.3f", CFAbsoluteTimeGetCurrent())) \(line)"
        print(stamped)
        lines.append(stamped)
        try? lines.joined(separator: "\n").appending("\n")
            .write(toFile: outputPath, atomically: true, encoding: .utf8)
    }
}
