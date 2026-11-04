import Foundation

/// 跳转请求的准入结果。目录已失效时必须在合成按键之前拦下，
/// 不能先把路径写进 Go to Folder 再等一次超时失败。
public enum JumpAdmission: Equatable, Sendable {
    case allowed
    /// 面板已经关闭，没有可跳转的对象。
    case noPanel
    /// 目标目录已不存在（例如收藏目录被删除后按 ⌃1）。
    case missing
    /// 辅助功能 / 合成按键权限在运行时被撤销。
    case readOnly
}

public enum JumpAdmissionPolicy {
    public static func decide(isMissing: Bool, hasPanel: Bool, canJump: Bool) -> JumpAdmission {
        if !hasPanel { return .noPanel }
        if isMissing { return .missing }
        if !canJump { return .readOnly }
        return .allowed
    }
}
