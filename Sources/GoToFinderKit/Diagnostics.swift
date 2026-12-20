import Foundation
import os

/// 轻量日志：os.Logger + 可选落盘，方便用户把诊断文件发回来。
/// 写盘受设置页“日志开关”控制；关闭后既不落盘也不进 os.Logger。
public final class Diagnostics: @unchecked Sendable {
    public static let shared = Diagnostics()
    /// 默认保留最近 7 份按天滚动的日志文件（参照数据库备份按文件名倒序清理）。
    public static let defaultRetentionCount = 7

    private let logger = Logger(subsystem: "com.gotofinder.app", category: "GoToFinder")
    private let queue = DispatchQueue(label: "com.gotofinder.log")
    private let fixedFileURL: URL?
    private let logDirectory: URL?
    private let retentionCount: Int
    private let now: @Sendable () -> Date
    private let enabled: @Sendable () -> Bool

    private let stateLock = NSLock()
    private var currentDay: String?
    private var currentFileURL: URL

    public init(fileURL: URL? = nil,
                logDirectory: URL? = nil,
                retentionCount: Int = Diagnostics.defaultRetentionCount,
                now: @escaping @Sendable () -> Date = Date.init,
                isEnabled: @escaping @Sendable () -> Bool = { AppSettings().diagnosticsEnabled }) {
        self.fixedFileURL = fileURL
        self.retentionCount = max(1, retentionCount)
        self.now = now
        self.enabled = isEnabled
        if let fileURL {
            self.logDirectory = nil
            self.currentDay = nil
            self.currentFileURL = fileURL
        } else {
            let base = logDirectory ?? FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            let day = Self.dayStamp(now())
            self.logDirectory = base
            self.currentDay = day
            self.currentFileURL = base.appendingPathComponent("gotofinder-\(day).log")
        }
    }

    public var isEnabled: Bool { enabled() }

    public func log(_ message: String) {
        guard isEnabled else { return }
        let date = now()
        logger.info("\(message, privacy: .public)")
        append("\(Self.timestamp(date)) \(message)\n", at: date)
    }

    public func error(_ message: String) {
        guard isEnabled else { return }
        let date = now()
        logger.error("\(message, privacy: .public)")
        append("\(Self.timestamp(date)) ERROR \(message)\n", at: date)
    }

    /// 同步等待队列排空：测试与退出前使用。
    public func flush() {
        queue.sync {}
    }

    private func append(_ text: String, at date: Date) {
        queue.async { [weak self] in
            guard let self else { return }
            let (target, shouldPrune) = self.resolvedFileURL(for: date)
            if let handle = try? FileHandle(forWritingTo: target) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(text.utf8))
            } else {
                try? text.data(using: .utf8)?.write(to: target)
            }
            if shouldPrune, let logDirectory = self.logDirectory {
                Self.pruneOldLogs(in: logDirectory, keeping: self.retentionCount)
            }
        }
    }

    private func resolvedFileURL(for date: Date) -> (URL, Bool) {
        if let fixedFileURL { return (fixedFileURL, false) }
        guard let logDirectory else { return (currentFileURL, false) }
        let day = Self.dayStamp(date)
        stateLock.lock()
        let previousDay = currentDay
        if previousDay != day {
            currentDay = day
            currentFileURL = logDirectory.appendingPathComponent("gotofinder-\(day).log")
        }
        let target = currentFileURL
        stateLock.unlock()
        let needsPrune = previousDay != day || !hasPrunedOnStart
        if needsPrune {
            hasPrunedOnStart = true
            try? FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        }
        return (target, needsPrune)
    }

    private var hasPrunedOnStart = false

    /// 参照 SQLiteStore.pruneBackups：按文件名（yyyy-MM-dd）倒序保留最近 N 份，清理失败不阻断写入。
    public static func pruneOldLogs(in directory: URL, keeping count: Int) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return
        }
        let logs = names
            .filter { $0.hasPrefix("gotofinder-") && $0.hasSuffix(".log") }
            .sorted(by: >)
        for name in logs.dropFirst(max(1, count)) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    public var logFileURL: URL {
        if let fixedFileURL { return fixedFileURL }
        let date = now()
        stateLock.lock()
        defer { stateLock.unlock() }
        if let logDirectory {
            let day = Self.dayStamp(date)
            if currentDay != day {
                currentDay = day
                currentFileURL = logDirectory.appendingPathComponent("gotofinder-\(day).log")
            }
        }
        return currentFileURL
    }

    private static func timestamp() -> String {
        format(sharedTimestampFormatter, Date())
    }

    /// 复用同一个 DateFormatter：每条日志新建一次在批量日志下是纯浪费。
    /// DateFormatter 不是线程安全的，取值统一走锁；调用方可能在任意线程。
    public static func timestamp(_ date: Date) -> String {
        format(sharedTimestampFormatter, date)
    }

    public static func dayStamp(_ date: Date) -> String {
        format(sharedDayFormatter, date)
    }

    private static let timestampLock = NSLock()
    private static let sharedTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()
    private static let sharedDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func format(_ formatter: DateFormatter, _ date: Date) -> String {
        timestampLock.lock()
        defer { timestampLock.unlock() }
        return formatter.string(from: date)
    }
}
