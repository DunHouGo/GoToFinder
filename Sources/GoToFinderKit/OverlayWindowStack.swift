import CoreGraphics

/// 横栏浮层与二次展开面板是一个整体：展开窗在最前，横栏其次，面板窗口最后。
/// 窗口快照是“前 → 后”顺序，索引越小越靠前。
public enum OverlayWindowStack {
    /// 两窗是否真的重叠（贴边不算）。
    public static func framesIntersect(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = a.intersection(b)
        return !overlap.isNull && overlap.width > 0.5 && overlap.height > 0.5
    }

    /// 展开窗可见时必须排在横栏之前，横栏排面板之前；任一缺失都不算就位。
    public static func isStacked(expansion: Int?, bar: Int?, panel: Int?,
                                expansionVisible: Bool) -> Bool {
        guard let bar, let panel, bar < panel else { return false }
        guard expansionVisible else { return true }
        guard let expansion else { return false }
        return expansion < bar
    }
}
