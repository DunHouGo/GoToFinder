import Foundation

/// 跳转成功判定：面板真实目录是唯一权威。
/// Save 面板拿不到完整路径时，只有“表单写入的路径已回读确认”+“位置显示名等于目标最后一段”才算通过，
/// 避免只凭 saveWhere 标签报假成功。
public enum JumpVerification {
    public enum Outcome: Equatable, Sendable {
        case verified
        case verifiedBySaveLabel
        case failed

        public var passed: Bool { self != .failed }

        public var evidence: String {
            switch self {
            case .verified: return "panelDirAfter"
            case .verifiedBySaveLabel: return "saveWhere+formReadback"
            case .failed: return "none"
            }
        }
    }

    public static func evaluate(target: String, panel: PanelInfo, panelDirAfter: String?,
                                saveWhere: String?, formReadbackVerified: Bool) -> Outcome {
        if let panelDirAfter {
            return PathKey.normalize(panelDirAfter) == PathKey.normalize(target) ? .verified : .failed
        }
        guard panel.kind == .save, formReadbackVerified,
              let saveWhere, saveWhere == (target as NSString).lastPathComponent else {
            return .failed
        }
        return .verifiedBySaveLabel
    }
}
