import Foundation
import Darwin

/// CLI/探针模式标记。
///
/// 这些模式（`--probe-hotkeys`、`--bench-panels`、`--dump-status-items` …）和应用共用
/// 同一个 bundle id，但并不是用户日常启动的 GUI 实例。双实例保护必须忽略它们，
/// 否则后台跑一次诊断就会把真正的 GUI 挡在门外（实测踩过）。
/// 标记文件名带 pid；GUI 侧再用 `kill(pid, 0)` 判断该进程是否还活着。
enum CLIMarker {
    static func markForCurrentProcess() {
        FileManager.default.createFile(atPath: path(for: getpid()), contents: nil)
        atexit(removeCurrentProcessMarkerOnExit)
    }

    static func isCLI(pid: pid_t) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 else { return false }
        return FileManager.default.fileExists(atPath: path(for: pid))
    }

    static func removeCurrentProcessMarker() {
        try? FileManager.default.removeItem(atPath: path(for: getpid()))
    }

    private static func path(for pid: pid_t) -> String {
        "/tmp/gotofinder-cli-\(pid)"
    }
}

private func removeCurrentProcessMarkerOnExit() {
    CLIMarker.removeCurrentProcessMarker()
}
