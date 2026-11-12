import Foundation

/// 跳转成功判定：`panelDirAfter == target` 是唯一权威（AGENTS.md 红线）。
/// Save 面板只给“位置”显示名时，同名不能证明同目录（`/A/Projects` 与 `/B/Projects`），
/// 因此目录读不到一律判未验证，不再存在 saveWhere 证据通道。
public enum JumpVerification {
    public enum Outcome: Equatable, Sendable {
        /// 面板真实目录与目标一致。
        case verified
        /// 面板目录读不到（典型：Save 面板只给位置显示名），无法确认。
        case unverified
        /// 面板目录可读但与目标不同。
        case failed

        public var passed: Bool { self == .verified }

        public var evidence: String {
            switch self {
            case .verified: return "panelDirAfter"
            case .unverified: return "panelDirAfterUnreadable"
            case .failed: return "panelDirAfterMismatch"
            }
        }
    }

    public static func evaluate(target: String, panelDirAfter: String?) -> Outcome {
        guard let panelDirAfter else { return .unverified }
        return PathCanonical.isSame(panelDirAfter, target) ? .verified : .failed
    }
}
