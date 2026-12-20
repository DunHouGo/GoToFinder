import AppKit
import GoToFinderKit

/// 剪贴板路径检测：唤起/切换焦点时读一次剪贴板，发现路径就询问是否跳转。
/// 同一份剪贴板内容只问一次；用户取消后也不会反复打扰。
@MainActor
final class ClipboardPathPrompt {
    enum Outcome: Equatable {
        case noPath
        case dismissed
        case jumped
    }

    private weak var coordinator: AppCoordinator?
    private var policy = ClipboardPathPromptPolicy()
    private let enabled: Bool
    private let pasteboard: NSPasteboard

    init(coordinator: AppCoordinator, enabled: Bool, pasteboard: NSPasteboard = .general) {
        self.coordinator = coordinator
        self.enabled = enabled
        self.pasteboard = pasteboard
    }

    @discardableResult
    func presentIfNeeded(trigger: String) -> Outcome {
        // 浮层/搜索面板会拦截按键，弹窗只在两者都收起时出现，避免 Return/Esc 被吃掉。
        guard enabled, let coordinator,
              !coordinator.quickSearch.isVisible,
              !coordinator.overlay.isVisible else { return .noPath }
        let changeCount = pasteboard.changeCount
        guard policy.shouldPrompt(changeCount: changeCount) else { return .noPath }
        guard let source = clipboardPath() else { return .noPath }
        guard let target = resolvedTarget(for: source) else {
            Diagnostics.shared.log("clipboard: path missing source=\(source) trigger=\(trigger)")
            return .noPath
        }

        policy.beginPrompt()
        let previousApp = NSWorkspace.shared.frontmostApplication
        let alert = NSAlert()
        alert.messageText = L10n.t(.clipboardPathTitle)
        alert.informativeText = L10n.format(.clipboardPathMessageFormat, target)
        // 不设默认按钮：唤起用的热键若含空格，弹窗出现时的 Space keyUp
        // 会直接按下默认按钮，导致“还没看清就跳走”。确认必须显式点击。
        let jumpButton = alert.addButton(withTitle: L10n.t(.clipboardPathJump))
        jumpButton.keyEquivalent = ""
        let cancelButton = alert.addButton(withTitle: L10n.t(.confirmCancel))
        cancelButton.keyEquivalent = "\u{1b}"
        Diagnostics.shared.log("clipboard: prompt target=\(target) trigger=\(trigger)")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        policy.endPrompt(changeCount: changeCount)

        if response == .alertFirstButtonReturn {
            Diagnostics.shared.log("clipboard: jump target=\(target) source=\(source) trigger=\(trigger)")
            coordinator.quickSearch.hide()
            coordinator.activateAfterPrompt(path: target)
            return .jumped
        }

        Diagnostics.shared.log("clipboard: dismissed target=\(target) trigger=\(trigger)")
        previousApp?.activate()
        return .dismissed
    }

    /// Finder 复制出来的是 file URL；文本编辑器里复制的则是路径字符串。
    private func clipboardPath() -> String? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            return first.path
        }
        guard let text = pasteboard.string(forType: .string) else { return nil }
        return ClipboardPath.parse(text: text)
    }

    /// 文件夹 → 自身；文件 → 所在文件夹。目标必须真实存在且是目录。
    private func resolvedTarget(for path: String) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return nil
        }
        let target = ClipboardPath.directory(for: path, isDirectory: isDirectory.boolValue)
        var targetIsDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target, isDirectory: &targetIsDirectory),
              targetIsDirectory.boolValue else { return nil }
        return target
    }
}
