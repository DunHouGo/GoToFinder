import Foundation
import CoreGraphics

/// 面板扫描在后台线程进行，结果回到主线程时可能已经过期。
/// 每次扫描先领票；该进程的面板关闭后，旧票一律作废。只在主线程使用。
public struct PanelScanGate {
    public struct Ticket: Equatable, Sendable {
        let epoch: Int
        let closes: Int
    }

    private var epoch = 0
    private var closes: [pid_t: Int] = [:]

    public init() {}

    public func ticket(for pid: pid_t) -> Ticket {
        Ticket(epoch: epoch, closes: closes[pid, default: 0])
    }

    public mutating func invalidate(_ pid: pid_t) {
        closes[pid, default: 0] += 1
    }

    public mutating func invalidateAll() {
        epoch += 1
    }

    /// 重试扫描在面板已经识别后是多余的；扫描期间关掉的面板不能再上浮层。
    public func accepts(_ ticket: Ticket, pid: pid_t, isRetry: Bool, hasSession: Bool,
                        windowAlive: Bool) -> Bool {
        windowAlive && ticket == self.ticket(for: pid) && !(isRetry && hasSession)
    }
}

public struct PanelScanRequest: Equatable, Sendable {
    public let triggeredAt: CFAbsoluteTime
    public let isRetry: Bool

    public init(triggeredAt: CFAbsoluteTime, isRetry: Bool) {
        self.triggeredAt = triggeredAt
        self.isRetry = isRetry
    }
}

/// 每个进程同时只跑一次扫描，期间到达的请求合并成一个待办。只在主线程使用。
public struct PanelScanCoalescer {
    private var running: Set<pid_t> = []
    private var pending: [pid_t: PanelScanRequest] = [:]

    public init() {}

    /// 进程解除监听：丢掉待办，在途扫描结束后不再续跑。
    public mutating func reset(_ pid: pid_t) {
        running.remove(pid)
        pending.removeValue(forKey: pid)
    }

    /// 返回要立即开始的请求；已有扫描在跑时返回 nil。
    public mutating func submit(_ request: PanelScanRequest, for pid: pid_t) -> PanelScanRequest? {
        guard running.contains(pid) else {
            running.insert(pid)
            return request
        }
        if let queued = pending[pid], !queued.isRetry, request.isRetry { return nil }
        pending[pid] = request
        return nil
    }

    /// 一次扫描结束：返回下一个要跑的请求，没有则回到空闲。
    public mutating func finished(_ pid: pid_t) -> PanelScanRequest? {
        if let next = pending.removeValue(forKey: pid) { return next }
        running.remove(pid)
        return nil
    }
}
