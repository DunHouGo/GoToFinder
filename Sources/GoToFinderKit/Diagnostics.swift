import Foundation
import os

/// 轻量日志：os.Logger + 可选落盘，方便用户把诊断文件发回来。
/// 写盘受设置页“日志开关”控制；关闭后既不落盘也不进 os.Logger。
public final class Diagnostics: @unchecked Sendable {
    public static let shared = Diagnostics()

    private let logger = Logger(subsystem: "com.gotofinder.app", category: "GoToFinder")
    private let queue = DispatchQueue(label: "com.gotofinder.log")
    private let fileURL: URL
    private let enabled: @Sendable () -> Bool

    public init(fileURL: URL? = nil,
                isEnabled: @escaping @Sendable () -> Bool = { AppSettings().diagnosticsEnabled }) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            self.fileURL = base.appendingPathComponent("gotofinder-\(formatter.string(from: Date())).log")
        }
        self.enabled = isEnabled
    }

    public var isEnabled: Bool { enabled() }

    public func log(_ message: String) {
        guard isEnabled else { return }
        logger.info("\(message, privacy: .public)")
        append("\(Self.timestamp()) \(message)\n")
    }

    public func error(_ message: String) {
        guard isEnabled else { return }
        logger.error("\(message, privacy: .public)")
        append("\(Self.timestamp()) ERROR \(message)\n")
    }

    /// 同步等待队列排空：测试与退出前使用。
    public func flush() {
        queue.sync {}
    }

    private func append(_ text: String) {
        queue.async { [fileURL] in
            guard let handle = try? FileHandle(forWritingTo: fileURL) else {
                try? text.data(using: .utf8)?.write(to: fileURL)
                return
            }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        }
    }

    public var logFileURL: URL { fileURL }

    private static func timestamp() -> String {
        format(sharedTimestampFormatter, Date())
    }

    /// 复用同一个 DateFormatter：每条日志新建一次在批量日志下是纯浪费。
    /// DateFormatter 不是线程安全的，取值统一走锁；调用方可能在任意线程。
    public static func timestamp(_ date: Date) -> String {
        format(sharedTimestampFormatter, date)
    }

    private static let timestampLock = NSLock()
    private static let sharedTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static func format(_ formatter: DateFormatter, _ date: Date) -> String {
        timestampLock.lock()
        defer { timestampLock.unlock() }
        return formatter.string(from: date)
    }
}
