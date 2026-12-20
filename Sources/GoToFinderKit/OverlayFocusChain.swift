import Foundation
import CoreGraphics

/// 浮层的键盘焦点元素。浮层窗口永远不是 key window（不抢前台焦点），
/// 所以 Tab/Shift+Tab 由 CGEvent tap 接管，焦点链只能由我们自己维护。
public enum OverlayFocusElement: Hashable, Sendable {
    case searchField
    case chip(Int64)
    /// "+N 更多" 溢出芯片按钮——展示剩余 chip 的菜单，区别于 `…` 主菜单（.overflow）。
    case moreChips
    case gear
    case overflow
    case expansionRow(Int)

    /// 探针与日志用的稳定名字，不含本地化。
    public var debugName: String {
        switch self {
        case .searchField: return "searchField"
        case .chip(let id): return "chip(\(id))"
        case .moreChips: return "moreChips"
        case .gear: return "gear"
        case .overflow: return "overflow"
        case .expansionRow(let index): return "expansionRow(\(index))"
        }
    }
}

/// 焦点链的唯一来源。顺序固定：搜索框 → 当前 chip → 其余 chip → 齿轮 → 省略号 → 展开面板行 → 回到搜索框。
/// 理由：搜索框是浮层的主入口（打字即过滤）；chips 是按优先级排好的目录快捷方式，
/// 当前目录排第一，符合“就近跳转”；齿轮/省略号是浮层自身的命令，放在目录之后；
/// 展开面板行是最后一层，只在面板可见时入链，避免焦点落到看不见的控件。
public enum OverlayFocusChain {
    public static func elements(chipIDs: [Int64], hasGear: Bool, hasOverflow: Bool,
                                hasMoreChips: Bool = false,
                                expansionRowCount: Int) -> [OverlayFocusElement] {
        var chain: [OverlayFocusElement] = [.searchField]
        chain.append(contentsOf: chipIDs.map { .chip($0) })
        if hasMoreChips { chain.append(.moreChips) }
        if hasGear { chain.append(.gear) }
        if hasOverflow { chain.append(.overflow) }
        if expansionRowCount > 0 {
            chain.append(contentsOf: (0..<expansionRowCount).map { .expansionRow($0) })
        }
        return chain
    }

    /// 前进/后退一格并循环。焦点项已从链上消失（查询变化导致 chip 换批）时，
    /// 正向回到链首、反向回到链尾，而不是卡在失效项上。
    public static func advance(from current: OverlayFocusElement?, forward: Bool,
                               in elements: [OverlayFocusElement]) -> OverlayFocusElement? {
        guard !elements.isEmpty else { return nil }
        guard let current, let index = elements.firstIndex(of: current) else {
            return forward ? elements.first : elements.last
        }
        let delta = forward ? 1 : -1
        let next = (index + delta + elements.count) % elements.count
        return elements[next]
    }

    /// 方向键是否允许滚动列表。
    /// chip、+N、齿轮、省略号获得焦点时，↑↓ 不应移动列表选中项。
    public static func allowsListMovement(focusedElement: OverlayFocusElement?) -> Bool {
        switch focusedElement {
        case .chip, .moreChips, .gear, .overflow:
            return false
        default:
            return true
        }
    }
}

/// 激活键（空格 / Return）在焦点元素上的语义。纯分派，不碰 UI。
public enum OverlayFocusAction: Equatable, Sendable {
    case beginTextInput
    case openSettings
    case showOverflowMenu
    /// +N 按钮弹出芯片溢出菜单（区别于 showOverflowMenu 的主 … 菜单）。
    case showMoreChipsMenu
    case jumpChip(Int64)
    case openRow(Int)
}

public enum OverlayFocusActivation {
    /// 空格在过滤词为空时是预览，非空时是普通空格；两种形态都算激活键，
    /// 否则焦点在 chip 上按空格会变成往输入框塞一个空格。
    public static func isActivationKey(_ command: OverlayKeyCommand) -> Bool {
        switch command {
        case .jump, .preview: return true
        case .text(let text): return text == " "
        default: return false
        }
    }

    /// 只分派焦点元素，绝不回落到列表选中项：
    /// 焦点在 chip 时按 Return 必须跳该 chip，不能顺带跳搜索框选中的那行。
    /// 搜索框自身返回 `.beginTextInput`，由 App 层置输入态后继续走既有跳转语义。
    public static func action(for element: OverlayFocusElement,
                              command: OverlayKeyCommand) -> OverlayFocusAction? {
        guard isActivationKey(command) else { return nil }
        switch element {
        case .searchField: return .beginTextInput
        case .chip(let id): return .jumpChip(id)
        case .moreChips: return .showMoreChipsMenu
        case .gear: return .openSettings
        case .overflow: return .showOverflowMenu
        case .expansionRow(let index): return .openRow(index)
        }
    }
}

/// Tab 的消费边界。
/// - 浮层不可见：放行给前台 App / 面板。
/// - 键盘还没交给浮层（用户没点输入区）：放行。
/// - 用户正在输入（浮层已有过滤词，或刚在面板搜索框打过字）：放行，
///   否则会抢走对话框自己的 Tab 键，破坏“输入即搜”。
/// - 只读浮层（没有可跳转目标）：不接管键盘。
public enum OverlayFocusGate {
    /// 刚打过字之后的静默期：面板搜索框里的连续操作（含 Tab）优先给对话框。
    public static let typingGrace: TimeInterval = 1.5

    public static func consumesTab(isVisible: Bool, isTextInputActive: Bool,
                                   isReadOnly: Bool, isKeyboardActive: Bool) -> Bool {
        isVisible && isKeyboardActive && !isTextInputActive && !isReadOnly
    }
}

/// 焦点环 token。HIG：非 key 窗口不能用强调色画焦点；焦点环要比选中态的
/// 1pt / 0.22 描边更粗更亮，叠在选中态上时两者仍能分辨。
public enum OverlayFocusRing {
    public static let lineWidth: CGFloat = 1.5
    public static let cornerRadius: CGFloat = 6
    public static let selectionBorderOpacity: Double = 0.22

    public static func strokeOpacity(increaseContrast: Bool) -> Double {
        increaseContrast ? 0.90 : 0.62
    }
}
