import Foundation
import os

/// 轻量日志：os.Logger + 可选落盘，方便用户把诊断文件发回来。
public final class Diagnostics: @unchecked Sendable {
    public static let shared = Diagnostics()

    private let logger = Logger(subsystem: "com.gotofinder.app", category: "GoToFinder")
    private let queue = DispatchQueue(label: "com.gotofinder.log")
    private let fileURL: URL

    public init() {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GoToFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        fileURL = base.appendingPathComponent("gotofinder-\(formatter.string(from: Date())).log")
    }

    public func log(_ message: String) {
        logger.info("\(message, privacy: .public)")
        append("\(Self.timestamp()) \(message)\n")
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
        append("\(Self.timestamp()) ERROR \(message)\n")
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
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: Date())
    }
}
