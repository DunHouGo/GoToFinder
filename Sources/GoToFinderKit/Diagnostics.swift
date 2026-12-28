import Foundation
import os

/// 轻量日志：os.Logger + 可选落盘，方便用户把诊断文件发回来。
/// 写盘受设置页“日志开关”控制；关闭后既不落盘也不进 os.Logger。
/// 目录里的所有诊断产物（含 s2/verify/auto-jump/watch/probe 文件）按前缀滚动清理，
/// 这些文件可能携带面板控件值与用户路径，不能无限累积。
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
        // 路径类消息以 private 落入统一日志：sysdiagnose 里不再明文携带用户目录。
        // 明文证据仍写入受“日志开关”控制的本地文件日志。
        logger.info("\(message, privacy: .private)")
        append("\(Self.timestamp(date)) \(message)\n", at: date)
    }

    public func error(_ message: String) {
        guard isEnabled else { return }
        let date = now()
        logger.error("\(message, privacy: .private)")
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
                Self.pruneDiagnosticArtifacts(in: logDirectory, keepingPerPrefix: self.retentionCount)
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
        let needsPrune = previousDay != day || !logDirectoryEnsured
        if needsPrune {
            logDirectoryEnsured = true
            try? FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        }
        return (target, needsPrune)
    }

    private var logDirectoryEnsured = false

    /// 诊断目录里的产物前缀：日滚动日志、S2 AX 树、验证 transcript、探针输出。
    /// 这些文件可能包含面板控件值与用户路径，必须有保留上限。
    public static let artifactPrefixes = [
        "gotofinder-", "s2-", "verify-", "auto-jump-", "watch-finder-", "watch-panels-",
        "probe-finder-",
    ]

    /// 按前缀各自保留最近 `keepingPerPrefix` 份，清理失败不阻断写入；其它文件一律不动。
    public static func pruneDiagnosticArtifacts(in directory: URL,
                                                keepingPerPrefix: Int,
                                                prefixes: [String] = Diagnostics.artifactPrefixes) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else {
            return
        }
        let keeping = max(1, keepingPerPrefix)
        for prefix in prefixes {
            let matching = names.filter { isArtifact($0, prefix: prefix) }.sorted(by: >)
            for name in matching.dropFirst(keeping) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }

    /// 只认 App 自己写的格式：前缀 + 日期 + .log/.txt，用户放进来的文件不动。
    private static func isArtifact(_ name: String, prefix: String) -> Bool {
        guard name.hasPrefix(prefix), name.hasSuffix(".log") || name.hasSuffix(".txt") else {
            return false
        }
        return name.dropFirst(prefix.count)
            .range(of: #"^\d{4}-?\d{2}-?\d{2}"#, options: .regularExpression) != nil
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
