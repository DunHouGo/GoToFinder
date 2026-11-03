import AppKit
import ApplicationServices
import GoToFinderKit

/// 浮层可见时截获方向键 / Return / Esc，浮层本身不取 key window，
/// 因此单击跳转不会把 GoToFinder 或浮层变成焦点，前台 App 保持不变。
///
/// 事件 tap 要求当前进程有辅助功能授权（本项目本来就需要）。
final class OverlayKeyTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var handler: ((OverlayKeyCommand) -> Bool)?

    /// 每个被 tap 看到的物理按键（含被放行的），用于探针区分“没收到 / 收到未处理”。
    var onEvent: ((String) -> Void)?
    /// 可选：双击 Ctrl 唤起全局快速搜索（设置里默认关闭）。
    var onDoubleControl: (() -> Void)?
    /// 过滤框是否为空：决定空格是“预览”还是普通空格。
    var isFilterEmpty: (() -> Bool)?
    private var lastControlDown: CFAbsoluteTime = 0

    var isInstalled: Bool { port != nil }

    /// 必须在主线程 / 主 RunLoop 调用。
    func start(_ handler: @escaping (OverlayKeyCommand) -> Bool) {
        self.handler = handler
        guard port == nil else { return }

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<OverlayKeyTap>.fromOpaque(userInfo).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard type == .keyDown else { return Unmanaged.passUnretained(event) }

            // 跳转引擎自己合成的 ⌘⇧G / Return 会经过这个 tap。若不放行，
            // Return 会被浮层吞掉（Go to Folder 表单永远收不到回车），
            // 面板目录不变却显示“已跳转”。用事件上的标记区分自己人。
            let marker = event.getIntegerValueField(.eventSourceUserData)
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            tap.onEvent?("key: tap keyDown code=\(keyCode) flags=\(event.flags.rawValue) marker=\(marker)")
            if marker == CGEventPoster.syntheticMarker {
                return Unmanaged.passUnretained(event)
            }

            // 双击 Ctrl：两次独立的 Ctrl keyDown，间隔 < 0.35s。Ctrl 本身照常放行。
            if keyCode == 59 || keyCode == 62,
               event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                let now = CFAbsoluteTimeGetCurrent()
                if now - tap.lastControlDown <= 0.35 {
                    tap.lastControlDown = 0
                    tap.onDoubleControl?()
                } else {
                    tap.lastControlDown = now
                }
            }

            var modifiers: OverlayKeyCommand.Modifiers = []
            if event.flags.contains(.maskControl) { modifiers.insert(.control) }
            if event.flags.contains(.maskAlternate) { modifiers.insert(.option) }
            if event.flags.contains(.maskShift) { modifiers.insert(.shift) }

            guard let mapped = OverlayKeyCommand.map(keyCode: keyCode, modifiers: modifiers) else {
                // 字母/数字/空格/退格 → 浮层内过滤。带 ⌘/⌃ 的组合键是系统或面板快捷键，放行。
                let commandKeys: CGEventFlags = [.maskCommand, .maskControl]
                let nsEvent = NSEvent(cgEvent: event)
                guard event.flags.intersection(commandKeys).isEmpty,
                      let characters = nsEvent?.charactersIgnoringModifiers, !characters.isEmpty else {
                    tap.onEvent?("key: code=\(keyCode) unmapped → pass")
                    return Unmanaged.passUnretained(event)
                }
                let textCommand: OverlayKeyCommand
                if keyCode == 51 {
                    textCommand = .deleteBackward
                } else if keyCode == 49 {
                    textCommand = .previewOrText(filterIsEmpty: tap.isFilterEmpty?() ?? false)
                } else {
                    textCommand = .text(characters)
                }
                let consumed = tap.handler?(textCommand) == true
                tap.onEvent?("key: code=\(keyCode) command=text consumed=\(consumed)")
                return consumed ? nil : Unmanaged.passUnretained(event)
            }
            // Shift+Tab 反向切分组；其余导航键行为不变。
            let command: OverlayKeyCommand = (mapped == .nextGroup && event.flags.contains(.maskShift))
                ? .previousGroup : mapped
            let consumed = tap.handler?(command) == true
            tap.onEvent?("key: code=\(keyCode) command=\(command) consumed=\(consumed)")
            // 已消费：不再送到前台 App 的文件对话框。
            return consumed ? nil : Unmanaged.passUnretained(event)
        }

        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: mask,
                                           callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Diagnostics.shared.log("overlay key tap unavailable (ax=false or input blocked)")
            return
        }
        self.port = port
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Diagnostics.shared.log("overlay key tap installed")
    }

    func stop() {
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
        port = nil
        source = nil
        handler = nil
    }
}
