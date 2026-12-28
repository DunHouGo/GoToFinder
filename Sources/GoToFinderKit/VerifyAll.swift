import Foundation
import AppKit
import ApplicationServices

/// `--verify-all <path>`：一条命令跑完全链路验证。
/// 权限自检 → 打开受控 NSOpenPanel → S2 落盘 → 真实 ⌘⇧G 跳转
/// （记录 AXSetValue 码/错误名/元素快照/回读）→ Return → 面板目录复核。
public enum VerifyAll {
    public static let usage = """
    用法: GoToFinder.app/Contents/MacOS/GoToFinder --verify-all /绝对/路径

    也可以（stdout 不可见，但完整输出会写进 verify-*.txt）：
      open -n dist/GoToFinder.app --args --verify-all /绝对/路径

    退出码：0 通过；2 受控面板未出现；3 缺辅助功能权限；4 跳转失败。
    """

    @MainActor
    public static func run(path: String) async -> Int32 {
        let axTrusted = Permissions.accessibilityTrusted
        let postTrusted = Permissions.postEventTrusted
        emit("[0] permissions: ax=\(axTrusted) postEvent=\(postTrusted)")

        guard axTrusted else {
            emit("""
            ✗ 辅助功能权限未生效（AXIsProcessTrusted=false）。已在系统设置中请求授权。

              唯一动作：把 dist/GoToFinder.app 加入「隐私与安全性 → 辅助功能」并勾选
              （列表里旧的 GoToFinder 条目先点 “−” 删除），然后完全退出 GoToFinder 再重跑本命令。
            """)
            Permissions.requestAccessibilityPrompt()
            flushTranscript()
            return 3
        }

        if !postTrusted {
            emit("! postEvent=false：合成按键尚未获准，正在请求系统授权。")
            _ = Permissions.requestPostEventPrompt()
            emit("  若稍后仍为 false，⌘⇧G / Return 无法发送，本命令会返回失败。")
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.message = "GoToFinder --verify-all"
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: "/Users")
        NSApp.activate()
        panel.begin { _ in }
        panel.makeKeyAndOrderFront(nil)

        var windowElement: AXUIElement?
        for _ in 0..<40 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard panel.isVisible else { continue }
            if let win = axPanelWindow() { windowElement = win; break }
        }
        guard let windowElement else {
            emit("✗ 受控面板 4s 内未出现，或 AX 读不到 open-panel 标识。")
            panel.cancel(nil)
            flushTranscript()
            return 2
        }

        for _ in 0..<20 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { break }
            NSApp.activate()
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        emit("[1] controlled panel: pid=\(getpid()) frontmost=\(front) "
             + (front == getpid() ? "ok" : "WARN 未切到前台"))

        let before = JumpVerifier.pathCandidates(in: windowElement)
        emit("[2] S2 目录候选（跳转前）: \(before.joined(separator: ", "))")
        let s2URL = AXTreeDumper.dump(pid: getpid(), appName: "GoToFinder (verify-all)", quiet: true)
        emit("[3] S2 报告: \(s2URL?.path ?? "<未生成>")")

        let frame = panel.frame
        let screenHeight = NSScreen.screens.first?.frame.height ?? frame.maxY
        let axFrame = CGRect(x: frame.origin.x, y: screenHeight - frame.maxY,
                             width: frame.width, height: frame.height)
        let info = PanelInfo(pid: getpid(),
                             bundleID: Bundle.main.bundleIdentifier ?? "com.gotofinder.app",
                             appName: "GoToFinder", kind: .open, frame: axFrame,
                             identifier: "open-panel", title: panel.title)

        let buffer = LineBuffer()
        let trace: @Sendable (String) -> Void = { line in
            print("    \(line)")
            buffer.append(line)
        }
        emit("[4] jump begin -> \(path)")
        let result = await DialogJumper(trace: trace).jump(to: path, panel: info)

        let after = axPanelWindow().map { JumpVerifier.pathCandidates(in: $0) } ?? []
        emit("[5] S2 目录候选（跳转后）: "
             + (after.isEmpty ? "面板已关闭或读不到" : after.joined(separator: ", ")))

        let traceLines = buffer.lines
        let axWrite = traceLines.filter { $0.hasPrefix("AXSetValue ->") || $0.contains("reported success") }
        let fallback = traceLines.filter { $0.hasPrefix("Unicode fallback typed") }

        let verdict: String
        let code: Int32
        switch result {
        case .success:
            // 红线与 App 主链路同口径：复核读不到目标目录就判 FAIL，
            // 不能把“按键流程成功”当成跳转成功的证据。
            guard after.contains(where: { $0.contains(path) }) else {
                verdict = "FAIL: 跳转流程完成，但跳转后面板目录复核未读到 \(path)（before=\(before.joined(separator: ", "))）"
                code = 4
                break
            }
            verdict = "PASS: 跳转成功，且面板当前目录已复核为 \(path)"
            code = 0
        case .failure(let error):
            verdict = "FAIL: \(error.diagnostics)"
            code = 4
        }

        emit("[6] AX 写值证据: \(axWrite.isEmpty ? "未尝试或字段不可写" : axWrite.joined(separator: " | "))")
        if !fallback.isEmpty {
            emit("[7] 回退键入证据: \(fallback.joined(separator: " | "))")
        }
        emit("[8] RESULT: \(verdict)")
        emit("[9] 证据文件: \(s2URL?.path ?? "<none>")")

        if let s2URL {
            var text = "\n\n## 跳转证据（--verify-all）\n"
            text += "# target=\(path)\n# result=\(verdict)\n"
            text += "# S2-before=\(before.joined(separator: ", "))\n"
            text += "# S2-after=\(after.joined(separator: ", "))\n"
            for line in traceLines { text += "# \(line)\n" }
            append(text, to: s2URL)
        }

        panel.cancel(nil)
        emit("[10] transcript: \(flushTranscript()?.path ?? "<未写入>")")
        return code
    }

    // MARK: - Helpers

    @MainActor
    private static func axPanelWindow() -> AXUIElement? {
        AXSupport.windows(of: getpid()).first {
            let id = AXSupport.string($0, kAXIdentifierAttribute as String) ?? ""
            return id.contains("open-panel") || id.contains("save-panel")
        }
    }

    private static func append(_ text: String, to url: URL) {
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(text.data(using: .utf8) ?? Data())
    }

    // MARK: - 输出与落盘

    private final class LineBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [String] = []
        func append(_ line: String) { lock.lock(); storage.append(line); lock.unlock() }
        var lines: [String] { lock.lock(); defer { lock.unlock() }; return storage }
    }

    private final class Transcript: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
        func snapshot() -> [String] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    private static let transcript = Transcript()

    private static func emit(_ line: String) {
        print(line)
        transcript.add(line)
    }

    @discardableResult
    private static func flushTranscript() -> URL? {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("verify-\(formatter.string(from: Date())).txt")
        let text = transcript.snapshot().joined(separator: "\n") + "\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
