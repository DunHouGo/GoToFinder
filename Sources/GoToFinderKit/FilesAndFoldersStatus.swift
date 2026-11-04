import Foundation

/// “文件与文件夹访问（可选）”的三态。
///
/// 本机只能用“Finder 收藏文件 sfl4 是否可读”反推权限：
/// - 可读 → 完全磁盘访问（FDA）已给。
/// - 不可读 → 未给 FDA，但**无法区分**“完全未授权”与“仅文件与文件夹部分授权”，
///   统一按未完全授权处理，文案不能假装能区分。
///
/// 这行权限是可选能力：不授权只影响 Finder 收藏分组与受保护目录的深扫，
/// 跳转本身（⌘⇧G 表单、侧边栏零表单）不受影响。
public enum FilesAndFoldersStatus: Equatable, Sendable {
    case granted
    case notGranted(code: Int?)
    case unknown

    public var isGranted: Bool {
        if case .granted = self { return true }
        return false
    }

    /// 未授权/未知时给“打开设置”按钮；已授权时也保留入口，但不引导重复授权。
    public var showsSettingsButton: Bool { !isGranted }

    /// 只能证明“FDA 已给 / 未给”，不能证明“仅部分授权”；因此部分授权永远归入未授权。
    public static let partialAccessUndetectable = true

    public static func detect(_ status: FDAStatus) -> FilesAndFoldersStatus {
        switch status {
        case .granted: return .granted
        case .denied(let code): return .notGranted(code: code)
        case .unknown: return .unknown
        }
    }

    public func text(language: AppLanguage) -> (status: String, detail: String, note: String) {
        let note = language == .en
            ? "Cannot distinguish fully denied from files-and-folders-only partial access; "
                + "treated as not fully granted."
            : "无法区分“完全未授权”与“仅文件与文件夹部分授权”，统一按未完全授权处理。"
        switch self {
        case .granted:
            return (language == .en ? "Granted" : "已授权",
                    language == .en
                        ? "Optional: Full Disk Access is granted, so Finder favorites sync and "
                            + "scans inside protected folders work. Jumps never depend on it."
                        : "可选权限：已授予完全磁盘访问，Finder 收藏会同步、受保护目录的深扫可用；"
                            + "跳转功能不依赖它。",
                    note)
        case .notGranted(let code):
            let status = language == .en
                ? "Not granted" + (code.map { " · error \($0)" } ?? "")
                : "未授权" + (code.map { " · 错误码 \($0)" } ?? "")
            return (status,
                    language == .en
                        ? "Without it: the FINDER SIDEBAR group is hidden and scans inside "
                            + "protected folders (Desktop, Documents, Downloads) return empty. "
                            + "Jumps still work. Optional, never blocks the main flow."
                        : "不授权时：Finder 收藏分组隐藏、受保护目录（桌面/文稿/下载等）的深扫结果为空，"
                            + "跳转功能不受影响。可选，不阻塞主流程。",
                    note)
        case .unknown:
            return (language == .en ? "Unknown" : "状态未知",
                    language == .en
                        ? "Optional: the Finder sidebar file (sfl4) has not been probed yet; "
                            + "jumps still work without it."
                        : "可选权限：尚未探测到 Finder 收藏文件（sfl4）；不授权也不影响跳转。",
                    note)
        }
    }
}
