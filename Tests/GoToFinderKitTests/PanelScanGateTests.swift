import Foundation
import GoToFinderKit

/// 面板扫描挪到后台后，过期结果必须丢弃。
enum PanelScanGateTests {
    static func register(_ suite: TestSuite) {
        suite.test("a result survives when nothing closed meanwhile") {
            var gate = PanelScanGate()
            let ticket = gate.ticket(for: 1)
            try expect(gate.accepts(ticket, pid: 1, isRetry: false, hasSession: false, windowAlive: true), "应接收")
        }
        suite.test("closing a panel drops the scan that was in flight") {
            var gate = PanelScanGate()
            let ticket = gate.ticket(for: 1)
            let other = gate.ticket(for: 2)
            gate.invalidate(1)
            try expect(!gate.accepts(ticket, pid: 1, isRetry: false, hasSession: false, windowAlive: true),
                       "面板已关，旧扫描结果不能复活浮层")
            try expect(gate.accepts(other, pid: 2, isRetry: false, hasSession: false, windowAlive: true),
                       "别的进程不受影响")
            try expect(gate.accepts(gate.ticket(for: 1), pid: 1, isRetry: false, hasSession: false, windowAlive: true),
                       "关闭之后发起的扫描照常生效")
        }
        suite.test("a late retry is ignored once the panel is known") {
            var gate = PanelScanGate()
            let ticket = gate.ticket(for: 1)
            try expect(!gate.accepts(ticket, pid: 1, isRetry: true, hasSession: true, windowAlive: true), "重试多余")
        }
        suite.test("invalidating everything drops all tickets") {
            var gate = PanelScanGate()
            let ticket = gate.ticket(for: 1)
            gate.invalidateAll()
            try expect(!gate.accepts(ticket, pid: 1, isRetry: false, hasSession: false, windowAlive: true), "stop 后全部作废")
        }
    }
}
