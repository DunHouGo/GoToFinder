import Foundation

/// 浮层点击模式。默认单击直接跳转（用户明确要求）。
public enum OverlayClickMode: String, CaseIterable, Sendable {
    case singleJump
    case doubleJump
    case off

    public static let defaultValue: OverlayClickMode = .singleJump

    public var displayName: String {
        switch self {
        case .singleJump: return "Single click jumps"
        case .doubleJump: return "Click selects · double click jumps"
        case .off: return "Hide the jump bar"
        }
    }

    public var detail: String {
        switch self {
        case .singleJump:
            return "直接跳转：单击任意一行立即跳过去。macOS 公开 AX API 不能直接改面板目录，"
                + "所以会走 ⌘⇧G 的 Go to Folder 表单，窗口只在屏幕上闪约 0.2 秒。"
                + "方向键选择、Return 跳转，Esc 只关闭浮层。"
        case .doubleJump:
            return "先选中再确认：单击只选中并高亮（不会触发表单闪烁），双击才跳转。"
                + "方向键选择、Return 跳转，Esc 只关闭浮层。"
        case .off:
            return "不显示浮层（悬停预览关闭），自动跳转仍按 Behavior 里的设置执行。"
        }
    }
}

/// 浮层内的键盘命令。纯映射，便于单测。
public enum OverlayKeyCommand: Equatable, Sendable {
    case moveUp
    case moveDown
    case moveLeft
    case moveRight
    case paste
    case selectAll
    case jump
    case closeOverlay
    case home
    case end
    case pageUp
    case pageDown
    case nextGroup
    case previousGroup
    /// Tab / Shift+Tab：浮层自己的焦点链（搜索框 → chips → 齿轮 → 省略号 → 展开行）。
    /// 与列表分组的 nextGroup 不同，焦点链不移动列表选中项。
    case focusNext
    case focusPrevious
    /// 浮层内搜索：可打印字符与退格。
    case text(String)
    case deleteBackward
    /// ⌃⌥F：跳到 Finder 当前目录。
    case jumpFinder
    /// ⌃1–9：跳到第 n 个收藏（1 基）。
    case favorite(Int)
    /// 空格：过滤为空时显示当前选中目录的信息浮层。
    case preview

    /// 空格是有歧义的键：没有过滤词时用来预览，正在打字时就是普通空格。
    public static func previewOrText(filterIsEmpty: Bool) -> OverlayKeyCommand {
        filterIsEmpty ? .preview : .text(" ")
    }

    /// 与 AppKit 解耦的修饰键集合，方便单测。
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public static func map(keyCode: UInt16, modifiers: Modifiers = []) -> OverlayKeyCommand? {
        if modifiers == .command {
            if keyCode == 9 { return .paste }      // ⌘V
            if keyCode == 0 { return .selectAll }  // ⌘A
            return nil
        }
        // ⌘ 修饰的其他组合键一律透传给系统/对话框。
        if modifiers.contains(.command) { return nil }
        if modifiers == .control, let number = favoriteIndex(for: keyCode) {
            return .favorite(number)
        }
        if modifiers == [.control, .option], keyCode == 3 {
            return .jumpFinder
        }
        // Tab 允许 Shift+Tab（由 tap 层翻译成 focusPrevious），但 ⌥Tab / ⌃Tab 放行。
        if keyCode == 48 {
            return (modifiers.isEmpty || modifiers == .shift) ? .focusNext : nil
        }
        // ⌥、⇧ 修饰的其余导航/确认/取消键必须透传给系统/对话框，不能拦截。
        let navigationKeyCodes: Set<UInt16> = [125, 126, 123, 124, 36, 76, 53, 115, 119, 116, 121]
        if modifiers.contains(.option) || modifiers.contains(.shift) {
            if navigationKeyCodes.contains(keyCode) { return nil }
        }
        return map(keyCode: keyCode)
    }

    /// 主键盘数字键 1–9 的虚拟键码。
    private static func favoriteIndex(for keyCode: UInt16) -> Int? {
        switch keyCode {
        case 18: return 1
        case 19: return 2
        case 20: return 3
        case 21: return 4
        case 23: return 5
        case 22: return 6
        case 26: return 7
        case 28: return 8
        case 25: return 9
        default: return nil
        }
    }

    public static func map(keyCode: UInt16) -> OverlayKeyCommand? {
        switch keyCode {
        case 126: return .moveUp      // ↑
        case 125: return .moveDown    // ↓
        case 123: return .moveLeft    // ←
        case 124: return .moveRight   // →
        case 36, 76: return .jump     // Return / keypad Enter
        case 53: return .closeOverlay // Esc
        case 115: return .home        // Home
        case 119: return .end         // End
        case 116: return .pageUp      // PageUp
        case 121: return .pageDown    // PageDown
        case 48: return .focusNext    // Tab（Shift 由 tap 层翻译成 focusPrevious）
        default: return nil
        }
    }
}

/// 事件 tap 的消费边界。
/// Return 必须“一次即跳”：
/// - 浮层不可见 / 无候选 → 放行；
/// - 用户已经在浮层里用方向键或点击选过行 → 消费（即使面板搜索框仍有焦点）；
/// - 否则只有“面板焦点不在文本输入框”时才消费，避免把搜索框里的 Return 抢走。
public enum OverlayKeyPolicy {
    public static func consumesReturn(isVisible: Bool, hasItems: Bool,
                                      selectionUserDriven: Bool,
                                      focusIsTextEntry: Bool) -> Bool {
        guard isVisible, hasItems else { return false }
        if selectionUserDriven { return true }
        return !focusIsTextEntry
    }

    /// 方向键只在“浮层可见 + 有候选 + 键盘已交给浮层”时消费，否则放行给面板列表。
    /// 浮层是非 key 窗口：没进入输入态时它只是被动 HUD，方向键要留给目标 App。
    public static func consumesMovement(isVisible: Bool, hasItems: Bool,
                                        isInputActive: Bool) -> Bool {
        isVisible && hasItems && isInputActive
    }

    /// 文本输入（字符 / 退格 / 空格）只在浮层处于输入态时消费。
    /// 否则在别的 App 或存盘对话框里打字会被浮层吃掉——这正是用户报的“抢夺输入”。
    public static func consumesText(isVisible: Bool, isInputActive: Bool) -> Bool {
        isVisible && isInputActive
    }

    /// 输入态下即使查询已为空，也必须吞下退格，防止多按一下退格穿透到宿主 Save 面板误删文件名。
    public static func consumesBackspace(isVisible: Bool, isInputActive: Bool) -> Bool {
        consumesText(isVisible: isVisible, isInputActive: isInputActive)
    }
}

/// 点击语义（与 OverlayView 的行手势一一对应）：
/// - singleJump：任何一次点击都跳转（双击的第二下由 `JumpClickCoalescer` 合并）；
/// - doubleJump：第一下只选中，第二下才跳转；
/// - off：不响应。
public enum OverlayClickIntent: Equatable, Sendable {
    case select
    case jump
    case none
}

public enum OverlayClickSemantics {
    public static func intent(mode: OverlayClickMode, clickCount: Int) -> OverlayClickIntent {
        switch mode {
        case .singleJump:
            return clickCount >= 1 ? .jump : .none
        case .doubleJump:
            return clickCount >= 2 ? .jump : .select
        case .off:
            return .none
        }
    }
}

/// 单击跳转模式下，双击的第二下会再次触发 jump。用一个很短的时间窗合并重复点击：
/// 既避免并发发两次 ⌘⇧G，也避免列表刷新后第二下命中别的行。
public struct JumpClickCoalescer: Sendable {
    public static let defaultWindow: TimeInterval = 0.35

    public let window: TimeInterval
    private var lastAcceptedAt: TimeInterval?

    public init(window: TimeInterval = JumpClickCoalescer.defaultWindow) {
        self.window = window
    }

    public mutating func accept(at now: TimeInterval) -> Bool {
        if let last = lastAcceptedAt, now - last < window {
            return false
        }
        lastAcceptedAt = now
        return true
    }

    public mutating func reset() {
        lastAcceptedAt = nil
    }
}

/// 浮层里每一行的实际布局矩形（SwiftUI 坐标：左上原点、y 向下）。
/// 点击命中不再依赖 SwiftUI 手势——非 key 的 `NSPanel` 里手势不可靠，
/// 由 AppKit 层拿到点击坐标后用这些矩形做命中测试。
public struct OverlayRowRect: Equatable, Sendable {
    public let id: Int64
    public let rect: CGRect

    public init(id: Int64, rect: CGRect) {
        self.id = id
        self.rect = rect
    }
}

/// 行命中测试：窗口坐标（左上原点）→ 行 id。
/// 行之间约 3pt 的间隙也接受点击，避免“看起来点在行上但差 1pt 落空”。
public enum OverlayRowHitTesting {
    public static let tolerance: CGFloat = 3

    public static func hit(point: CGPoint, rows: [OverlayRowRect],
                           tolerance: CGFloat = OverlayRowHitTesting.tolerance) -> Int64? {
        var best: (id: Int64, distance: CGFloat)?
        for row in rows {
            let expanded = row.rect.insetBy(dx: 0, dy: -tolerance)
            guard expanded.contains(point) else { continue }
            let distance = abs(row.rect.midY - point.y)
            if let current = best, current.distance <= distance { continue }
            best = (row.id, distance)
        }
        return best?.id
    }
}

/// 记录“浮层消费物理按键”的时刻，用于量出按下 → ⌘⇧G 的真实毫秒数。
public final class OverlayInputClock: @unchecked Sendable {
    public static let shared = OverlayInputClock()

    private let lock = NSLock()
    private var keyAt: CFAbsoluteTime?

    public init() {}

    public func markKey(at time: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
        lock.lock()
        keyAt = time
        lock.unlock()
    }

    /// 超过 2s 视为不是同一次操作，避免把旧按键时间算进新的跳转。
    public func keyToNowMs() -> Int? {
        lock.lock()
        let value = keyAt
        lock.unlock()
        guard let value else { return nil }
        let ms = (CFAbsoluteTimeGetCurrent() - value) * 1000
        guard ms >= 0, ms <= 2000 else { return nil }
        return Int(ms.rounded())
    }
}

/// 同一路径可能同时来自收藏 / 按 App 记忆 / 最近访问。这里统一成“最强来源”，只展示一次。
public enum SuggestionSource: String, CaseIterable, Sendable {
    case favorite
    case app
    case recent
    /// 来自 Finder 侧边栏（与 GoToFinder 自己的收藏分开标注）。
    case finderSidebar

    public var priority: Int {
        switch self {
        case .finderSidebar: return 4
        case .favorite: return 3
        case .app: return 2
        case .recent: return 1
        }
    }

    public static func strongest(isFavorite: Bool, isAppMemory: Bool) -> SuggestionSource {
        if isFavorite { return .favorite }
        if isAppMemory { return .app }
        return .recent
    }
}

/// 列表排序与去重：frecency 优先，同分按该 App 的访问次数，再按最近时间，最后按路径。
public enum SuggestionRanking {
    public static func source(for item: FolderSuggestion) -> SuggestionSource {
        if item.isFinderSidebar { return .finderSidebar }
        return SuggestionSource.strongest(isFavorite: item.isFavorite, isAppMemory: item.isAppMemory)
    }

    /// 同一规范化路径只保留一条，并保留“更强来源”的那条记录。
    public static func deduped(_ items: [FolderSuggestion]) -> [FolderSuggestion] {
        var byPath: [String: FolderSuggestion] = [:]
        var order: [String] = []
        for item in items {
            let key = PathKey.normalize(item.path)
            if let existing = byPath[key] {
                byPath[key] = preferred(existing, item)
            } else {
                byPath[key] = item
                order.append(key)
            }
        }
        return order.compactMap { byPath[$0] }
    }

    public static func ordered(_ items: [FolderSuggestion]) -> [FolderSuggestion] {
        deduped(items).sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.appVisitCount != rhs.appVisitCount { return lhs.appVisitCount > rhs.appVisitCount }
            let leftDate = lhs.lastVisited ?? .distantPast
            let rightDate = rhs.lastVisited ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return lhs.path < rhs.path
        }
    }

    private static func preferred(_ lhs: FolderSuggestion, _ rhs: FolderSuggestion) -> FolderSuggestion {
        let lhsSource = source(for: lhs)
        let rhsSource = source(for: rhs)
        if rhsSource.priority > lhsSource.priority { return rhs }
        if lhsSource.priority > rhsSource.priority { return lhs }
        if lhs.visitCount != rhs.visitCount { return lhs.visitCount >= rhs.visitCount ? lhs : rhs }
        if lhs.score != rhs.score { return lhs.score >= rhs.score ? lhs : rhs }
        return lhs
    }
}

/// 浮层里的分组顺序：Finder 侧边栏 → 收藏 → 当前 App → 最近。键盘选择与界面必须用同一顺序。
public enum SuggestionGrouping {
    public struct Sections: Sendable {
        public let finderSidebar: [FolderSuggestion]
        public let favorites: [FolderSuggestion]
        public let app: [FolderSuggestion]
        public let recent: [FolderSuggestion]
        public var all: [FolderSuggestion] { finderSidebar + favorites + app + recent }

        public init(favorites: [FolderSuggestion], app: [FolderSuggestion],
                    recent: [FolderSuggestion], finderSidebar: [FolderSuggestion] = []) {
            self.finderSidebar = finderSidebar
            self.favorites = favorites
            self.app = app
            self.recent = recent
        }
    }

    public static func sections(_ items: [FolderSuggestion]) -> Sections {
        let ranked = SuggestionRanking.ordered(items)
        return Sections(favorites: ranked.filter { $0.isFavorite && !$0.isFinderSidebar },
                        app: ranked.filter { $0.isAppMemory && !$0.isFavorite && !$0.isFinderSidebar },
                        recent: ranked.filter {
                            !$0.isFavorite && !$0.isAppMemory && !$0.isFinderSidebar
                        },
                        finderSidebar: ranked.filter(\.isFinderSidebar))
    }

    public static func ordered(_ items: [FolderSuggestion]) -> [FolderSuggestion] {
        sections(items).all
    }
}

/// 方向键选择：循环滚动，避免在首尾卡住。
public enum SelectionStepper {
    public static func move(current: Int?, count: Int, delta: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else {
            return delta >= 0 ? 0 : count - 1
        }
        return (current + delta + count) % count
    }
}

/// Home/End/PageUp/PageDown/Tab 的落点计算。
/// 翻页在两端“夹住”而不是绕回；Tab 在分组之间循环（最后一组回到第一组）。
public enum OverlayKeyboard {
    public static func targetIndex(_ command: OverlayKeyCommand, current: Int?, count: Int,
                                   pageSize: Int, groupStarts: [Int]) -> Int? {
        guard count > 0 else { return nil }
        let index = current.flatMap { (0..<count).contains($0) ? $0 : nil }
        switch command {
        case .home:
            return 0
        case .end:
            return count - 1
        case .pageDown:
            return min(count - 1, (index ?? -1) + max(1, pageSize))
        case .pageUp:
            return max(0, (index ?? count) - max(1, pageSize))
        case .nextGroup:
            return groupTarget(current: index, count: count, starts: groupStarts, forward: true)
        case .previousGroup:
            return groupTarget(current: index, count: count, starts: groupStarts, forward: false)
        case .moveUp, .moveDown, .moveLeft, .moveRight, .paste, .selectAll, .jump, .closeOverlay, .text, .deleteBackward,
             .jumpFinder, .favorite, .preview, .focusNext, .focusPrevious:
            return nil
        }
    }

    private static func groupTarget(current: Int?, count: Int, starts: [Int], forward: Bool) -> Int? {
        let starts = starts.filter { (0..<count).contains($0) }.sorted()
        guard !starts.isEmpty else {
            return forward ? 0 : count - 1
        }
        guard let current else { return forward ? starts[0] : starts[starts.count - 1] }
        if forward {
            return starts.first(where: { $0 > current }) ?? starts[0]
        }
        return starts.last(where: { $0 < current }) ?? starts[starts.count - 1]
    }
}

/// 探测"面板文本框是否拥有输入焦点"的节流门。
/// 原始探针（AX 查询）耗时 ~10ms；以 250ms 节流后，窗口内直接返回缓存结果，
/// 避免 key-down 路径因探针阻塞而吃掉不该吃的按键。
/// 节流内不更新——返回上次已知值，确保连续按键行为一致。
public struct TextTargetProbeGate: Sendable {
    public let interval: CFAbsoluteTime

    private var lastProbeAt: CFAbsoluteTime = -.greatestFiniteMagnitude
    private var cachedResult: Bool = false

    public init(interval: TimeInterval) {
        self.interval = interval
    }

    /// 若距上次探针时间 < `interval`，直接返回缓存结果；否则执行探针并缓存新结果。
    public mutating func shouldYield(at now: CFAbsoluteTime,
                                     _ probe: () -> Bool) -> Bool {
        if now - lastProbeAt < interval {
            return cachedResult
        }
        cachedResult = probe()
        lastProbeAt = now
        return cachedResult
    }
}

/// Return 的重复保护：同一个时间窗内只接受一次，避免一次长按跳两次。
public struct ReturnPressGate: Sendable {
    public let window: TimeInterval
    private var lastAcceptedAt: TimeInterval?

    public init(window: TimeInterval = 0.4) {
        self.window = window
    }

    public mutating func accept(at now: TimeInterval) -> Bool {
        if let last = lastAcceptedAt, now - last < window { return false }
        lastAcceptedAt = now
        return true
    }

    public mutating func reset() {
        lastAcceptedAt = nil
    }
}

/// 目录存在性检查的短期缓存。每次面板出现不再对全部历史目录做磁盘 stat。
public enum DirectoryExistenceCache {
    public static let ttl: TimeInterval = 30

    private static let lock = NSLock()
    private static var entries: [String: (exists: Bool, checkedAt: Date)] = [:]

    public static func isExistingDirectory(_ path: String) -> Bool {
        let key = PathKey.normalize(path)
        lock.lock()
        if let entry = entries[key], Date().timeIntervalSince(entry.checkedAt) < ttl {
            lock.unlock()
            return entry.exists
        }
        lock.unlock()

        let exists = PathKey.isExistingDirectory(path)

        lock.lock()
        entries[key] = (exists, Date())
        if entries.count > 512 { entries.removeAll() }
        lock.unlock()
        return exists
    }

    public static func clear() {
        lock.lock(); entries.removeAll(); lock.unlock()
    }
}
