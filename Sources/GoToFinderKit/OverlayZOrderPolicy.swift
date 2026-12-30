import CoreGraphics

/// 浮层跟随面板窗口的层级判定输入。纯值类型，全部来自一次 `CGWindowList` dump。
public struct OverlayZOrderInput: Equatable, Sendable {
    /// 面板窗口编号；找不到窗口（例如面板刚出现/已离屏）时为 nil。
    public let panelWindowNumber: Int?
    /// 面板窗口的 CGWindow layer。
    public let panelLevel: Int
    public let panelPID: pid_t
    public let overlayWindowNumber: Int
    /// 浮层当前 layer；用于判断是否需要重新对齐。
    public let overlayLevel: Int
    public let panelAlive: Bool
    public let panelMinimized: Bool
    public let panelOnScreen: Bool
    /// 当前前台窗口所属进程；nil 表示读不到。
    public let frontWindowOwner: pid_t?

    public init(panelWindowNumber: Int?, panelLevel: Int, panelPID: pid_t,
                overlayWindowNumber: Int, overlayLevel: Int,
                panelAlive: Bool, panelMinimized: Bool, panelOnScreen: Bool,
                frontWindowOwner: pid_t?) {
        self.panelWindowNumber = panelWindowNumber
        self.panelLevel = panelLevel
        self.panelPID = panelPID
        self.overlayWindowNumber = overlayWindowNumber
        self.overlayLevel = overlayLevel
        self.panelAlive = panelAlive
        self.panelMinimized = panelMinimized
        self.panelOnScreen = panelOnScreen
        self.frontWindowOwner = frontWindowOwner
    }
}

public struct OverlayZOrderDecision: Equatable, Sendable {
    public enum Order: Equatable, Sendable {
        /// 面板所在 App 在前台：把浮层排到面板窗口正上方。
        case abovePanel
        /// 别的 App 在前台：只把 level 对齐面板，不改变窗口顺序。
        /// 这样别的 App 的窗口盖住面板时，浮层也会一起被盖住。
        case sameLevelRestack
        case hide(OverlayVisibilityDecision.HideReason)
    }

    public let order: Order
    /// 浮层应采用的窗口层级（跟着面板走，而不是无条件 floating）。
    public let level: Int
    /// 降层会把浮层排到目标层级的最前，需要再排回面板正上方，才能被别的 App 盖住。
    public var restackAfterLowering: Bool = false

    public var isHidden: Bool {
        if case .hide = order { return true }
        return false
    }
}

/// 浮层的 z 序完全跟着面板窗口走：
/// - 面板所在 App 在前台时比面板高一层：同层时点一下面板，它就压到浮层前面，
///   要等下一轮轮询才排回来，看起来是闪一下；
/// - 别的 App 在前台时回到面板层级，让浮层和面板一起被盖住；
/// - 只有面板消失/最小化/离屏才 hide。
public enum OverlayZOrderPolicy {
    public static func decide(_ input: OverlayZOrderInput) -> OverlayZOrderDecision {
        guard input.panelAlive else {
            return OverlayZOrderDecision(order: .hide(.panelGone), level: input.overlayLevel)
        }
        guard !input.panelMinimized else {
            return OverlayZOrderDecision(order: .hide(.panelMinimized), level: input.overlayLevel)
        }
        guard input.panelOnScreen else {
            return OverlayZOrderDecision(order: .hide(.panelOffScreen), level: input.overlayLevel)
        }
        // 只有面板 App 在前台时才重排；别的 App 在前台时保持原顺序，
        // 这样覆盖窗口会把面板和浮层一起盖住（而不是把浮层留在最上面）。
        if let panelNumber = input.panelWindowNumber,
           let front = input.frontWindowOwner, front == input.panelPID,
           panelNumber > 0 {
            return OverlayZOrderDecision(order: .abovePanel, level: input.panelLevel + 1)
        }
        let lowering = input.overlayLevel > input.panelLevel && (input.panelWindowNumber ?? 0) > 0
        return OverlayZOrderDecision(order: .sameLevelRestack, level: input.panelLevel,
                                     restackAfterLowering: lowering)
    }

    /// 按 pid + frame 在窗口列表里定位面板。ownerName 不可靠（本地化/同名 App）。
    public static func locatePanel(panelFrame: CGRect, panelPID: pid_t,
                                   windows: [WindowSnapshot]) -> WindowSnapshot? {
        windows.first {
            $0.pid == panelPID && OverlayVisibilityPolicy.panelsMatch($0.frame, panelFrame)
        }
    }
}
