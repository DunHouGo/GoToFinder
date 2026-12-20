import Foundation

/// 一次跳转失败的展示信息：文案 + 可重试的目标路径。
public struct JumpFailureInfo: Equatable, Sendable {
    public let message: String
    public let path: String?
    public let isRetryable: Bool

    public init(message: String, path: String?, isRetryable: Bool) {
        self.message = message
        self.path = path
        self.isRetryable = isRetryable
    }
}

/// 浮层的四种状态，互斥；UI 必须给出各自独立的视觉与文案。
public enum OverlayState: Equatable, Sendable {
    case loading
    case empty
    case ready(count: Int)
    case failure(JumpFailureInfo)
}

public enum OverlayStateMachine {
    /// 失败 > 加载 > 空/就绪：失败没解决前不能被“有候选”覆盖。
    public static func state(isLoading: Bool, itemCount: Int,
                             failure: JumpFailureInfo?) -> OverlayState {
        if isLoading { return .loading }
        if let failure { return .failure(failure) }
        return itemCount == 0 ? .empty : .ready(count: itemCount)
    }

    /// Retry 必须真正重跑：先回到 loading，结果回来后再推导 empty/ready。
    public static func afterRetry(_ state: OverlayState) -> OverlayState {
        if case .failure = state { return .loading }
        return state
    }

    public static func retryPath(for info: JumpFailureInfo) -> String? {
        info.isRetryable ? info.path : nil
    }
}

/// 横栏中段反馈内容：只读 > 失败 > 3 秒撤销 > 一次性状态 > 正常 chips。
public enum BarFeedbackContent: Equatable, Sendable {
    case none
    case readOnly(String)
    case failure(JumpFailureInfo)
    case undo(message: String)
    case status(message: String, inProgress: Bool)
}

public enum BarFeedbackPolicy {
    public static func resolve(readOnlyMessage: String?,
                               failure: JumpFailureInfo?,
                               status: String?,
                               statusProgress: Bool,
                               hasUndo: Bool) -> BarFeedbackContent {
        if let readOnlyMessage, !readOnlyMessage.isEmpty {
            return .readOnly(readOnlyMessage)
        }
        if let failure {
            return .failure(failure)
        }
        if hasUndo, let status, !status.isEmpty {
            return .undo(message: status)
        }
        if let status, !status.isEmpty {
            return .status(message: status, inProgress: statusProgress)
        }
        return .none
    }
}
