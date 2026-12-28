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

    /// 重试扫描在面板已经识别后是多余的。
    public func accepts(_ ticket: Ticket, pid: pid_t, isRetry: Bool, hasSession: Bool) -> Bool {
        ticket == self.ticket(for: pid) && !(isRetry && hasSession)
    }
}
