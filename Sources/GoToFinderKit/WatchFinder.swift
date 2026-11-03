import Foundation
import AppKit
import ApplicationServices

/// `--watch-finder`：用户只需要在 Finder 里切换一次目录，就能看到
/// “识别到的路径 → 写入的 finder_state 行”，用来证明写入链路是否常驻工作。
/// 输出同时写入 `~/Library/Logs/GoToFinder/watch-finder-*.txt`，
/// 因此可以经 `open -n dist/GoToFinder.app --args --watch-finder` 启动后回读。
public enum WatchFinder {
    public static func run(duration: TimeInterval = 30) -> Int32 {
        var lines: [String] = []
        func emit(_ line: String) {
            print(line)
            lines.append(line)
            Diagnostics.shared.log("watch-finder \(line)")
        }

        guard Permissions.accessibilityTrusted else {
            emit("缺少辅助功能权限：ax=false。")
            emit("请先打开 dist/GoToFinder.app 并完成授权，再用 open -n 启动本命令。")
            emitTranscript(lines)
            return 3
        }
        guard let store = try? SQLiteStore() else {
            emit("无法打开数据库：\(SQLiteStore.defaultURL().path)")
            emitTranscript(lines)
            return 4
        }

        emit("watch-finder：请在 Finder 里切换一次目录（⌘1/⌘2、点击侧栏或前进后退都可以）。")
        emit("db=\(SQLiteStore.defaultURL().path)")
        let before = (try? store.finderDirectory()).map { state in
            "path=\(state.path) updatedAt=\(state.updatedAt) source=\(state.source)"
        } ?? "<empty>"
        emit("BEFORE finder_state \(before)")

        var capturedPath: String?
        let tracker = FinderDirectoryTracker()
        tracker.onUpdate = { update in
            capturedPath = update.path
            emit("CAPTURED path=\(update.path) source=\(update.source)")
            do {
                try store.setFinderDirectory(path: update.path, source: update.source,
                                             at: update.capturedAt)
                if let row = try store.finderDirectory() {
                    emit("  DB finder_state path=\(row.path) updatedAt=\(row.updatedAt) source=\(row.source)")
                }
            } catch {
                emit("  DB WRITE FAILED: \(error.localizedDescription)")
            }
        }
        tracker.start()

        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        tracker.stop()

        let after = (try? store.finderDirectory()).map { state in
            "path=\(state.path) updatedAt=\(state.updatedAt) source=\(state.source)"
        } ?? "<empty>"
        emit("AFTER finder_state \(after)")

        let code: Int32
        if capturedPath == nil {
            emit("FAIL: 在 \(Int(duration)) 秒内没有捕获到 Finder 目录。")
            code = 2
        } else {
            emit("PASS: Finder 目录已识别并写入 finder_state。")
            code = 0
        }
        if let transcript = emitTranscript(lines) {
            print("TRANSCRIPT \(transcript.path)")
            Diagnostics.shared.log("watch-finder transcript=\(transcript.path)")
        }
        return code
    }

    @discardableResult
    private static func emitTranscript(_ lines: [String]) -> URL? {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = dir.appendingPathComponent("watch-finder-\(formatter.string(from: Date())).txt")
        do {
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
